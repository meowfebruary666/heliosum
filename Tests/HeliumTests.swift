import XCTest
import CryptoKit
import WebKit
@testable import Helium

final class HeliumTests: XCTestCase {
    func testNativeBridge() throws {
        let start = try XCTUnwrap(Core.run("", "").state)
        let reply = try Core.send(start, ["op":"new", "private":true])
        let updated = try XCTUnwrap(reply.state)
        XCTAssertTrue(updated.current.private)
        XCTAssertEqual(reply.disk?.tabs.count, 1)
        XCTAssertEqual(try Core.send(updated, ["op":"go", "text":"!gh rust"]).load,
                       "https://github.com/search?q=rust")
    }

    @MainActor
    func testWebKitResources() async throws {
        var session = try XCTUnwrap(Core.run("", "").state)
        var enabled = ["focus", "contrast"]
        if #available(iOS 18.6, *) { enabled.append("ublock") }
        for name in enabled {
            session = try XCTUnwrap(Core.send(session, ["op":"toggle", "name":name]).state)
        }
        var extensions = AddOns()
        await extensions.prepare(session)
        XCTAssertTrue(extensions.failures.isEmpty, extensions.failures.joined(separator: ", "))
        XCTAssertNotNil(extensions.rules)
        XCTAssertEqual(extensions.controller.extensions.count, enabled.count)
        XCTAssertTrue(extensions.contexts.values.allSatisfy { !$0.hasAccessToPrivateData })
    }

    @MainActor
    func testPrivateTabIsolation() async throws {
        let browser = Browser()
        await browser.prepare()
        browser.newTab(true)
        let view = try XCTUnwrap(browser.web)
        XCTAssertFalse(view.configuration.websiteDataStore.isPersistent)
        XCTAssertNil(view.configuration.webExtensionController)
        XCTAssertNil(view.owner)
        browser.change(["op":"closePrivate"])
        XCTAssertTrue(browser.web?.configuration.websiteDataStore.isPersistent == true)
    }

    @MainActor
    func testArchiveReview() async throws {
        guard #available(iOS 18.6, *) else { throw XCTSkip("uBlock Origin Lite requires iOS 18.6") }
        let source = Bundle.main.bundleURL.appending(path: "Extensions/uBlock.zip")
        let file = try await ExtensionFile.review(source)
        XCTAssertTrue(file.permissions.contains("storage"))
        XCTAssertTrue(file.permissions.contains("<all_urls>"))
    }

