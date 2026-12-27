import XCTest

/// Walks through the browser's interface and attaches a screenshot of each screen to the results.
final class InterfaceTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        XCUIDevice.shared.appearance = .light
    }

    private func capture(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func open(_ text: String) {
        app.buttons["address"].tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(text + "\n")
    }

    func testLight() { walk(.light) }
    func testDark() { walk(.dark) }

    private func walk(_ appearance: XCUIDevice.Appearance) {
        let suffix = appearance == .dark ? "dark" : "light"
        XCUIDevice.shared.appearance = appearance
        app.launch()
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 20))

        open("example.com")
        let star = app.buttons["Bookmark This Tab"]
        if star.waitForExistence(timeout: 20) { star.tap() }
        XCTAssertTrue(app.buttons["Remove Bookmark"].waitForExistence(timeout: 5))
        app.buttons["New Tab"].firstMatch.tap()
        open("https://www.wikipedia.org/")
        XCTAssertTrue(app.buttons["Bookmark This Tab"].waitForExistence(timeout: 20))
        capture("page-\(suffix)")

        app.buttons["address"].tap()
        app.textFields.firstMatch.typeText("exam")
        XCTAssertGreaterThan(app.buttons.matching(identifier: "suggestion").count, 1)
        capture("suggestions-\(suffix)")
        app.buttons["Cancel"].tap()

        app.buttons["New Tab"].firstMatch.tap()
        capture("new-tab-\(suffix)")

        app.buttons["Menu"].tap()
        XCTAssertTrue(app.buttons["New Incognito Tab"].waitForExistence(timeout: 5))
        capture("menu-\(suffix)")
        app.buttons["New Incognito Tab"].tap()
        XCTAssertTrue(app.staticTexts["You’ve gone Incognito"].waitForExistence(timeout: 5))
        capture("incognito-\(suffix)")

        app.buttons["Search Tabs"].tap()
        XCTAssertTrue(app.buttons["Close Incognito Tabs"].waitForExistence(timeout: 5))
        capture("tabs-\(suffix)")
        app.buttons["Close Incognito Tabs"].tap()
        app.buttons["Done"].tap()

        app.buttons["Menu"].tap()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["Import Extension ZIP"].waitForExistence(timeout: 5))
        capture("settings-\(suffix)")
    }
}
