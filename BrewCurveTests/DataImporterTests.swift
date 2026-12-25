import SwiftData
import XCTest
@testable import BrewLog

@MainActor
final class DataImporterTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }

    override func setUp() async throws {
        Lang.current = "en"
        container = try ModelContainer(for: Bean.self, Equipment.self, Brew.self, SavedRecipe.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    func testImportsBeanconquerorBackupOnce() throws {
        let data = Data(ImportTests.backupJSON.utf8)
        let first = try DataImporter.importData(data, into: context)
        XCTAssertEqual(first.brews, 2)
        XCTAssertEqual(first.beans, 1)
        XCTAssertEqual(first.grinders, 1)
        XCTAssertEqual(first.brewers, 1, "finished, unused preparations are skipped")

        let brews = try context.fetch(FetchDescriptor<Brew>(sortBy: [SortDescriptor(\.date)]))
        let brew = try XCTUnwrap(brews.first)
        XCTAssertEqual(brew.recipeName, "My V60")
        XCTAssertEqual(brew.tds, 1.38)
        XCTAssertEqual(brew.beverageWeight, 215)
        XCTAssertEqual(try XCTUnwrap(brew.extractionYield), 215 * 1.38 / 15, accuracy: 0.001)
        XCTAssertEqual(brew.grinderName, "Comandante C40 MK4")
        XCTAssertEqual(brew.grinderSpec?.unit, .clicks, "known grinder gets the preset's scale")
        XCTAssertEqual(brew.grindValue, 24)
        XCTAssertEqual(brew.rating, 4)
        XCTAssertEqual(brew.finalWeight, 250)
        XCTAssertEqual(brew.bean?.name, "Gesha Village")
        XCTAssertEqual(brew.bean?.roastLevel, .mediumLight)
        XCTAssertEqual(brew.bean?.process, .natural)
        XCTAssertEqual(brew.bean?.origin, "Ethiopia, Bench Maji")
        XCTAssertEqual(brew.bean?.remaining, 235)

        let second = brews[1]
        XCTAssertNil(second.grindValue, "no grinder → grind stays text")
        XCTAssertEqual(second.grindSetting, "medium")
        XCTAssertEqual(second.finalWeight, 230, "falls back to the beverage weight")

        let again = try DataImporter.importData(data, into: context)
        XCTAssertEqual(again.brews, 0)
        XCTAssertEqual(again.beans, 0)
        XCTAssertEqual(again.grinders, 0)
        XCTAssertEqual(again.skippedBrews, 2)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Brew>()), 2)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Equipment>()), 2)
    }

    func testImportsRecipesAndUpdatesOnReimport() throws {
        var recipe = RecipeLibrary.blankRecipe()
        recipe.name = "Shared recipe"
        let first = try DataImporter.importData(RecipeFile.encode([recipe]), into: context)
        XCTAssertEqual(first.recipesAdded, 1)

        recipe.name = "Shared recipe v2"
        let second = try DataImporter.importData(RecipeFile.encode([recipe]), into: context)
        XCTAssertEqual(second.recipesUpdated, 1)
        let saved = try context.fetch(FetchDescriptor<SavedRecipe>())
        XCTAssertEqual(saved.compactMap(\.recipe).map(\.name), ["Shared recipe v2"])
    }

    /// samples/backups is read by the tests of all three apps: what one writes, the others have to understand.
    func testKeepsEveryFieldOfTheSharedBackup() throws {
        let file = try ToolsTests.repositoryFile("samples/backups/everything.json")
        _ = try DataImporter.importData(file, into: context)
        let original = try XCTUnwrap(JSONSerialization.jsonObject(with: file) as? [String: Any])
        let written = try XCTUnwrap(JSONSerialization.jsonObject(with: DataImporter.exportBackup(from: context)) as? [String: Any])
        for part in ["data", "samples", "machine"] { assertKept(original[part], written[part], part) }
    }

    /// Every value of `expected` is in `actual`; more is fine.
    private func assertKept(_ expected: Any?, _ actual: Any?, _ path: String) {
        if let object = expected as? [String: Any] {
            for (key, value) in object { assertKept(value, (actual as? [String: Any])?[key], "\(path).\(key)") }
        } else if let list = expected as? [Any] {
            let other = actual as? [Any] ?? []
            XCTAssertEqual(list.count, other.count, "\(path): entries")
            for (i, value) in list.enumerated() where i < other.count { assertKept(value, other[i], "\(path)[\(i)]") }
        } else if let number = expected as? Double {
            XCTAssertEqual(number, actual as? Double ?? .nan, accuracy: 1e-6, path)
        } else {
            XCTAssertEqual(expected as? String, actual as? String, path)
        }
    }

    func testReadsWhatItCanFromTheMessyBackup() throws {
        let backup = try BrewCurveBackup.decode(ToolsTests.repositoryFile("samples/backups/messy.json"))
        XCTAssertEqual(backup.beans.first?.name, "House blend")
        XCTAssertEqual(backup.equipment.map(\.name), ["V60", "Kettle", "Soft"])
        XCTAssertEqual(backup.equipment.last?.waterHardness, 60)
        XCTAssertEqual(backup.brews.count, 2)
        XCTAssertEqual(backup.brews[0].beverageWeight, 214)
        XCTAssertEqual(backup.brews[0].feedback, [.sour, .weak])
        XCTAssertEqual(backup.brews[1].dose, InputLimits.maxDose)
        XCTAssertNil(backup.brews[1].recipe)
        let recipe = try XCTUnwrap(backup.customRecipes.first)
        XCTAssertEqual(backup.customRecipes.count, 1)
        XCTAssertEqual([recipe.water, recipe.temperature, recipe.targetTime, recipe.flowMin, recipe.flowMax], [300, 94, 105, 3, 8])
    }

    func testABackupNeverReplacesYourOwnRecipe() throws {
        let file = try ToolsTests.repositoryFile("samples/backups/everything.json")
        _ = try DataImporter.importData(file, into: context)
        for item in try context.fetch(FetchDescriptor<SavedRecipe>()) {
            var recipe = try XCTUnwrap(item.recipe)
            recipe.name = "newer edit"
            item.recipe = recipe
        }
        let again = try DataImporter.importData(file, into: context)
        XCTAssertEqual(again.recipesAdded + again.recipesUpdated, 0)
        XCTAssertEqual(try context.fetch(FetchDescriptor<SavedRecipe>()).compactMap(\.recipe).map(\.name), ["newer edit", "newer edit"])
    }

    func testABackupWithoutDataIsAnError() {
        XCTAssertThrowsError(try DataImporter.importData(Data(#"{"app": "BrewLog", "format": 1}"#.utf8), into: context))
    }

    func testImportedPresetBecomesACopy() throws {
        let preset = try XCTUnwrap(RecipeLibrary.presets.first)
        _ = try DataImporter.importData(RecipeFile.encode([preset]), into: context)
        let saved = try XCTUnwrap(context.fetch(FetchDescriptor<SavedRecipe>()).first?.recipe)
        XCTAssertNotEqual(saved.id, preset.id)
        XCTAssertEqual(saved.isCustom, true)
        XCTAssertEqual(saved.name, preset.name)
    }

    func testImportsBrewCurveBackupOnce() throws {
        let data = Data(BackupTests.webBackupJSON.utf8)
        let first = try DataImporter.importData(data, into: context)
        XCTAssertEqual(first.beans, 1)
        XCTAssertEqual(first.grinders, 1)
        XCTAssertEqual(first.brewers, 2)
        XCTAssertEqual(first.brews, 2)
        XCTAssertEqual(first.recipesAdded, 1)

        let brews = try context.fetch(FetchDescriptor<Brew>(sortBy: [SortDescriptor(\.date)]))
        let brew = try XCTUnwrap(brews.first)
        XCTAssertEqual(brew.id, BrewCurveBackup.uuid(for: "id-mz3k2-def456"))
        XCTAssertEqual(brew.bean?.name, "Gesha Village", "the bean reference is kept")
        XCTAssertEqual(brew.brewerID, BrewCurveBackup.uuid(for: "id-mz3k1-abc123"))
        XCTAssertEqual(brew.grinderID, UUID(uuidString: BackupTests.grinderID))
        XCTAssertEqual(brew.grindDisplay, "24 clicks")
        XCTAssertEqual(brew.feedback, [.sour, .weak])
        XCTAssertEqual(brew.filterFlow, .fast)
        XCTAssertEqual(brew.samples.count, 4)
        XCTAssertEqual(brews[1].machineSamples.count, 2)

        let gear = try context.fetch(FetchDescriptor<Equipment>())
        XCTAssertTrue(gear.contains { $0.id == brew.brewerID && $0.method == .v60 })

        let again = try DataImporter.importData(data, into: context)
        XCTAssertEqual(again.brews, 0)
        XCTAssertEqual(again.beans, 0)
        XCTAssertEqual(again.grinders + again.brewers, 0)
        XCTAssertEqual(again.skippedBrews, 2)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Brew>()), 2)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Bean>()), 1)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Equipment>()), 3)
    }

    func testBackupRoundTripToAnotherDevice() throws {
        let bean = Bean(name: "Kenya AA", roaster: "Tim Wendelboe")
        bean.roastLevel = .light
        bean.remaining = 180
        let grinder = Equipment(name: "1Zpresso K-Ultra", type: .grinder,
                                grinder: GrinderSpec(unit: .numbers, step: 0.1, adjustStep: 0.3, finerIsLower: true))
        grinder.isFavorite = true
        let filter = Equipment(name: "CAFEC Abaca", type: .filter, filterFlow: .fast, idealRoast: .light)
        context.insert(bean)
        context.insert(grinder)
        context.insert(filter)
        let brew = Brew()
        context.insert(brew)
        brew.recipeID = "custom-x"
        brew.recipeName = "Morning"
        brew.recipe = RecipeLibrary.blankRecipe()
        brew.dose = 15
        brew.finalWeight = 250
        brew.setGrinder(grinder)
        brew.grindValue = 6.4
        brew.setFilter(filter)
        brew.bean = bean
        brew.rating = 4
        brew.feedback = [.sour]
        brew.samples = [WeightSample(t: 0, w: 0), WeightSample(t: 30, w: 50)]
        brew.machineSamples = [MachineSample(t: 1, p: 8.5, c: 93, f: 2)]
        var recipe = RecipeLibrary.blankRecipe()
        recipe.name = "Mine"
        context.insert(SavedRecipe(recipe: recipe))
        try context.save()

        let data = try DataImporter.exportBackup(from: context)

        let other = try ModelContainer(for: Bean.self, Equipment.self, Brew.self, SavedRecipe.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let summary = try DataImporter.importData(data, into: other.mainContext)
        XCTAssertEqual(summary.brews, 1)
        XCTAssertEqual(summary.beans, 1)
        XCTAssertEqual(summary.grinders, 1)
        XCTAssertEqual(summary.recipesAdded, 1)

        let copy = try XCTUnwrap(other.mainContext.fetch(FetchDescriptor<Brew>()).first)
        XCTAssertEqual(copy.id, brew.id)
        XCTAssertEqual(copy.bean?.id, bean.id)
        XCTAssertEqual(copy.bean?.remaining, 180)
        XCTAssertEqual(copy.grinderID, grinder.id)
        XCTAssertEqual(copy.grinderSpec, grinder.grinderSpec)
        XCTAssertEqual(copy.grindDisplay, "6.4")
        XCTAssertEqual(copy.filterFlow, .fast)
        XCTAssertEqual(copy.filterIdealRoast, .light)
        XCTAssertEqual(copy.recipe?.name, brew.recipe?.name)
        XCTAssertEqual(copy.feedback, [.sour])
        XCTAssertEqual(copy.samples, brew.samples)
        XCTAssertEqual(copy.machineSamples, brew.machineSamples)
        XCTAssertEqual(abs(copy.date.timeIntervalSince(brew.date)), 0, accuracy: 0.001)
        let gear = try other.mainContext.fetch(FetchDescriptor<Equipment>())
        XCTAssertEqual(gear.first { $0.id == grinder.id }?.isFavorite, true)
        XCTAssertEqual(try other.mainContext.fetch(FetchDescriptor<SavedRecipe>()).compactMap(\.recipe).map(\.name), ["Mine"])

        // Importing your own backup again adds nothing.
        let again = try DataImporter.importData(data, into: context)
        XCTAssertEqual(again.brews + again.beans + again.grinders + again.brewers, 0)
        XCTAssertEqual(again.skippedBrews, 1)
    }

    func testBackupCarriesPhotosWaterAndExtraction() throws {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 0x10, 0x4A, 0x46, 0x49, 0x46])
        let bean = Bean(name: "Gesha", roaster: "Fritz")
        bean.photo = jpeg
        let water = Equipment(name: "SCA water", type: .water)
        water.waterHardness = 68
        water.waterAlkalinity = 40
        let grinder = Equipment(name: "Custom grinder", type: .grinder,
                                grinder: GrinderSpec(unit: .dial, step: 0.5, adjustStep: 1, defaultGrind: 6, micronsPerStep: 25))
        context.insert(bean)
        context.insert(water)
        context.insert(grinder)
        let brew = Brew()
        context.insert(brew)
        brew.dose = 15
        brew.finalWeight = 250
        brew.bean = bean
        brew.setWater(water)
        brew.tds = 1.36
        try context.save()
        XCTAssertEqual(try XCTUnwrap(brew.extractionYield), 220 * 1.36 / 15, accuracy: 0.001)

        let data = try DataImporter.exportBackup(from: context)
        let other = try ModelContainer(for: Bean.self, Equipment.self, Brew.self, SavedRecipe.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        _ = try DataImporter.importData(data, into: other.mainContext)

        let copy = try XCTUnwrap(other.mainContext.fetch(FetchDescriptor<Brew>()).first)
        XCTAssertEqual(copy.bean?.photo, jpeg)
        XCTAssertEqual(copy.waterID, water.id)
        XCTAssertEqual(copy.waterName, "SCA water")
        XCTAssertEqual(copy.tds, 1.36)
        XCTAssertNil(copy.beverageWeight)
        let gear = try other.mainContext.fetch(FetchDescriptor<Equipment>())
        XCTAssertEqual(gear.first { $0.id == water.id }?.waterHardness, 68)
        XCTAssertEqual(gear.first { $0.id == water.id }?.subtitle, "GH 68 · KH 40 ppm")
        XCTAssertEqual(gear.first { $0.id == grinder.id }?.grinderSpec.micronsPerStep, 25)

        // Importing again adds nothing, but fills in a photo the bean no longer has.
        let otherBean = try XCTUnwrap(other.mainContext.fetch(FetchDescriptor<Bean>()).first)
        otherBean.photo = nil
        _ = try DataImporter.importData(data, into: other.mainContext)
        XCTAssertEqual(otherBean.photo, jpeg)
    }

    func testUnknownFileFails() {
        XCTAssertThrowsError(try DataImporter.importData(Data("hello".utf8), into: context))
    }
}