    @MainActor
    func testReader() async throws {
        let browser = Browser()
        await browser.prepare()
        browser.newTab(true)
        let web = try XCTUnwrap(browser.web)
        web.loadHTMLString("<main><p>Article body</p><aside><p>Sidebar</p></aside></main>",
                           baseURL: URL(string: "https://example.org"))
        for _ in 0..<100 {
            if !web.isLoading && web.url != nil { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        await browser.readArticle()
        XCTAssertEqual(browser.article?.text, "Article body")
    }

    func testSuggestions() throws {
        var session = try XCTUnwrap(Core.run("", "").state)
        for (url, title) in [("https://example.org/", "Example"), ("https://www.rust-lang.org/learn", "Learn Rust")] {
            session = try XCTUnwrap(Core.send(session, ["op":"visit", "id":session.active, "url":url, "title":title]).state)
        }
        session = try XCTUnwrap(Core.send(session, ["op":"bookmark"]).state)

        let search = Suggestion.matching("rust", in: session, limit: 6)
        XCTAssertEqual(search.map(\.kind), [.search, .bookmark])
        XCTAssertEqual(search.first?.detail, "DuckDuckGo Search")
        XCTAssertEqual(search.last?.target, "https://www.rust-lang.org/learn")

        let address = Suggestion.matching("example.org", in: session, limit: 6)
        XCTAssertEqual(address.map(\.kind), [.address], "History must not repeat the typed address")
        XCTAssertEqual(Suggestion.matching("!gh rust", in: session, limit: 6).map(\.detail), ["Search github.com"])
        XCTAssertTrue(Suggestion.matching("  ", in: session, limit: 6).isEmpty)
        XCTAssertEqual(NewTabPage.shortcuts(session).map(\.url),
                       ["https://www.rust-lang.org/learn", "https://example.org/"])
    }

    func testThemes() {
        XCTAssertEqual(Set(Theme.Kind.allCases.map { Theme.of($0).kind }).count, 4)
        for font in ["Geist-Regular", "Geist-Medium", "Geist-SemiBold", "GeistMono-Medium", "Doto-Black",
                     "GoogleSansFlex-Regular", "GoogleSansFlex-Medium", "GoogleSansFlex-SemiBold"] {
            XCTAssertNotNil(UIFont(name: font, size: 17), "\(font) is not registered")
        }
    }

    @MainActor
    func testTints() {
        XCTAssertEqual(Set(Tint.allCases.map { $0.theme.accent }).count, Tint.allCases.count)
        for tint in Tint.allCases {
            XCTAssertEqual(tint.theme, tint.theme, "A theme that changes each time redraws the whole app")
            XCTAssertEqual(tint.theme.containers.count, 3)
        }
    }

    @MainActor
    func testStage() {
        XCTAssertEqual(Stage.target(collapse: 0.2, speed: 0, atTop: false), 0)
        XCTAssertEqual(Stage.target(collapse: 0.8, speed: 0, atTop: false), 1)
        XCTAssertEqual(Stage.target(collapse: 0.1, speed: -400, atTop: false), 1, "A flick up shrinks the bar")
        XCTAssertEqual(Stage.target(collapse: 0.9, speed: 400, atTop: false), 0, "A flick down brings it back")
        XCTAssertEqual(Stage.target(collapse: 1, speed: -400, atTop: true), 0, "It is always whole at the top")
        let screen = CGSize(width: 400, height: 800)
        XCTAssertEqual(Stage.frame(in: screen, pull: 0), CGRect(origin: .zero, size: screen))
        let pulled = Stage.frame(in: screen, pull: 1)
        XCTAssertEqual(pulled.midX, 200, accuracy: 0.01)
        XCTAssertLessThan(pulled.midY, 400)
        XCTAssertLessThan(pulled.width, 300)
    }

    @MainActor
    func testSteppingThroughTabs() async throws {
        let browser = Browser()
        await browser.prepare()
        browser.newTab(false)
        let first = browser.tab.id
        browser.step(1)
        XCTAssertEqual(browser.tab.id, first, "An empty last tab must not open another one")
        browser.send(["op":"visit", "id":first, "url":"https://step.example/", "title":"Step"])
        browser.step(1)
        XCTAssertNotEqual(browser.tab.id, first)
        XCTAssertTrue(browser.tab.url.isEmpty)
        browser.step(-1)
        XCTAssertEqual(browser.tab.id, first)
        browser.newTab(true)
        browser.step(-1)
        XCTAssertTrue(browser.tab.private, "Stepping must stay among incognito tabs")
        browser.change(["op":"closePrivate"])
        XCTAssertTrue(browser.previews.isEmpty)
    }

    func testAddressDisplay() throws {
        let page = try XCTUnwrap(Address("https://www.example.org:8443/a%20b?q=1#top"))
        XCTAssertEqual(page.host, "example.org:8443")
        XCTAssertEqual(page.path, "/a%20b?q=1#top")
        XCTAssertEqual(Address("https://example.org/")?.path, "")
        XCTAssertNil(Address(""))
    }

    @MainActor
    func testIconsFollowHistory() async throws {
        let browser = Browser()
        await browser.prepare()
        browser.send(["op":"visit", "id":browser.tab.id, "url":"https://icons.example/", "title":"Icons"])
        let image = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32)).image { $0.fill(CGRect(x: 0, y: 0, width: 32, height: 32)) }
        XCTAssertNotNil(Favicons.decode(try XCTUnwrap(image.pngData())))
        browser.icons["icons.example"] = image
        Favicons.save(image, host: "icons.example")
        XCTAssertNotNil(browser.icon("https://icons.example/page"))
        XCTAssertEqual(Favicons.load(["icons.example"]).count, 1)
        await browser.clearData()
        XCTAssertNil(browser.icon("https://icons.example/page"))
        XCTAssertTrue(Favicons.load(["icons.example"]).isEmpty)
    }

    func testStoreLinks() throws {
        let id = "ddkjiahejlhfcafbddmgiahcphecmpfh"
        func store(_ text: String) -> Store? { Store(URL(string: text)) }
        XCTAssertEqual(store("https://chromewebstore.google.com/detail/ublock-origin-lite/\(id)?hl=en"), .chrome(id))
        XCTAssertEqual(store("https://chrome.google.com/webstore/detail/\(id)"), .chrome(id))
        XCTAssertEqual(store("https://microsoftedge.microsoft.com/addons/detail/name/\(id)"), .edge(id))
        XCTAssertEqual(store("https://addons.mozilla.org/en-US/android/addon/darkreader/"), .firefox("darkreader"))
        XCTAssertNil(store("https://chromewebstore.google.com/category/extensions"))
        XCTAssertNil(store("https://addons.mozilla.org/en-US/firefox/extensions/"))
        XCTAssertNil(store("https://chromewebstore.google.com.evil.test/detail/x/\(id)"))
        XCTAssertFalse(Store.firefox("../../a/b").id.contains("/"))
    }

