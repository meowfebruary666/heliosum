import ImageIO
import UIKit
import WebKit

/// Site icons for tabs, shortcuts and lists. Icons are requested from the site itself, without cookies.
/// Icons from incognito tabs stay in memory until the last incognito tab closes.
enum Favicons {
    private static let directory = URL.cachesDirectory.appending(path: "Favicons", directoryHint: .isDirectory)
    private static let limit = 512 * 1024
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.timeoutIntervalForRequest = 10
        return URLSession(configuration: configuration)
    }()

    static let script = """
    const size = link => Math.max(0, ...(link.getAttribute("sizes") || "").split(/\\s+/).map(s => parseInt(s) || 0))
      || (/apple/i.test(link.rel) ? 180 : 16);
    const links = Array.from(document.querySelectorAll('link[rel~="icon" i], link[rel="apple-touch-icon" i]'))
      .filter(link => link.href && !/svg/i.test(link.type + link.href))
      .sort((a, b) => size(b) - size(a));
    return links.length ? links[0].href : location.origin + "/favicon.ico";
    """

    private static func file(_ host: String) -> URL {
        let name = host.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "_"
        return directory.appending(path: name + ".png")
    }

    static func fetch(_ url: URL) async -> UIImage? {
        guard url.scheme == "https", let (bytes, response) = try? await session.bytes(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200, response.expectedContentLength <= limit else { return nil }
        var data = Data()
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count > limit { return nil }
            }
        } catch { return nil }
        return decode(data)
    }

    /// Picks the largest image in the file, since .ico files hold several.
    static func decode(_ data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let widths = (0..<CGImageSourceGetCount(source)).map { index -> Int in
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            return properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
        }
        guard let best = widths.indices.max(by: { widths[$0] < widths[$1] }) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 128]
        return CGImageSourceCreateThumbnailAtIndex(source, best, options as CFDictionary).map { UIImage(cgImage: $0) }
    }

    static func save(_ image: UIImage, host: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? image.pngData()?.write(to: file(host), options: [.atomic, .completeFileProtection])
    }

    static func load(_ hosts: Set<String>) -> [String: UIImage] {
        var icons: [String: UIImage] = [:]
        for host in hosts {
            if let data = try? Data(contentsOf: file(host)) { icons[host] = decode(data) }
        }
        return icons
    }

    /// Deletes stored icons of sites that are no longer in tabs, history or bookmarks.
    static func prune(keeping hosts: Set<String>) {
        let kept = Set(hosts.map { file($0).lastPathComponent })
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where !kept.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}

extension Browser {
    /// Sites the saved session refers to. Only their icons may be stored.
    var knownHosts: Set<String> {
        let addresses = session.tabs.filter { !$0.private }.map(\.url)
            + session.history.map(\.url) + session.bookmarks.map(\.url)
        return Set(addresses.compactMap { URL(string: $0)?.host })
    }

    func icon(_ address: String) -> UIImage? {
        guard let host = URL(string: address)?.host else { return nil }
        return icons[host] ?? (tab.private ? privateIcons[host] : nil)
    }

    func restoreIcons() async {
        let hosts = knownHosts
        let stored = await Task.detached {
            Favicons.prune(keeping: hosts)
            return Favicons.load(hosts)
        }.value
        icons.merge(stored) { current, _ in current }
    }

    func pruneIcons() {
        let hosts = knownHosts
        icons = icons.filter { hosts.contains($0.key) }
        Favicons.prune(keeping: hosts)
    }

    func updateIcon(_ view: WKWebView, incognito: Bool) async {
        guard let host = view.url?.host, (incognito ? privateIcons : icons)[host] == nil else { return }
        let result: Any? = try? await withCheckedThrowingContinuation { continuation in
            view.callAsyncJavaScript(Favicons.script, arguments: [:], in: nil, in: .defaultClient) { response in
                continuation.resume(with: response)
            }
        }
        guard let address = result as? String, let source = URL(string: address),
              let image = await Favicons.fetch(source) else { return }
        // The tab or history may have been cleared while the icon was loading.
        if incognito {
            if views.values.contains(where: { $0 === view }) { privateIcons[host] = image }
        } else if knownHosts.contains(host) {
            icons[host] = image
            Favicons.save(image, host: host)
        }
    }
}
