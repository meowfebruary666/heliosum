import XCTest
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
}