    func testStorePackages() throws {
        let zip = Data([0x50, 0x4B, 3, 4, 9])
        let magic = Data("Cr24".utf8)
        XCTAssertEqual(try Store.archive(zip), zip)
        XCTAssertEqual(try Store.archive(magic + Data([3, 0, 0, 0, 5, 0, 0, 0, 1, 2, 3, 4, 5]) + zip), zip)
        XCTAssertEqual(try Store.archive(magic + Data([2, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0, 0, 1, 2, 3]) + zip), zip)
        XCTAssertThrowsError(try Store.archive(magic + Data([3, 0, 0, 0, 255, 255, 255, 255, 1, 2, 3, 4])))
        XCTAssertThrowsError(try Store.archive(Data("<html>".utf8)))
    }

    /// A package signed by a key made for this test.
    func testSignature() throws {
        var made: Unmanaged<CFError>?
        let secret = try XCTUnwrap(SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeRSA,
                                                          kSecAttrKeySizeInBits: 2048] as CFDictionary, &made))
        let plain = try XCTUnwrap(SecKeyCopyPublicKey(secret).flatMap { SecKeyCopyExternalRepresentation($0, nil) }) as Data
        func sized(_ data: Data) -> Data { Data([0x82, UInt8(data.count >> 8), UInt8(data.count & 255)]) + data }
        let algorithm = Data([0x30, 13, 6, 9, 0x2A, 0x86, 0x48, 0x86, 0xF7, 13, 1, 1, 1, 5, 0])
        let key = Data([0x30]) + sized(algorithm + Data([3]) + sized(Data([0]) + plain))
        func field(_ number: Int, _ data: Data) -> Data {
            func varint(_ value: Int) -> Data { value < 128 ? Data([UInt8(value)]) : Data([UInt8(value & 127 | 128)]) + varint(value >> 7) }
            return varint(number << 3 | 2) + varint(data.count) + data
        }
        func number(_ value: Int) -> Data { Data((0..<4).map { UInt8(value >> (8 * $0) & 255) }) }
        let hash = Data(SHA256.hash(data: key).prefix(16))
        let id = hash.map { String(UnicodeScalar(97 + ($0 >> 4))) + String(UnicodeScalar(97 + ($0 & 15))) }.joined()
        let zip = Data([0x50, 0x4B, 3, 4, 9, 9, 9])
        let signed = field(1, hash)
        let message = Data("CRX3 SignedData\0".utf8) + number(signed.count) + signed + zip
        let signature = try XCTUnwrap(SecKeyCreateSignature(secret, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, nil)) as Data
        let header = field(2, field(1, key) + field(2, signature)) + field(10000, signed)
        let package = Data("Cr24".utf8) + number(3) + number(header.count) + header + zip
        XCTAssertNoThrow(try Signature.check(package, id: id))
        var changed = package
        changed[changed.count - 1] = 8
        XCTAssertThrowsError(try Signature.check(changed, id: id))
        XCTAssertThrowsError(try Signature.check(package, id: "ddkjiahejlhfcafbddmgiahcphecmpfh"))
        XCTAssertThrowsError(try Signature.check(package.prefix(60), id: id))
    }

    /// Downloads a real extension from each store, then installs and loads it.
    @MainActor
    func testStoreDownloads() async throws {
        let stores: [Store] = [.chrome("ddkjiahejlhfcafbddmgiahcphecmpfh"), .chrome("eimadpbcbfnmbkopoojfekhnkhdbieeh"),
                               .edge("ifoakfbpdcdoeenechcleahebpibofpc"), .firefox("darkreader")]
        for store in stores {
            do {
                let file = try await store.download()
                XCTAssertFalse(file.permissions.isEmpty, store.id)
                print("STORE \(store.id): \(file.name), \(file.data.count) bytes, warnings: \(file.warnings)")
                try file.install()
                defer { try? FileManager.default.removeItem(at: ExtensionFile.directory.appending(path: store.id + ".zip")) }
                var extensions = AddOns()
                await extensions.prepare(try XCTUnwrap(Core.run("", "").state))
                XCTAssertNotNil(extensions.contexts[store.id], "\(store.id): \(extensions.failures)")
            } catch { XCTFail("\(store.id): \(error)") }
        }
    }

    @MainActor
    func testPageFont() async throws {
        let settings = UserDefaults.standard
        let before = settings.string(forKey: Theme.storage)
        defer { settings.set(before, forKey: Theme.storage) }
        let browser = Browser()
        await browser.prepare()
        browser.newTab(true)
        let web = try XCTUnwrap(browser.web)
        let page = """
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
        <style>p.a { font-family: Georgia !important }</style><p class="a">Text</p><pre>code</pre>
        """
        func family(_ element: String) async throws -> String {
            try await web.evaluateJavaScript("getComputedStyle(document.querySelector('\(element)')).fontFamily") as? String ?? ""
        }
        func wait(for expected: String) async throws {
            for _ in 0..<100 {
                if (try? await family("p"))?.contains(expected) == true { return }
                try await Task.sleep(nanoseconds: 50_000_000)
            }
            let found = try await family("p")
            XCTFail("Expected \(expected), found \(found)")
        }
        settings.set("nothing", forKey: Theme.storage)
        web.loadHTMLString(page, baseURL: URL(string: "https://example.org"))
        try await wait(for: "Helium Page Font")
        let code = try await family("pre")
        XCTAssertFalse(code.contains("Helium"))
        let ready = try await web.evaluateJavaScript("[...document.fonts].filter(f => f.status == 'loaded').length") as? Int
        XCTAssertEqual(ready, 2)
        // Pages that are already open change with the theme.
        settings.set("helium", forKey: Theme.storage)
        browser.applyPageFont()
        try await wait(for: "Georgia")
        settings.set("glass", forKey: Theme.storage)
        browser.applyPageFont()
        try await wait(for: "-apple-system")
    }

    /// Websites must see Safari on an iPhone, and a page must have a phone's width from its first moment.
    @MainActor
    func testMobileSites() async throws {
        let browser = Browser()
        await browser.prepare()
        browser.newTab(true)
        let web = try XCTUnwrap(browser.web)
        let page = "<meta name='viewport' content='width=device-width'><script>window.early = innerWidth</script><p>Text</p>"
        func look() async throws -> (agent: String, early: Int, width: Int) {
            web.loadHTMLString(page, baseURL: URL(string: "https://example.org"))
            for _ in 0..<100 {
                try await Task.sleep(nanoseconds: 50_000_000)
                if !web.isLoading, (try? await web.evaluateJavaScript("window.early")) is Int { break }
            }
            let agent = try await web.evaluateJavaScript("navigator.userAgent") as? String ?? ""
            let early = try await web.evaluateJavaScript("window.early") as? Int ?? 0
            let width = try await web.evaluateJavaScript("innerWidth") as? Int ?? 0
            print("SITE own \(agent) early \(early) width \(width)")
            return (agent, early, width)
        }
        let phone = try await look()
        for part in ["iPhone", "Version/", "Mobile/", "Safari/"] { XCTAssertTrue(phone.agent.contains(part), phone.agent) }
        XCTAssertEqual(CGFloat(phone.early), UIScreen.main.bounds.width, accuracy: 1)
        XCTAssertEqual(phone.width, phone.early)
        web.desktop = true
        let desktop = try await look()
        XCTAssertTrue(desktop.agent.contains("Macintosh"), desktop.agent)
        XCTAssertFalse(desktop.agent.contains("Mobile"), desktop.agent)
        web.desktop = false
        let back = try await look()
        XCTAssertEqual(back.agent, phone.agent)
    }

    /// Opens popular sites as they are served with and without Safari's name. Runs only with SITES=1.
    @MainActor
    func testSites() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SITES"] == "1")
        let sites = ["https://www.google.com/search?q=helium", "https://duckduckgo.com/?q=helium", "https://www.youtube.com/",
                     "https://www.reddit.com/", "https://www.amazon.com/", "https://github.com/", "https://www.bbc.com/",
                     "https://www.instagram.com/", "https://x.com/", "https://discord.com/", "https://www.tiktok.com/",
                     "https://www.roblox.com/"]
        let script = "JSON.stringify({url: location.href.slice(0, 60), width: innerWidth, page: document.documentElement.scrollWidth, "
            + "viewport: (document.querySelector('meta[name=viewport]') || {}).content || 'none', title: document.title.slice(0, 40)})"
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first)
        for site in sites {
            let host = URL(string: site)?.host ?? "site"
            let pair = [false, true].map { named in
                let configuration = WKWebViewConfiguration()
                configuration.websiteDataStore = .nonPersistent()
                if named { configuration.applicationNameForUserAgent = BrowserTab.agent }
                let web = WKWebView(frame: window.bounds, configuration: configuration)
                window.addSubview(web)
                web.load(URLRequest(url: URL(string: site)!))
                return (name: named ? "safari" : "default", web: web)
            }
            try await Task.sleep(nanoseconds: 7_000_000_000)
            // Answers are collected as they come, because a busy page may never give one.
            for (name, web) in pair {
                web.evaluateJavaScript(script) { found, _ in print("SITE \(name) \(site) \(found ?? "nothing")") }
                web.takeSnapshot(with: nil) { [weak self] picture, _ in
                    guard let picture else { return }
                    let shot = XCTAttachment(image: picture)
                    shot.name = "\(host)-\(name)"
                    shot.lifetime = .keepAlways
                    self?.add(shot)
                }
            }
            try await Task.sleep(nanoseconds: 2_000_000_000)
            for (_, web) in pair {
                web.stopLoading()
                web.removeFromSuperview()
            }
        }
    }
}
