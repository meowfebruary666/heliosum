import XCTest

/// Walks through the browser's interface and attaches a screenshot of each screen to the results.
final class InterfaceTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
    }

    private func capture(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Checks the color of the window frame. scripts/check-ios.sh sets the appearance before each run;
    /// setting it here only helps when a test is started from Xcode.
    private func waitForAppearance(_ appearance: XCUIDevice.Appearance) {
        for _ in 0..<10 {
            if isDark(XCUIScreen.main.screenshot().image) == (appearance == .dark) { return }
            XCUIDevice.shared.appearance = appearance
            Thread.sleep(forTimeInterval: 1)
        }
        capture("wrong-appearance")
        XCTFail("The interface did not follow the system appearance (\(XCUIDevice.shared.appearance.rawValue))")
    }

    /// Reads the left edge of the new tab page or of the status bar's backdrop.
    private func isDark(_ image: UIImage) -> Bool {
        guard let screen = image.cgImage,
              let edge = screen.cropping(to: CGRect(x: 0, y: screen.height / 40, width: 2, height: 2)) else { return false }
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        context?.draw(edge, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        guard let gray = context?.data?.load(as: UInt8.self) else { return false }
        return gray < 128
    }

    private func open(_ text: String) {
        app.buttons["address"].tap()
        let field = app.textFields["field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(text + "\n")
    }

    private func launch(_ theme: String, _ appearance: XCUIDevice.Appearance) {
        app.launchArguments = ["-theme", theme]
        app.launch()
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 20))
        waitForAppearance(appearance)
    }

    private func menu(_ item: String) {
        app.buttons["Menu"].tap()
        XCTAssertTrue(app.buttons[item].waitForExistence(timeout: 5), item)
        app.buttons[item].tap()
    }

    func testLight() { walk(.light) }
    func testDark() { walk(.dark) }

    /// Opens each sheet from the menu in every theme.
    func testSheetsLight() { sheets(.light) }
    func testSheetsDark() { sheets(.dark) }

    private func sheets(_ appearance: XCUIDevice.Appearance) {
        continueAfterFailure = true
        for theme in ["glass", "helium", "nothing", "material"] {
            launch(theme, appearance)
            let suffix = appearance == .dark ? "dark" : "light"
            app.buttons["Menu"].tap()
            XCTAssertTrue(app.buttons["New Incognito Tab"].waitForExistence(timeout: 5))
            capture("\(theme)-menu-\(suffix)")
            app.buttons["History"].tap()
            XCTAssertTrue(app.buttons["sheet-done"].waitForExistence(timeout: 5))
            capture("\(theme)-history-\(suffix)")
            app.buttons["sheet-done"].tap()
            XCTAssertTrue(app.buttons["sheet-done"].waitForNonExistence(timeout: 5))
            for item in ["Bookmarks", "Settings"] {
                menu(item)
                let opened = app.buttons["sheet-done"].waitForExistence(timeout: 5) && app.staticTexts[item].exists
                XCTAssertTrue(opened, "\(item) did not open in \(theme)")
                if item == "Settings" || !opened {
                    capture("\(theme)-\(opened ? "" : "failed-")\(item.lowercased())-\(suffix)")
                }
                if opened {
                    if item == "Settings" { askToClear(theme, suffix) }
                    app.buttons["sheet-done"].tap()
                    XCTAssertTrue(app.buttons["sheet-done"].waitForNonExistence(timeout: 5))
                } else {
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.4)).tap()
                }
            }
            app.terminate()
        }
    }

    /// Flips a switch and opens a dialog at the end of Settings, without deleting anything.
    private func askToClear(_ theme: String, _ suffix: String) {
        let toggle = app.switches["Reading Focus"]
        let delete = app.buttons["Delete Browsing Data"]
        for _ in 0..<4 where !(delete.exists && delete.isHittable) { app.swipeUp() }
        capture("\(theme)-settings2-\(suffix)")
        delete.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "No dialog in \(theme)")
        capture("\(theme)-dialog-\(suffix)")
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        for _ in 0..<3 where !(toggle.exists && toggle.isHittable) { app.swipeDown() }
        XCTAssertTrue(toggle.exists, "No switch in \(theme)")
    }

    /// Runs the animations. scripts/check-ios.sh records them, and the marks say where each one is in the video.
    func testMotion() {
        func mark(_ name: String) { print("MOTION \(name) \(Date().timeIntervalSince1970)") }
        for theme in ["helium", "glass", "nothing", "material"] {
            app.launchArguments = ["-theme", theme]
            mark("\(theme)-launch")
            app.launch()
            XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 20))
            Thread.sleep(forTimeInterval: 2)
            // The tap must land on an empty new tab page, not on a website.
            menu("New Tab")
            Thread.sleep(forTimeInterval: 1.5)
            mark("\(theme)-touch")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.26)).tap()
            Thread.sleep(forTimeInterval: 1.5)
            open("example.com")
            XCTAssertTrue(app.buttons["Reload"].waitForExistence(timeout: 20))
            mark("\(theme)-menu")
            app.buttons["Menu"].tap()
            let add = app.buttons["Add Bookmark"]
            let adding = add.waitForExistence(timeout: 3)
            mark("\(theme)-bookmark")
            (adding ? add : app.buttons["Remove Bookmark"]).tap()
            Thread.sleep(forTimeInterval: 1.5)
            menu("New Tab")
            open("https://en.wikipedia.org/wiki/Helium")
            XCTAssertTrue(app.buttons["Reload"].waitForExistence(timeout: 30))
            // At a finger's pace, to see the bar and the page follow it.
            Thread.sleep(forTimeInterval: 1)
            mark("\(theme)-shrink")
            app.webViews.firstMatch.swipeUp(velocity: XCUIGestureVelocity(500))
            XCTAssertTrue(app.buttons["minimized"].waitForExistence(timeout: 5), "The bar did not shrink in \(theme)")
            Thread.sleep(forTimeInterval: 1)
            mark("\(theme)-grow")
            app.webViews.firstMatch.swipeDown(velocity: XCUIGestureVelocity(500))
            XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5), "The bar did not come back in \(theme)")
            Thread.sleep(forTimeInterval: 1)
            mark("\(theme)-slide")
            app.buttons["address"].swipeRight(velocity: XCUIGestureVelocity(400))
            expectation(for: NSPredicate(format: "value CONTAINS 'example.com'"), evaluatedWith: app.buttons["address"])
            waitForExpectations(timeout: 5)
            app.buttons["address"].swipeLeft(velocity: XCUIGestureVelocity(400))
            expectation(for: NSPredicate(format: "value CONTAINS 'wikipedia.org'"), evaluatedWith: app.buttons["address"])
            waitForExpectations(timeout: 5)
            mark("\(theme)-edit")
            app.buttons["address"].tap()
            XCTAssertTrue(app.textFields["field"].waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 1)
            app.buttons["Cancel"].tap()
            XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 1)
            mark("\(theme)-tabs")
            let bar = app.buttons["address"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            bar.press(forDuration: 0.02, thenDragTo: bar.withOffset(CGVector(dx: 0, dy: -260)), withVelocity: XCUIGestureVelocity(500), thenHoldForDuration: 0)
            XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 1)
            let count = app.buttons.matching(identifier: "tab").count
            mark("\(theme)-close")
            app.buttons.matching(identifier: "Close Tab").firstMatch.tap()
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertLessThan(app.buttons.matching(identifier: "tab").count, max(count, 2))
            mark("\(theme)-open")
            app.buttons.matching(identifier: "tab").firstMatch.tap()
            XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5))
            app.terminate()
        }
        // A launch argument would hold on to its theme, so this starts without one.
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 2)
        menu("Settings")
        for name in ["Liquid Glass", "Nothing", "Material 3", "Helium"] {
            let choice = app.buttons[name]
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            mark("choose-\(name.replacingOccurrences(of: " ", with: ""))")
            choice.tap()
            Thread.sleep(forTimeInterval: 1.5)
            XCTAssertTrue(app.buttons[name].isSelected, name)
            if name == "Material 3" {
                mark("tint")
                app.buttons["Green"].tap()
                Thread.sleep(forTimeInterval: 1.5)
                XCTAssertTrue(app.buttons["Green"].isSelected)
            }
        }
        mark("end")
    }

    /// Adds an extension from its store page and finds it in Settings.
    func testStore() {
        launch("glass", .light)
        open("https://chromewebstore.google.com/detail/dark-reader/eimadpbcbfnmbkopoojfekhnkhdbieeh")
        let add = app.buttons["store"]
        XCTAssertTrue(add.waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 4)
        capture("store-page")
        add.tap()
        let confirm = app.buttons["sheet-done"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 60))
        capture("store-review")
        confirm.tap()
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 30))
        Thread.sleep(forTimeInterval: 5)
        capture("store-added")
        menu("Settings")
        let row = app.staticTexts["Dark Reader"]
        for _ in 0..<4 where !row.exists { app.swipeUp() }
        capture("store-settings")
        XCTAssertTrue(row.exists)
    }

    /// Uses every part of the browser in one theme, then looks at the main screens in the others.
    private func walk(_ appearance: XCUIDevice.Appearance) {
        let suffix = appearance == .dark ? "dark" : "light"
        launch("glass", appearance)
        // New tabs open at the end, so the tabs used below are next to each other whatever was open before.
        menu("New Tab")

        open("example.com")
        XCTAssertTrue(app.buttons["Reload"].waitForExistence(timeout: 20))
        app.buttons["Menu"].tap()
        let add = app.buttons["Add Bookmark"]
        if add.waitForExistence(timeout: 3) && add.isEnabled { add.tap() } else { app.buttons["Remove Bookmark"].tap() }
        menu("New Tab")
        open("https://en.wikipedia.org/wiki/Helium")
        XCTAssertTrue(app.buttons["Reload"].waitForExistence(timeout: 30))
        capture("glass-page-\(suffix)")

        // Reading down shrinks the bar and moving up restores it.
        app.webViews.firstMatch.swipeUp()
        XCTAssertTrue(app.buttons["minimized"].waitForExistence(timeout: 5), "The bar did not shrink")
        capture("glass-minimized-\(suffix)")
        app.webViews.firstMatch.swipeDown()
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5), "The bar did not come back")

        // Sideways moves between tabs.
        app.buttons["address"].swipeRight()
        let example = NSPredicate(format: "value CONTAINS 'example.com'")
        expectation(for: example, evaluatedWith: app.buttons["address"])
        waitForExpectations(timeout: 5)
        app.buttons["address"].swipeLeft()
        expectation(for: NSPredicate(format: "value CONTAINS 'wikipedia.org'"), evaluatedWith: app.buttons["address"])
        waitForExpectations(timeout: 5)

        app.buttons["address"].tap()
        app.textFields["field"].typeText("exam")
        XCTAssertTrue(app.buttons.matching(identifier: "suggestion").element(boundBy: 1).waitForExistence(timeout: 5))
        capture("glass-suggestions-\(suffix)")
        app.buttons["Cancel"].tap()

        app.buttons["Menu"].tap()
        XCTAssertTrue(app.buttons["New Incognito Tab"].waitForExistence(timeout: 5))
        capture("glass-menu-\(suffix)")
        app.buttons["New Incognito Tab"].tap()
        XCTAssertTrue(app.staticTexts["You’ve gone Incognito"].waitForExistence(timeout: 5))
        capture("glass-incognito-\(suffix)")
        menu("Close Incognito Tabs")

        // Up opens all tabs.
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5))
        app.buttons["address"].swipeUp()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5), "Swiping up did not show the tabs")
        capture("glass-tabs-\(suffix)")
        app.buttons["New Tab"].firstMatch.tap()
        capture("glass-start-\(suffix)")

        for theme in ["helium", "nothing", "material"] {
            app.terminate()
            launch(theme, appearance)
            capture("\(theme)-start-\(suffix)")
            app.buttons["address"].swipeRight()
            XCTAssertTrue(app.buttons["Reload"].waitForExistence(timeout: 30))
            capture("\(theme)-page-\(suffix)")
            app.webViews.firstMatch.swipeUp()
            XCTAssertTrue(app.buttons["minimized"].waitForExistence(timeout: 5), "The bar did not shrink in \(theme)")
            capture("\(theme)-minimized-\(suffix)")
            app.webViews.firstMatch.swipeDown()
            XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5), "The bar did not come back in \(theme)")
            app.buttons["page-menu"].tap()
            XCTAssertTrue(app.buttons["Find in Page"].waitForExistence(timeout: 5))
            capture("\(theme)-pagemenu-\(suffix)")
            app.buttons["Show Reader"].tap()
            XCTAssertTrue(app.buttons["sheet-done"].waitForExistence(timeout: 10))
            capture("\(theme)-reader-\(suffix)")
            app.buttons["sheet-done"].tap()
            XCTAssertTrue(app.buttons["sheet-done"].waitForNonExistence(timeout: 5))
            app.buttons["address"].swipeUp()
            XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
            capture("\(theme)-tabs-\(suffix)")
            // Back to the empty tab at the end, where the next theme starts.
            app.buttons["Done"].tap()
            XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 5))
            app.buttons["address"].swipeLeft()
            XCTAssertTrue(app.buttons["Reload"].waitForNonExistence(timeout: 5))
        }
    }
}
