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
}
