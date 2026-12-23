import UIKit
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

    /// `rested`: without a roast date; else the bean counts as roasted today and has to rest for two weeks.
    private func addBean(_ name: String, rested: Bool = true) {
        app.buttons["Add beans"].firstMatch.tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(name + "\n")
        if rested {
            let roastDate = app.switches["Roast date known"]
            for _ in 0..<4 where !(roastDate.exists && roastDate.isHittable) { app.swipeUp(velocity: .slow) }
            roastDate.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            XCTAssertEqual(roastDate.value as? String, "0", "the roast date is off")
        }
        app.navigationBars.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(button(containing: name).waitForExistence(timeout: 8))
    }

    /// How tall the letters of a tab's title are on the screen, in points (24 to 31 in full size, 13 to 20 when the bar shrinks them).
    /// Counted in the screenshot, because the system doesn't list a title view of the app's own among the elements.
    private func titleHeight(_ tab: String) throws -> CGFloat {
        let bar = app.navigationBars[tab]
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        let screen = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        let scale = CGFloat(screen.width) / app.frame.width
        let area = CGRect(x: 16 * scale, y: bar.frame.minY * scale, width: 130 * scale, height: bar.frame.height * scale)
        let part = try XCTUnwrap(screen.cropping(to: area.integral))
        let width = part.width, height = part.height
        var gray = [UInt8](repeating: 255, count: width * height)
        try gray.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        // The letters are black; the darkest red of the hat is brighter.
        let rows = (0..<height).filter { row in gray[(row * width)..<((row + 1) * width)].contains { $0 < 45 } }
        return CGFloat(rows.count) / scale
    }

    func testChristmasAndBeansForToday() throws {
        app.launch()
        app.tabBars.buttons["Beans"].tap()
        XCTAssertTrue(app.buttons["Add beans"].firstMatch.waitForExistence(timeout: 15))
        addBean("Ethiopia Guji")
        addBean("Milky Cake")
        addBean("Blackberry Dust", rested: false)
        XCTAssertTrue(button(containing: "Ready in 14 d").exists, "roasted today: rests for two weeks")
        snapshot("x1-beans")
        button(containing: "Blackberry Dust").tap()
        XCTAssertTrue(app.descendants(matching: .any)["bean.rest"].firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        snapshot("x1b-resting")
        app.navigationBars.buttons.firstMatch.tap()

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
        let resting = app.staticTexts["Still resting"]
        for _ in 0..<2 where !resting.exists { app.collectionViews.firstMatch.swipeUp(velocity: .slow) }
        XCTAssertTrue(resting.exists, "the fresh bag is listed apart")
        snapshot("x5b-still-resting")
        app.collectionViews.buttons.matching(NSPredicate(format: "label CONTAINS 'Milky Cake'")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Choose beans"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(picker.label.contains("Milky Cake"), "got \(picker.label)")

        for tab in ["Recipes", "Journal", "Beans", "Gear"] {
            app.tabBars.buttons[tab].tap()
            sleep(1)
            snapshot("x6-\(tab)")
            XCTAssertGreaterThan(try titleHeight(tab), 22, "\(tab) is as large as without the hat")
        }

        // Frozen: the roast date no longer counts, and the tile is in ice.
        app.tabBars.buttons["Beans"].tap()
        button(containing: "Blackberry Dust").tap()
        app.buttons["bean.edit"].firstMatch.tap()
        let frozen = app.switches["Frozen"]
        for _ in 0..<4 where !(frozen.exists && frozen.isHittable) { app.swipeUp(velocity: .slow) }
        frozen.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        sleep(1)
        snapshot("x8-frozen-editor")
        app.navigationBars.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Frozen"].firstMatch.waitForExistence(timeout: 5))
        snapshot("x8-frozen-detail")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(button(containing: "Frozen").waitForExistence(timeout: 5))
        sleep(1)
        snapshot("x8-frozen-tile")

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
