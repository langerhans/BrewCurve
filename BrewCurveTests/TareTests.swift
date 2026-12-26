import XCTest
@testable import BrewLog

final class TareTests: XCTestCase {
    override func setUp() { restoreSettings(SettingsKey.demoScale, SettingsKey.autoStopShot) }

    private func session(demoScale: Bool) -> BrewSession {
        let scale = ScaleManager()
        scale.isDemo = demoScale
        return BrewSession(recipe: RecipeLibrary.blankRecipe(), scale: scale)
    }

    /// The live brew screen offers Tare whenever the scale shows a weight before the pour.
    func testTareIsOfferedWithAScaleBeforeTheBrew() {
        let withScale = session(demoScale: true)
        XCTAssertEqual(withScale.phase, .preparing)
        XCTAssertTrue(withScale.canTare)
        XCTAssertFalse(session(demoScale: false).canTare)
    }

    /// "Start shot" right after Ready: the tare hasn't reached the scale yet, so it still shows the cup. That weight
    /// must not count as the shot (it stopped the machine after a second).
    func testTheCupBeforeTheTareDoesNotStopTheShot() throws {
        UserDefaults.standard.set(true, forKey: SettingsKey.autoStopShot)
        let scale = ScaleManager()
        scale.isDemo = true
        let recipe = try XCTUnwrap(RecipeLibrary.presets.first { $0.method.isEspresso })
        let session = BrewSession(recipe: recipe, scale: scale, machine: MachineManager(), quiet: true)
        session.activate()
        defer { session.deactivate() }
        session.ready()
        session.startManually()
        XCTAssertEqual(session.phase, .brewing)

        let start = Date()
        func weigh(_ grams: Double, at seconds: TimeInterval) {
            scale.onWeight?(grams, start.addingTimeInterval(seconds))
        }
        // The cup, before the tare lands: no stop.
        weigh(210, at: 0.2)
        weigh(210, at: 0.5)
        XCTAssertFalse(session.stopRequested)
        // Tared: from here the weight is the shot.
        weigh(0, at: 0.9)
        weigh(10, at: 8)
        XCTAssertFalse(session.stopRequested)
        weigh(recipe.water + 1, at: 25)
        XCTAssertTrue(session.stopRequested)
    }

    /// So the beans can be weighed again.
    func testBackFromTheArmedScreenReturnsToReady() {
        let session = session(demoScale: true)
        session.ready()
        XCTAssertEqual(session.phase, .armed)
        session.stepBack()
        XCTAssertEqual(session.phase, .preparing)
        XCTAssertNil(session.weighedDose)

        session.ready()
        session.startManually()
        session.stepBack()
        XCTAssertEqual(session.phase, .brewing, "only from the armed screen")
    }
}
