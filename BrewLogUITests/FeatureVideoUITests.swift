import XCTest

/// Walks through the new features at a pace made for watching. Only runs when ios-ui.yml is started by hand with
/// "video", which records the Simulator's screen; it checks nothing, and a step that can't be done is passed over.
final class FeatureVideoUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments += ["-demoScale", "YES", "-setup.recipeID", "everyday-3-pour", "-reviewReminder", "0",
                                "-onboardingDone", "YES", "-rinsePaper", "YES", "-weighBeansFirst", "YES",
                                "-appearance.mode", "dark"]
    }

    private func button(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    private func item(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// Marks the moment in the exported attachments, to find the scene in the recording.
    private func mark(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func tap(_ element: XCUIElement, wait: TimeInterval = 6, pause: UInt32 = 2) {
        guard element.waitForExistence(timeout: wait), element.isHittable else { return }
        element.tap()
        sleep(pause)
    }

    private func tap(_ element: XCUIElement, x: Double) {
        guard element.waitForExistence(timeout: 6) else { return }
        element.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap()
        sleep(2)
    }

    private func startBrew() {
        tap(button("Start brew"), wait: 15)
        tap(app.buttons["Rinsed"])
        tap(app.buttons["brew.tare"])
        tap(app.buttons["Skip weighing"], pause: 3)
        tap(app.buttons["Ready"], pause: 1)
    }

    private func finishBrew() {
        let finish = button("Hold to finish")
        if finish.waitForExistence(timeout: 5) { finish.press(forDuration: 2) }
        sleep(3)
    }

    func testFeatureTour() throws {
        app.launch()

        // A coffee, so the review can judge the beans too.
        tap(app.tabBars.buttons["Beans"], wait: 20)
        tap(app.buttons["Add beans"].firstMatch)
        let name = app.textFields.firstMatch
        if name.waitForExistence(timeout: 5) { name.tap(); name.typeText("Ethiopia Guji") }
        tap(app.navigationBars.buttons["Save"].firstMatch, pause: 1)
        tap(app.navigationBars.buttons["Done"].firstMatch, wait: 1, pause: 1)
        tap(app.tabBars.buttons["Brew"])
        app.scrollViews.firstMatch.swipeUp()
        let beans = app.buttons["picker.Beans"]
        if beans.waitForExistence(timeout: 3), !beans.label.contains("Guji") {
            tap(beans)
            tap(button("Ethiopia Guji"))
        }
        app.scrollViews.firstMatch.swipeDown()
        sleep(1)

        mark("v01-first-brew")
        startBrew()
        mark("v02-pouring")
        sleep(100)
        mark("v03-finish")
        finishBrew()

        mark("v04-rating")
        let stars = item("rating.stars")
        tap(stars, x: 0.65)
        tap(stars, x: 0.85)
        tap(stars, x: 0.95)
        sleep(1)
        tap(app.buttons["rating.best"])
        tap(app.buttons["rating.details"])
        app.swipeUp(velocity: .slow)
        tap(item("Aroma"), x: 0.8)
        tap(item("Sweetness"), x: 0.65)
        tap(item("Acidity"), x: 0.65)
        tap(item("Body"), x: 0.5)
        mark("v05-coffee")
        app.swipeUp(velocity: .slow)
        tap(button("Standout"))
        tap(button("Buy again"))
        sleep(1)
        tap(app.navigationBars.buttons["Save"])

        mark("v06-beans")
        tap(app.tabBars.buttons["Beans"], pause: 3)

        // The same coffee again: the first brew is the best cup now.
        tap(app.tabBars.buttons["Brew"])
        startBrew()
        mark("v07-best-cup")
        sleep(38)

        // The Live Activity in the Dynamic Island.
        mark("v08-live-activity")
        XCUIDevice.shared.press(.home)
        sleep(4)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.035)).press(forDuration: 1.5)
        sleep(5)
        mark("v09-expanded")
        app.activate()
        sleep(4)
        tap(app.buttons["brew.close"])
        tap(app.buttons["Discard"].firstMatch)

        mark("v10-sounds")
        tap(app.tabBars.buttons["Gear"])
        tap(button("Settings"))
        tap(button("Sound, haptics"))
        tap(button("Chime"))
        sleep(1)
        tap(button("Singing bowl"))

        mark("v11-quick-weigh")
        tap(app.tabBars.buttons["Brew"])
        tap(app.buttons["brew.quickWeigh"], pause: 4)
        mark("v12-end")
    }
}
