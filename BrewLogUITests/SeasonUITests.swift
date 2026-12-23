import XCTest

/// The Christmas look, the bag for today, choosing beans, and leaving a brew.
final class SeasonUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-demoScale", "YES", "-onboardingDone", "YES", "-setupBannerDismissed", "YES",
                                "-rinsePaper", "NO", "-weighBeansFirst", "NO", "-reviewReminder", "0",
                                "-season.on", "YES", "-season.theme", "christmas"]
    }

    private func button(containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func addBean(_ name: String) {
        app.buttons["Add beans"].firstMatch.tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(name + "\n")
        // A new bean counts as roasted today, which is too fresh to be suggested.
        let roastDate = app.switches["Roast date known"]
        for _ in 0..<4 where !(roastDate.exists && roastDate.isHittable) { app.swipeUp(velocity: .slow) }
        roastDate.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertEqual(roastDate.value as? String, "0", "the roast date is off")
        app.navigationBars.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(button(containing: name).waitForExistence(timeout: 8))
    }

    func testChristmasAndBeansForToday() throws {
        app.launch()
        app.tabBars.buttons["Beans"].tap()
        XCTAssertTrue(app.buttons["Add beans"].firstMatch.waitForExistence(timeout: 15))
        addBean("Ethiopia Guji")
        addBean("Milky Cake")
        snapshot("x1-beans")

        app.tabBars.buttons["Brew"].tap()
        let wish = app.staticTexts["Merry Christmas"]
        XCTAssertTrue(wish.waitForExistence(timeout: 5))
        let use = button(containing: "Use these beans")
        XCTAssertTrue(use.waitForExistence(timeout: 5), "two new bags: one is suggested")
        sleep(1)
        snapshot("x2-christmas")
        for _ in 0..<5 { wish.tap() }
        snapshot("x3-snowstorm")
        use.tap()
        XCTAssertTrue(use.waitForNonExistence(timeout: 5), "taken: the suggestion is done")

        let picker = app.buttons["picker.Beans"]
        for _ in 0..<3 where !(picker.exists && picker.isHittable) { app.scrollViews.firstMatch.swipeUp(velocity: .slow) }
        snapshot("x4-beans-chosen")
        picker.tap()
        XCTAssertTrue(app.navigationBars["Choose beans"].waitForExistence(timeout: 5))
        sleep(1)
        snapshot("x5-choose-beans")
        app.collectionViews.buttons.matching(NSPredicate(format: "label CONTAINS 'Milky Cake'")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Choose beans"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(picker.label.contains("Milky Cake"), "got \(picker.label)")

        for tab in ["Recipes", "Gear"] {
            app.tabBars.buttons[tab].tap()
            sleep(1)
            snapshot("x6-\(tab)")
        }

        // Closing a running brew asks right at the ✕.
        app.tabBars.buttons["Brew"].tap()
        button(containing: "Start brew").tap()
        XCTAssertTrue(button(containing: "Ready").waitForExistence(timeout: 8))
        button(containing: "Ready").tap()
        XCTAssertTrue(button(containing: "Finish").waitForExistence(timeout: 20))
        app.buttons["brew.close"].tap()
        let discard = app.buttons["Discard"].firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        snapshot("x7-discard")
        if #available(iOS 26.0, *) {
            XCTAssertLessThan(discard.frame.midY, app.frame.midY, "the question belongs to the button at the top")
        }
        discard.tap()
        XCTAssertTrue(button(containing: "Start brew").waitForExistence(timeout: 8))
    }
}
