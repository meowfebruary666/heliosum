import SwiftUI
import WebKit

/// An extension's page in one of the public stores, and how to download the extension from there.
enum Store: Equatable {
    case chrome(String), edge(String), firefox(String)

    /// Accepts the address of an extension's page.
    init?(_ url: URL?) {
        guard let url, let host = url.host?.lowercased() else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        // Chrome and Edge identifiers are 32 letters from a to p.
        let id = parts.last { $0.count == 32 && $0.allSatisfy { ("a"..."p").contains($0) } }
        switch host {
        case "chromewebstore.google.com":
            guard let id else { return nil }
            self = .chrome(id)
        case "chrome.google.com":
            guard let id, parts.first == "webstore" else { return nil }
            self = .chrome(id)
        case "microsoftedge.microsoft.com":
            guard let id, parts.first == "addons" else { return nil }
            self = .edge(id)
        case "addons.mozilla.org":
            guard let index = parts.firstIndex(of: "addon"), parts.indices.contains(index + 1) else { return nil }
            self = .firefox(parts[index + 1])
        default:
            return nil
        }
    }

    /// Names the installed file, so adding an extension again replaces it.
    var id: String {
        switch self {
        case .chrome(let id): "chrome-" + id
        case .edge(let id): "edge-" + id
        case .firefox(let slug): "firefox-" + String(slug.unicodeScalars.map {
            CharacterSet.alphanumerics.contains($0) || $0 == "-" ? Character($0) : "_"
        })
        }
    }

    /// Edge sends downloads to an address without encryption. Ask the same server for an encrypted connection.
    private final class Redirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            var request = request
            if let url = request.url, url.scheme == "http", var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                parts.scheme = "https"
                request.url = parts.url
            }
            completionHandler(request)
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        return URLSession(configuration: configuration, delegate: Redirects(), delegateQueue: nil)
    }()

    private func address() async throws -> URL {
        switch self {
        case .chrome(let id):
            return URL(string: "https://clients2.google.com/service/update2/crx?response=redirect&os=mac&arch=arm64"
                       + "&prod=chromecrx&prodversion=159.0.0.0&acceptformat=crx2,crx3&x=id%3D\(id)%26uc")!
        case .edge(let id):
            return URL(string: "https://edge.microsoft.com/extensionwebstorebase/v1/crx?response=redirect"
                       + "&prodversion=159.0.0.0&x=id%3D\(id)%26installsource%3Dondemand%26uc")!
        case .firefox(let slug):
            struct Listing: Decodable {
                struct Version: Decodable { let file: File }
                struct File: Decodable { let url: URL }
                let current_version: Version
            }
            let api = URL(string: "https://addons.mozilla.org/api/v5/addons/addon/")!.appending(path: slug)
            let (data, response) = try await Self.session.data(from: api.appending(path: "/"))
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.fileDoesNotExist) }
            return try JSONDecoder().decode(Listing.self, from: data).current_version.file.url
        }
    }

    /// Downloads the extension and reads what it asks for. Nothing is installed yet.
    func download() async throws -> ExtensionFile {
        let source = try await address()
        guard source.scheme == "https" else { throw URLError(.badURL) }
        let (file, response) = try await Self.session.download(from: source)
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.fileDoesNotExist) }
        return try await ExtensionFile.review(file, id: id)
    }

    /// Chrome packages are a ZIP behind a signed header. Firefox packages are plain ZIPs.
    static func archive(_ data: Data) throws -> Data {
        let bytes = [UInt8](data.prefix(16))
        guard bytes.starts(with: Array("Cr24".utf8)) else {
            guard bytes.starts(with: [0x50, 0x4B]) else { throw CocoaError(.fileReadCorruptFile) }
            return data
        }
        func number(_ offset: Int) -> Int {
            (0..<4).reduce(0) { $0 | Int(bytes[offset + $1]) << (8 * $1) }
        }
        guard bytes.count == 16 else { throw CocoaError(.fileReadCorruptFile) }
        let start = number(4) == 2 ? 16 + number(8) + number(12) : 12 + number(8)
        guard start < data.count else { throw CocoaError(.fileReadCorruptFile) }
        let zip = Data(data.dropFirst(start))
        guard zip.starts(with: [0x50, 0x4B]) else { throw CocoaError(.fileReadCorruptFile) }
        return zip
    }
}

/// Floats above the bar on an extension's store page.
struct StoreButton: View {
    let store: Store
    let installed: Bool
    let found: (ExtensionFile) -> Void
    let failed: (String) -> Void
    @Environment(\.theme) private var theme
    @State private var loading = false

    var body: some View {
        Button {
            loading = true
            Task {
                do { found(try await store.download()) }
                catch { failed("Could not get this extension. " + error.localizedDescription) }
                loading = false
            }
        } label: {
            HStack(spacing: 8) {
                if loading { Spinner(color: theme.onAccent) } else { Image(systemName: "puzzlepiece.extension.fill") }
                Text(installed ? "Update in Helium" : "Add to Helium")
            }
            .font(theme.label(.subheadline)).foregroundStyle(theme.onAccent)
            .padding(.horizontal, 18).frame(height: 44)
            .background(theme.accent, in: RoundedRectangle(cornerRadius: min(theme.radius, 22)))
            .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
        }
        .buttonStyle(PressStyle()).disabled(loading)
        .accessibilityIdentifier("store")
    }
}

/// What an extension can do, shown before it is installed.
struct ExtensionReview: View {
    let file: ExtensionFile
    let done: (Result<Bool, Error>) -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        SheetScreen(title: file.name,
                    leading: SheetAction(title: "Cancel", icon: "xmark") { done(.success(false)) },
                    done: SheetAction(title: "Add", icon: "checkmark") { done(Result { try file.install() }.map { true }) }) {
            ThemedList {
                ThemedSection(title: "Requested access",
                              footer: "Add only extensions you trust. They can read and change the pages listed here in regular tabs.") {
                    ForEach(file.permissions, id: \.self) { Text(verbatim: $0).font(theme.label(.footnote)) }
                }
                if !file.warnings.isEmpty {
                    ThemedSection(title: "May not work fully on iPhone") {
                        ForEach(file.warnings, id: \.self) { Text(verbatim: $0).font(theme.font(.footnote)) }
                    }
                }
            }
        }
    }
}
