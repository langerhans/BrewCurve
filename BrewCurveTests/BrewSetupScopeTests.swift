import XCTest
@testable import BrewLog

final class BrewSetupScopeTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        UserDefaults(suiteName: UUID().uuidString)!
    }

    func testScopesDoNotShareKeys() throws {
        let defaults = freshDefaults()
        let espresso = BrewSetup(scope: .espresso, defaults: defaults)
        let shot = try XCTUnwrap(RecipeLibrary.presets.first { $0.method.isEspresso })
        let bean = UUID()
        espresso.select(shot)
        espresso.beanID = bean

        let pourOver = BrewSetup(scope: .pourOver, defaults: defaults)
        XCTAssertNotEqual(pourOver.recipe.id, shot.id)
        XCTAssertNil(pourOver.beanID)

        let espressoAgain = BrewSetup(scope: .espresso, defaults: defaults)
        XCTAssertEqual(espressoAgain.recipe.id, shot.id)
        XCTAssertEqual(espressoAgain.beanID, bean)
    }

    /// Other keys would lose what is stored on people's phones.
    func testReadsTheStoredKeys() {
        let defaults = freshDefaults()
        defaults.set("rao-v60", forKey: "setup.recipeID")
        defaults.set("espresso-ristretto", forKey: "espresso.recipeID")
        XCTAssertEqual(BrewSetup(scope: .pourOver, defaults: defaults).recipe.id, "rao-v60")
        XCTAssertEqual(BrewSetup(scope: .espresso, defaults: defaults).recipe.id, "espresso-ristretto")
    }

    func testDefaultsPerScope() {
        let defaults = freshDefaults()
        XCTAssertTrue(BrewSetup(scope: .espresso, defaults: defaults).recipe.method.isEspresso)
        XCTAssertFalse(BrewSetup(scope: .pourOver, defaults: defaults).recipe.method.isEspresso)
    }

    func testEspressoRecipeInPourOverSetupMovesOver() throws {
        let defaults = freshDefaults()
        let shot = try XCTUnwrap(RecipeLibrary.presets.first { $0.method.isEspresso })
        let grinder = UUID()
        // Before the switch existed, an espresso recipe lived in the one (pour-over) setup.
        defaults.set(shot.id, forKey: "setup.recipeID")
        defaults.set(grinder.uuidString, forKey: "setup.grinderID")
        let pourOver = BrewSetup(scope: .pourOver, defaults: defaults)
        let espresso = BrewSetup(scope: .espresso, defaults: defaults)

        XCTAssertTrue(BrewSetup.moveEspressoRecipe(from: pourOver, to: espresso))
        XCTAssertEqual(espresso.recipe.id, shot.id)
        XCTAssertEqual(espresso.grinderID, grinder)
        XCTAssertFalse(pourOver.recipe.method.isEspresso)
        XCTAssertFalse(BrewSetup.moveEspressoRecipe(from: pourOver, to: espresso))
    }

    func testExplicitGrindIsPinnedUntilBeanOrGrinderChanges() {
        let setup = BrewSetup(defaults: freshDefaults())
        setup.beanID = UUID()
        setup.grinderID = UUID()
        setup.pinGrind(24)
        XCTAssertEqual(setup.grindValue, 24)
        XCTAssertTrue(setup.isGrindPinned, "recommendations must not overwrite an explicitly set grind")
        setup.beanID = UUID()
        XCTAssertFalse(setup.isGrindPinned, "a different bean gets its own recommendation again")
    }

    func testSwitchingGrindersNeverCarriesTheNumberOver() {
        let setup = BrewSetup(defaults: freshDefaults())
        setup.select(RecipeLibrary.blankRecipe())
        let comandante = EquipmentPreset.grinders[0].makeEquipment()
        let kUltra = EquipmentPreset.grinders[1].makeEquipment()
        XCTAssertEqual(kUltra.grinderSpec.defaultGrind, 7.5, "the preset's starting value is stored with the grinder")

        setup.grinderID = comandante.id
        setup.restoreGrind(for: comandante, recommendation: nil, lastBrew: nil)
        XCTAssertEqual(setup.grindValue, 24, "starts at the preset's starting value")
        setup.grindValue = 26
        setup.rememberGrind()

        setup.grinderID = kUltra.id
        setup.restoreGrind(for: kUltra, recommendation: nil, lastBrew: nil)
        XCTAssertEqual(setup.grindValue, 7.5, "26 clicks mean nothing on the K-Ultra")

        setup.grinderID = comandante.id
        setup.restoreGrind(for: comandante, recommendation: GrindRecommendation(value: 22, reason: ""), lastBrew: .distantPast)
        XCTAssertEqual(setup.grindValue, 26, "the setting made by hand comes back")

        setup.grinderID = nil
        setup.restoreGrind(for: nil, recommendation: nil, lastBrew: nil)
        XCTAssertNil(setup.grindValue)
    }
}
