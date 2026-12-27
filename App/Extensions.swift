import WebKit

private extension WKWebExtension {
    var requiredHosts: Set<WKWebExtension.MatchPattern> {
        requestedPermissionMatchPatterns.union(allRequestedMatchPatterns)
    }
}

@MainActor
struct ExtensionFile: Identifiable {
    static let directory = URL.applicationSupportDirectory.appending(path: "Extensions", directoryHint: .isDirectory)
    let id: String
    let name: String
    let permissions: [String]
    /// Parts of the extension that WebKit does not support.
    let warnings: [String]
    let data: Data

    static func review(_ source: URL, id: String = UUID().uuidString) async throws -> Self {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let limit = 128 * 1024 * 1024
        guard let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= limit else {
            throw CocoaError(.fileReadTooLarge)
        }
        let archive = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".zip")
        var data = try Store.archive(Data(contentsOf: source))
        guard data.count <= limit else { throw CocoaError(.fileReadTooLarge) }
        try data.write(to: archive, options: .completeFileProtection)
        defer { try? FileManager.default.removeItem(at: archive) }
        let adapted = try Core.adapt(archive)
        if adapted { data = try Data(contentsOf: archive) }
        let addon = try await WKWebExtension(resourceBaseURL: archive)
        var warnings = addon.errors.map(\.localizedDescription)
        if adapted {
            warnings.append("It expects to run in the background all the time. iOS starts it only when needed, so it may forget things.")
        }
        if addon.requestedPermissions.contains(.nativeMessaging) {
            warnings.append("It asks for a companion app on a computer, which is not available on iPhone.")
        }
        let permissions = addon.requestedPermissions.map(\.rawValue) + addon.requiredHosts.map(\.string)
        return Self(id: id, name: addon.displayName ?? source.lastPathComponent,
                    permissions: permissions.sorted(), warnings: warnings, data: data)
    }

    func install() throws {
        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        try data.write(to: Self.directory.appending(path: id + ".zip"), options: [.atomic, .completeFileProtection])
    }
}

@MainActor
struct AddOns {
    let controller = WKWebExtensionController()
    var rules: WKContentRuleList?
    var failures: [String] = []
    var contexts: [String: WKWebExtensionContext] = [:]
    var names: [URL: String] = [:]

    mutating func prepare(_ session: Session) async {
        if session.blocker {
            do {
                let url = Bundle.main.bundleURL.appending(path: "Block.json")
                let source = try String(contentsOf: url, encoding: .utf8)
                rules = try await withCheckedThrowingContinuation { continuation in
                    WKContentRuleListStore.default().compileContentRuleList(
                        forIdentifier: "HeliumBase", encodedContentRuleList: source
                    ) { list, error in
                        if let error { continuation.resume(throwing: error) }
                        else { continuation.resume(returning: list) }
                    }
                }
            } catch { failures.append(error.localizedDescription) }
        }
        let root = Bundle.main.bundleURL.appending(path: "Extensions", directoryHint: .isDirectory)
        var sources: [URL] = []
        if session.focus { sources.append(root.appending(path: "Focus", directoryHint: .isDirectory)) }
        if session.contrast { sources.append(root.appending(path: "Contrast", directoryHint: .isDirectory)) }
        if #available(iOS 18.6, *), session.ublock { sources.append(root.appending(path: "uBlock.zip")) }
        let imports = (try? FileManager.default.contentsOfDirectory(at: ExtensionFile.directory,
            includingPropertiesForKeys: nil))?.filter { $0.pathExtension == "zip" } ?? []
        for source in sources + imports {
            let id = source.deletingPathExtension().lastPathComponent
            let imported = imports.contains(source)
            if imported { names[source] = id }
            do {
                let addon = try await WKWebExtension(resourceBaseURL: source)
                if imported { names[source] = addon.displayName ?? id }
                let context = WKWebExtensionContext(for: addon)
                context.uniqueIdentifier = id
                context.hasAccessToPrivateData = false
                for permission in addon.requestedPermissions where permission != .nativeMessaging {
                    context.setPermissionStatus(.grantedExplicitly, for: permission)
                }
                for pattern in addon.requiredHosts {
                    context.setPermissionStatus(.grantedExplicitly, for: pattern)
                }
                try controller.load(context)
                contexts[id] = context
            } catch { failures.append("\(id): \(error.localizedDescription)") }
        }
    }
}
