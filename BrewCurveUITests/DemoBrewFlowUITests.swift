import XCTest

/// End-to-end flows with the demo scale. The brew runs in real time (~2.5 min), so these live in their own scheme.
final class DemoBrewFlowUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // Launch arguments land in the UserDefaults argument domain:
        // demo scale, a short recipe, and always show the setup assistant.
        app.launchArguments += ["-demoScale", "YES", "-setup.recipeID", "everyday-3-pour", "-reviewReminder", "0",
                                "-season.on", "NO"]
    }

    private func launch(onboardingDone: Bool, prepare: Bool) {
        app.launchArguments += ["-onboardingDone", onboardingDone ? "YES" : "NO",
                                "-rinsePaper", prepare ? "YES" : "NO", "-weighBeansFirst", prepare ? "YES" : "NO"]
        app.launch()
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

    private func tapNext() {
        let next = app.buttons["onboarding.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        next.tap()
    }

    private func dismissKeyboard() {
        let done = app.toolbars.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 2) { done.tap() }
    }

    /// Every screen on the way to a brew, with its big buttons, and the brew itself.
    func testEveryBrewStep() throws {
        launch(onboardingDone: true, prepare: true)
        let start = button(containing: "Start brew")
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        snapshot("s01-brew-tab")
        start.tap()

        let tare = app.buttons["brew.tare"]
        let rinsed = app.buttons["Rinsed"]
        XCTAssertTrue(rinsed.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(tare.frame.height, 60, "Tare must be easy to hit")
        XCTAssertTrue(app.staticTexts["brew.brewer"].exists, "the brewer to take")
        snapshot("s02-rinse")

        // The Live Activity is there from "Start brew" on: in the Dynamic Island and on the Lock Screen.
        XCUIDevice.shared.press(.home)
        sleep(3)
        snapshot("s02b-island")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.035)).press(forDuration: 1.5)
        sleep(2)
        snapshot("s02c-island-expanded")
        XCUIDevice.shared.press(.home)
        sleep(1)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.005))
            .press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.8)))
        sleep(2)
        snapshot("s02d-lock-screen")
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(rinsed.waitForExistence(timeout: 10))
        rinsed.tap()

        let skipWeighing = app.buttons["Skip weighing"]
        XCTAssertTrue(skipWeighing.waitForExistence(timeout: 5))
        tare.tap()
        sleep(1)
        snapshot("s03-weigh")
        skipWeighing.tap()

        XCTAssertTrue(app.buttons["Weigh the beans"].waitForExistence(timeout: 5))
        sleep(1)
        snapshot("s04-prepare")
        app.buttons["Ready"].tap()

        XCTAssertTrue(app.buttons["brew.back"].waitForExistence(timeout: 5))
        snapshot("s05-armed")
        XCTAssertTrue(button(containing: "Hold to finish").waitForExistence(timeout: 15))
        sleep(20)
        snapshot("s06-brewing")
        // The start lights in the last three seconds before the next pour.
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'UP NEXT'")).firstMatch.waitForExistence(timeout: 60))
        snapshot("s06b-start-lights")

        // The full-screen chart turns into place and back.
        app.buttons["Chart full screen"].tap()
        let close = app.buttons["Close full screen chart"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        sleep(2)
        snapshot("s07-full-screen-chart")
        close.tap()
        XCTAssertTrue(app.buttons["Chart full screen"].waitForExistence(timeout: 5))
    }

    func testEspressoScreens() throws {
        app.launchArguments += ["-brewMode", "espresso"]
        launch(onboardingDone: true, prepare: true)
        let start = button(containing: "Pull shot")
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        snapshot("e01-brew-tab")
        start.tap()
        sleep(2)
        snapshot("e02-first-step")
        let ready = app.buttons["Ready"]
        XCTAssertTrue(ready.waitForExistence(timeout: 5))
        ready.tap()
        sleep(1)
        if ready.exists { snapshot("e03-prepare"); ready.tap(); sleep(1) }
        snapshot("e04-armed")
    }

    /// The guided tour from the Gear tab: every step, with the recipe list opened from the highlighted card.
    func testGuidedTour() throws {
        launch(onboardingDone: true, prepare: true)
        XCTAssertTrue(app.tabBars.buttons["Gear"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Gear"].tap()
        let tour = app.buttons["gear.tour"]
        for _ in 0..<4 where !tour.isHittable { app.swipeUp() }
        tour.tap()

        let next = app.buttons["tour.next"]
        for step in 1...3 {
            XCTAssertTrue(next.waitForExistence(timeout: 5), "step \(step)")
            sleep(1)
            snapshot("t0\(step)")
            next.tap()
        }
        XCTAssertTrue(app.staticTexts["Pick a recipe"].waitForExistence(timeout: 5))
        sleep(1)
        snapshot("t04-recipe")
        app.buttons["brew.recipeHeader"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Choose recipe"].waitForExistence(timeout: 5))
        sleep(1)
        snapshot("t05-recipe-list")
        XCTAssertFalse(app.buttons["tour.skip"].exists, "the tour waits while the recipe list is open")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        sleep(1)
        snapshot("t06-dose")
        next.tap()
        sleep(1)
        snapshot("t07-start")
        next.tap()
        sleep(1)
        snapshot("t08-end")
        next.tap()
        XCTAssertFalse(app.buttons["tour.skip"].waitForExistence(timeout: 2))
    }

    func testSetupAssistantThenDemoBrewAndReview() throws {
        launch(onboardingDone: false, prepare: false)
        // 1. Setup assistant
        let start = app.buttons["onboarding.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        snapshot("0-welcome")
        start.tap()

        let pourOver = app.buttons["tile.Pour-over"]
        XCTAssertTrue(pourOver.waitForExistence(timeout: 5))
        pourOver.tap()
        tapNext()

        app.buttons["tile.Hario V60 02"].tap()
        snapshot("1-brewer")
        tapNext()

        let paper = app.buttons["tile.CAFEC T-90 (Medium-Dark Roast)"]
        XCTAssertTrue(paper.waitForExistence(timeout: 5))
        paper.tap()
        snapshot("2-filter")
        tapNext()

        let comandante = app.buttons["row.Comandante C40"]
        XCTAssertTrue(comandante.waitForExistence(timeout: 5))
        comandante.tap()
        let grind = app.textFields["onboarding.grind"]
        XCTAssertTrue(grind.waitForExistence(timeout: 5))
        grind.tap()
        grind.typeText("24")
        dismissKeyboard()
        snapshot("3-grinder")
        tapNext()

        let beanName = app.textFields["onboarding.beanName"]
        XCTAssertTrue(beanName.waitForExistence(timeout: 5))
        beanName.tap()
        beanName.typeText("Ethiopia Guji")
        dismissKeyboard()
        snapshot("4-beans")
        tapNext()

        snapshot("5-scale")
        tapNext()
        snapshot("6-done")
        tapNext() // Start brewing

        // The guided tour starts on the Brew tab: skip it here.
        let skipTour = app.buttons["tour.skip"]
        if skipTour.waitForExistence(timeout: 5) { skipTour.tap() }

        // 2. Choices are pre-selected on the Brew tab
        let grinderPicker = app.buttons["picker.Grinder"]
        XCTAssertTrue(grinderPicker.waitForExistence(timeout: 10))
        XCTAssertTrue(grinderPicker.label.contains("Comandante"), "got \(grinderPicker.label)")
        XCTAssertTrue(app.buttons["picker.Beans"].label.contains("Ethiopia Guji"))
        app.scrollViews.firstMatch.swipeUp()
        XCTAssertEqual(app.textFields["grind.value"].value as? String, "24")
        snapshot("7-setup")

        // 3. Brew
        button(containing: "Start brew").tap()
        XCTAssertTrue(button(containing: "Ready").waitForExistence(timeout: 5))
        button(containing: "Ready").tap()

        // Demo scale starts pouring ~2.5 s after Ready; the timer must start automatically.
        let finish = button(containing: "Finish")
        XCTAssertTrue(finish.waitForExistence(timeout: 15), "timer should auto-start on the first pour")
        sleep(36)
        snapshot("8-brewing")
        sleep(32)
        snapshot("9-final-pour")
        sleep(45) // simulated drawdown
        finish.press(forDuration: 2)

        // 4. Review
        let sour = button(containing: "Too sour")
        XCTAssertTrue(sour.waitForExistence(timeout: 10))
        snapshot("10a-review-chart")
        // Sliding over the stars picks a value in between.
        let stars = app.descendants(matching: .any)["rating.stars"]
        XCTAssertTrue(stars.waitForExistence(timeout: 5))
        stars.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: stars.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.5)))
        XCTAssertTrue((stars.value as? String ?? "").hasSuffix("of 5 stars"), "got \(stars.value ?? "nothing")")
        sour.tap()
        app.buttons["rating.details"].tap()
        sleep(1)
        snapshot("10b-rating-details")
        app.swipeUp()
        app.swipeUp()
        snapshot("10-suggestions")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'clicks'")).firstMatch.exists,
                      "grind suggestion should name a concrete setting")
        app.navigationBars.buttons["Save"].tap()

        // 5. Journal
        app.tabBars.buttons["Journal"].tap()
        XCTAssertTrue(app.staticTexts["Everyday 3-Pour"].firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        snapshot("11-journal")
        app.staticTexts["Everyday 3-Pour"].firstMatch.tap()
        XCTAssertTrue(app.buttons["brew.edit"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["brew.tds"].exists, "no refractometer, no TDS field")

        // Deleted from the editor, and back again.
        app.buttons["brew.edit"].tap()
        XCTAssertTrue(app.buttons["brew.delete"].waitForExistence(timeout: 5))
        snapshot("11a-edit-brew")
        app.buttons["brew.delete"].tap()
        XCTAssertTrue(app.buttons["Delete"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Delete"].firstMatch.tap()
        let undo = app.buttons["undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Everyday 3-Pour"].exists, "the brew is gone from the journal")
        snapshot("11b-deleted")
        undo.tap()
        XCTAssertTrue(app.staticTexts["Everyday 3-Pour"].firstMatch.waitForExistence(timeout: 5))

        // 6. Beans: the tile opens the coffee's page, Finished folds.
        app.tabBars.buttons["Beans"].tap()
        let bean = button(containing: "Ethiopia Guji")
        XCTAssertTrue(bean.waitForExistence(timeout: 5))
        sleep(1)
        snapshot("12-beans")
        bean.tap()
        XCTAssertTrue(app.buttons["bean.edit"].waitForExistence(timeout: 5))
        sleep(1)
        snapshot("13-bean")
        app.buttons["bean.edit"].tap()
        let finished = app.buttons["Finished: bag empty, archive"]
        XCTAssertTrue(finished.waitForExistence(timeout: 5))
        finished.tap()
        XCTAssertTrue(app.buttons["bean.edit"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        let fold = app.buttons["beans.finished"]
        XCTAssertTrue(fold.waitForExistence(timeout: 5))
        XCTAssertTrue(bean.exists)
        fold.tap()
        XCTAssertTrue(bean.waitForNonExistence(timeout: 5), "the finished beans fold away")
        snapshot("14-beans-folded")

        // 7. Recipes with the filter, and one recipe.
        app.tabBars.buttons["Recipes"].tap()
        let v60 = app.buttons["recipes.filter.v60"]
        XCTAssertTrue(v60.waitForExistence(timeout: 5))
        v60.tap()
        sleep(1)
        snapshot("15-recipes")
        // The list builds its rows while scrolling.
        let recipe = button(containing: "Everyday 3-Pour")
        for _ in 0..<5 where !(recipe.exists && recipe.isHittable) { app.swipeUp(velocity: .slow) }
        recipe.tap()
        XCTAssertTrue(button(containing: "Brew this").waitForExistence(timeout: 5))
        sleep(2)
        snapshot("16-recipe")
    }

    /// The widgets' contents, drawn by the app (a test can't put widgets on the Home Screen).
    func testWidgetGallery() throws {
        for page in ["small", "medium", "large"] {
            app.launchArguments = ["-widgetGallery", page]
            app.launch()
            XCTAssertTrue(app.staticTexts["Ultimate V60"].firstMatch.waitForExistence(timeout: 15))
            snapshot("widgets-\(page)")
        }
    }

    /// German is picked on the first page of the settings, changes the app at once and is still there after a restart.
    func testGermanInSettings() throws {
        launch(onboardingDone: true, prepare: false)
        XCTAssertTrue(app.tabBars.buttons["Gear"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Gear"].tap()
        button(containing: "Settings").tap()
        let german = app.buttons["Deutsch"]
        XCTAssertTrue(german.waitForExistence(timeout: 5))
        snapshot("l01-settings-english")
        german.tap()
        // Back to English even if a check fails: the choice outlives this test.
        addTeardownBlock { [app] in
            guard let app, app.tabBars.buttons["Ausrüstung"].exists else { return }
            app.tabBars.buttons["Ausrüstung"].tap()
            let settings = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Einstellungen")).firstMatch
            if settings.waitForExistence(timeout: 5) { settings.tap() }
            app.buttons["English"].tap()
        }
        XCTAssertTrue(app.tabBars.buttons["Rezepte"].waitForExistence(timeout: 10))
        snapshot("l02-german")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Rezepte"].waitForExistence(timeout: 15))
        snapshot("l03-german-after-restart")
    }

    func testSkipSetupToQuickWeigh() throws {
        launch(onboardingDone: false, prepare: false)
        let justWeigh = app.buttons["onboarding.justWeigh"]
        XCTAssertTrue(justWeigh.waitForExistence(timeout: 10))
        justWeigh.tap()

        XCTAssertTrue(app.staticTexts["Quick weigh"].waitForExistence(timeout: 5))
        app.buttons["quickweigh.tare"].tap()
        XCTAssertTrue(app.staticTexts["Start pouring, the timer starts automatically"].waitForExistence(timeout: 5))
        snapshot("w-quick-weigh")
        app.buttons["quickweigh.close"].tap()

        // Setup can be done later: from the Gear tab.
        XCTAssertTrue(app.tabBars.buttons["Gear"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Gear"].tap()
        app.buttons["gear.setupAssistant"].tap()
        XCTAssertTrue(app.buttons["onboarding.start"].waitForExistence(timeout: 5))
        snapshot("w-assistant-again")
    }
}
