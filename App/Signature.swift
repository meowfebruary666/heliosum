import CryptoKit
import Foundation
import Security

/// Checks that a Chrome or Edge package is the one its store identifier stands for.
///
/// The identifier is the start of the hash of the developer's public key. A package is genuine when that key
/// signed it, however it was downloaded. See components/crx_file/crx3.proto in Chromium.
enum Signature {
    struct Invalid: LocalizedError {
        var errorDescription: String? { "The package is damaged or was changed on the way." }
    }

    static func check(_ package: Data, id: String) throws {
        let bytes = [UInt8](package.prefix(12))
        guard bytes.count == 12, bytes.starts(with: Array("Cr24".utf8)), bytes[4] == 3 else { throw Invalid() }
        let size = (0..<4).reduce(0) { $0 | Int(bytes[8 + $1]) << (8 * $1) }
        guard size > 0, size < 1 << 20, package.count > 12 + size else { throw Invalid() }
        let start = package.startIndex + 12
        let header = try fields(Data(package[start..<(start + size)]))
        let archive = package[(start + size)...]
        let expected = try identifier(id)

        guard let signed = header.first(where: { $0.number == 10000 })?.value,
              try fields(signed).first(where: { $0.number == 1 })?.value == expected else { throw Invalid() }
        var message = Data("CRX3 SignedData\0".utf8)
        withUnsafeBytes(of: UInt32(signed.count).littleEndian) { message.append(contentsOf: $0) }
        message.append(signed)
        message.append(archive)

        for proof in header where proof.number == 2 {
            let parts = try fields(proof.value)
            guard let key = parts.first(where: { $0.number == 1 })?.value,
                  let signature = parts.first(where: { $0.number == 2 })?.value,
                  Data(SHA256.hash(data: key).prefix(16)) == expected else { continue }
            let kind = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic] as CFDictionary
            guard let secret = SecKeyCreateWithData(try rsa(key) as CFData, kind, nil),
                  SecKeyVerifySignature(secret, .rsaSignatureMessagePKCS1v15SHA256, message as CFData,
                                        signature as CFData, nil) else { throw Invalid() }
            return
        }
        throw Invalid()
    }

    /// Store identifiers write each half byte as a letter from a to p.
    private static func identifier(_ text: String) throws -> Data {
        let halves = text.utf8.map { Int($0) - 97 }
        guard halves.count == 32, halves.allSatisfy({ (0..<16).contains($0) }) else { throw Invalid() }
        return Data(stride(from: 0, to: 32, by: 2).map { UInt8(halves[$0] << 4 | halves[$0 + 1]) })
    }

    /// Reads the length-delimited fields of a protocol buffer, the only kind this header has.
    private static func fields(_ data: Data) throws -> [(number: Int, value: Data)] {
        let bytes = [UInt8](data)
        var position = 0
        func number() throws -> Int {
            var result = 0
            for shift in stride(from: 0, to: 35, by: 7) {
                guard position < bytes.count else { throw Invalid() }
                let byte = bytes[position]
                position += 1
                result |= Int(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return result }
            }
            throw Invalid()
        }
        var found: [(number: Int, value: Data)] = []
        while position < bytes.count {
            let tag = try number()
            let length = try number()
            guard tag & 7 == 2, length <= bytes.count - position else { throw Invalid() }
            found.append((tag >> 3, Data(bytes[position..<(position + length)])))
            position += length
        }
        return found
    }

    /// Takes the plain RSA key out of its X.509 wrapping, which the Security framework does not read.
    private static func rsa(_ key: Data) throws -> Data {
        let bytes = [UInt8](key)
        /// The range of the contents of the element at a position, which must have the given tag.
        func element(_ tag: UInt8, at position: Int) throws -> Range<Int> {
            guard position + 1 < bytes.count, bytes[position] == tag else { throw Invalid() }
            var length = Int(bytes[position + 1])
            var start = position + 2
            if length >= 0x80 {
                let count = length & 0x7F
                guard (1...3).contains(count), start + count <= bytes.count else { throw Invalid() }
                length = bytes[start..<(start + count)].reduce(0) { $0 << 8 | Int($1) }
                start += count
            }
            guard length <= bytes.count - start else { throw Invalid() }
            return start..<(start + length)
        }
        let outer = try element(0x30, at: 0)
        let algorithm = try element(0x30, at: outer.lowerBound)
        let content = try element(0x03, at: algorithm.upperBound)
        guard content.count > 1, bytes[content.lowerBound] == 0 else { throw Invalid() }
        return Data(bytes[(content.lowerBound + 1)..<content.upperBound])
    }
}
