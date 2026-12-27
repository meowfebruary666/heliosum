import Foundation

struct Page: Codable, Identifiable {
    let title, url: String
    var id: String { url }
    var label: String { title.isEmpty ? (URL(string: url)?.host ?? url) : title }
}

struct Tab: Codable, Identifiable {
    let id: UInt64
    let `private`: Bool
    let url, title: String
    var label: String { url.isEmpty ? "New Tab" : Page(title: title, url: url).label }
}

struct Session: Codable {
    let tabs: [Tab]
    let active, next: UInt64
    let history, bookmarks: [Page]
    let engine: String
    let blocker, focus, contrast, ublock: Bool
    var current: Tab { tabs.first { $0.id == active }! }
}

struct Reply: Decodable {
    let state, disk: Session?
    let load, error: String?
    let adapted: Bool?
}

enum Core {
    static let path = URL.applicationSupportDirectory.appending(path: "session.json")
    static func run(_ state: String, _ command: String) throws -> Reply {
        let pointer = helium_run(state, command)
        defer { helium_free(pointer) }
        return try JSONDecoder().decode(Reply.self, from: Data(String(cString: pointer).utf8))
    }

    static func send(_ session: Session, _ command: [String: Any]) throws -> Reply {
        let data = try JSONEncoder().encode(session)
        let request = try JSONSerialization.data(withJSONObject: command)
        return try run(String(decoding: data, as: UTF8.self), String(decoding: request, as: UTF8.self))
    }

    /// Changes a package that iOS would refuse. Returns whether it had to.
    static func adapt(_ package: URL) throws -> Bool {
        let request = try JSONSerialization.data(withJSONObject: ["op": "adapt", "path": package.path])
        let reply = try run("", String(decoding: request, as: UTF8.self))
        if let error = reply.error { throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: error]) }
        return reply.adapted ?? false
    }

    static func save(_ disk: Session) throws {
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(disk).write(to: path, options: [.atomic, .completeFileProtection])
    }
}
