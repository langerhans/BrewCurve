import SwiftData
import XCTest
@testable import BrewLog

/// A changed recipe reaches the setups on the Brew tab.
@MainActor
final class BrewSetupRefreshTests: XCTestCase {
    private var pourOver: BrewSetup!
    private var espresso: BrewSetup!

    override func setUp() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString))
        pourOver = BrewSetup(scope: .pourOver, defaults: defaults)
        espresso = BrewSetup(scope: .espresso, defaults: defaults)
    }

    private func recipe(espresso: Bool = false) throws -> Recipe {
        var recipe = try XCTUnwrap(RecipeLibrary.presets.first { $0.method.isEspresso == espresso })
        recipe.id = espresso ? "custom-shot" : "custom-filter"
        recipe.isCustom = true
        return recipe
    }

    private func stored(_ recipes: Recipe...) -> [String: Data] {
        Dictionary(uniqueKeysWithValues: recipes.map { ($0.id, SavedRecipe(recipe: $0).data) })
    }

    private func refresh(from old: [String: Data], to new: [String: Data]) {
        BrewSetup.refresh([pourOver, espresso], from: old, to: new)
    }

    func testTheEditedRecipeIsBrewed() throws {
        let old = try recipe()
        pourOver.select(old)
        let shot = espresso.recipe
        var new = old
        new.name = "Edited"
        new.dose = old.dose + 3
        new.water = old.water + 50
        new.temperature = old.temperature - 2
        refresh(from: stored(old), to: stored(new))
        XCTAssertEqual(pourOver.recipe, new.validated())
        XCTAssertEqual(pourOver.dose, new.dose)
        XCTAssertEqual(pourOver.waterTemp, new.temperature)
        XCTAssertEqual(espresso.recipe, shot)
    }

    func testValuesChangedByHandStay() throws {
        var old = try recipe(espresso: true)
        old.milk = 100
        espresso.select(old)
        espresso.dose = old.dose + 1
        espresso.waterTemp = old.temperature + 1
        espresso.milk = 0
        var new = old
        new.dose = old.dose + 4
        new.temperature = old.temperature - 3
        new.milk = 150
        new.name = "Edited"
        refresh(from: stored(old), to: stored(new))
        XCTAssertEqual(espresso.recipe.name, "Edited")
        XCTAssertEqual(espresso.dose, old.dose + 1)
        XCTAssertEqual(espresso.waterTemp, old.temperature + 1)
        XCTAssertEqual(espresso.milk, 0)
    }

    /// "Brew again" selects the brew's own copy of the recipe, scaled to its dose.
    func testBrewAgainKeepsItsRecipeAndDoseUntilTheRecipeChanges() throws {
        let old = try recipe()
        let brewed = old.scaled(toDose: old.dose + 5)
        pourOver.select(brewed)
        let shot = try recipe(espresso: true)
        refresh(from: stored(old), to: stored(old, shot))
        XCTAssertEqual(pourOver.recipe, brewed, "another recipe changed")

        var new = old
        new.name = "Edited"
        refresh(from: stored(old), to: stored(new))
        XCTAssertEqual(pourOver.recipe.name, "Edited")
        XCTAssertEqual(pourOver.dose, old.dose + 5)
    }

    func testARecipeForTheOtherModeLeavesTheSetup() throws {
        let old = try recipe()
        pourOver.select(old)
        var new = old
        new.method = .espresso
        refresh(from: stored(old), to: stored(new))
        XCTAssertNotEqual(pourOver.recipe.id, old.id)
        XCTAssertFalse(pourOver.recipe.method.isEspresso)
    }

    func testDeletingTheRecipeChangesNothing() throws {
        let old = try recipe()
        pourOver.select(old)
        refresh(from: stored(old), to: [:])
        XCTAssertEqual(pourOver.recipe, old)
    }

    func testAnImportedRecipeFileUpdatesTheSetup() throws {
        let container = try ModelContainer(for: Bean.self, Equipment.self, Brew.self, SavedRecipe.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        func saved() throws -> [String: Data] {
            Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<SavedRecipe>()).map { ($0.id, $0.data) })
        }
        let old = try recipe()
        _ = try DataImporter.importData(RecipeFile.encode([old]), into: context)
        let before = try saved()
        pourOver.select(old)
        var new = old
        new.water = old.water + 40
        _ = try DataImporter.importData(RecipeFile.encode([new]), into: context)
        refresh(from: before, to: try saved())
        XCTAssertEqual(pourOver.recipe.water, old.water + 40)
    }
}
