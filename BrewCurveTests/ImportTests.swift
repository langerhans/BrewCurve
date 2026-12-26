import XCTest
@testable import BrewLog

/// Recipe files, Beanconqueror backups and the ZIP reader. No SwiftData, so these also run on Linux.
final class ImportTests: XCTestCase {

    // MARK: GaggiMate profiles

    private let gaggiMateProfile = """
    { "id": "abc123", "label": "Blooming Shot", "type": "pro", "description": "Slow bloom, then 9 bar.",
      "temperature": 94, "dose": 18.5,
      "phases": [
        { "name": "Fill", "phase": "preinfusion", "valve": 1, "duration": 4,
          "pump": { "target": "flow", "pressure": 3, "flow": 4 } },
        { "name": "Bloom", "phase": "preinfusion", "valve": 0, "duration": 6, "pump": 0 },
        { "name": "Extraction", "phase": "brew", "valve": 1, "duration": 40,
          "pump": { "target": "pressure", "pressure": 9, "flow": 0 },
          "targets": [ { "type": "volumetric", "operator": "gte", "value": 40 } ] }
      ] }
    """

    func testGaggiMateProfileBecomesEspressoRecipe() throws {
        let object = try JSONSerialization.jsonObject(with: Data(gaggiMateProfile.utf8))
        XCTAssertTrue(GaggiMateProfile.looksLikeProfiles(object))
        let recipes = GaggiMateProfile.recipes(from: object)
        XCTAssertEqual(recipes.count, 1)
        let recipe = try XCTUnwrap(recipes.first)
        XCTAssertEqual(recipe.id, "gaggimate-abc123")
        XCTAssertEqual(recipe.name, "Blooming Shot")
        XCTAssertEqual(recipe.method, .espresso)
        XCTAssertEqual(recipe.dose, 18.5)
        XCTAssertEqual(recipe.water, 40)
        XCTAssertEqual(recipe.temperature, 94)
        XCTAssertEqual(recipe.pressure, 9)
        XCTAssertEqual(recipe.isCustom, true)
        XCTAssertEqual(recipe.steps.map(\.kind), [.preinfuse, .extract])
        XCTAssertEqual(recipe.steps.last?.time, 10, "extraction starts after both pre-infusion phases")
        XCTAssertEqual(recipe.steps.last?.target, 40)
        XCTAssertEqual(recipe.targetTime, 35, "with a target weight the duration is only a cap")
        XCTAssertEqual(recipe.tips.count, 3)
        XCTAssertEqual(recipe.tips.first, "Phase 1: Fill · 4 s · 4 ml/s, max 3 bar")
        XCTAssertEqual(recipe.tips.last, "Phase 3: Extraction · 40 s · 9 bar · to 40 g")
    }

    func testGaggiMateProfileListSkipsUtilityAndDefaults() throws {
        let json = """
        { "profiles": [
          { "id": "f1", "label": "Flush", "utility": true, "phases": [ { "phase": "brew", "duration": 5, "pump": 100 } ] },
          { "label": "BrewCurve · Classic", "type": "standard",
            "phases": [ { "name": "Brew", "phase": "brew", "duration": 28, "pump": 100 } ] }
        ] }
        """
        let object = try JSONSerialization.jsonObject(with: Data(json.utf8))
        XCTAssertTrue(GaggiMateProfile.looksLikeProfiles(object))
        let recipes = GaggiMateProfile.recipes(from: object)
        XCTAssertEqual(recipes.map(\.name), ["Classic"], "utility profile skipped, BrewCurve prefix removed")
        let recipe = try XCTUnwrap(recipes.first)
        XCTAssertEqual(recipe.id, "gaggimate-classic", "stable id from the name")
        XCTAssertEqual(recipe.dose, 18)
        XCTAssertEqual(recipe.water, 36)
        XCTAssertEqual(recipe.targetTime, 28)
        XCTAssertEqual(recipe.pressure, 9)
        XCTAssertEqual(recipe.steps.map(\.kind), [.extract])
        XCTAssertEqual(recipe.tips, ["Phase 1: Brew · 28 s · pump 100 %"])
    }

    func testGaggiMateDetectionLeavesRecipeFilesAlone() throws {
        let recipe = try JSONSerialization.jsonObject(with: RecipeFile.encode([RecipeLibrary.blankRecipe()]))
        XCTAssertFalse(GaggiMateProfile.looksLikeProfiles(recipe))
        XCTAssertFalse(GaggiMateProfile.looksLikeProfiles(["BREWS": [Any]()]))
        XCTAssertFalse(GaggiMateProfile.looksLikeProfiles([Any]()))
    }

    private func listResponse(_ json: String) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    }

    private let brewPhase = #"{ "name": "Brew", "phase": "brew", "valve": 1, "duration": 28, "pump": 100 }"#

    func testSummariesUseSelectedFlag() throws {
        let response = try listResponse("""
        { "tp": "res:profiles:list", "profiles": [
          { "id": "a", "label": "Turbo", "phases": [\(brewPhase)] },
          { "id": "b", "label": "Turbo", "selected": true, "phases": [\(brewPhase)] } ] }
        """)
        let summaries = GaggiMateProfile.summaries(fromListResponse: response)
        XCTAssertEqual(summaries.first?.id, "b")
        XCTAssertEqual(summaries.filter(\.isSelected).map(\.id), ["b"])
    }

    func testSummariesOrderAndSkip() throws {
        let response = try listResponse("""
        { "profiles": [
          { "id": "x", "label": "Plain", "phases": [\(brewPhase)] },
          { "id": "y", "label": "Fav", "favorite": true, "phases": [\(brewPhase)] },
          { "id": "z", "label": "Flush", "utility": true, "phases": [\(brewPhase)] },
          { "label": "No id", "phases": [\(brewPhase)] },
          { "id": "c", "label": "BrewLog · Classic", "phases": [\(brewPhase)] } ] }
        """)
        let summaries = GaggiMateProfile.summaries(fromListResponse: response)
        XCTAssertEqual(summaries.map(\.id), ["y", "x", "c"])
        let own = try XCTUnwrap(summaries.last)
        XCTAssertTrue(own.isBrewCurves)
        XCTAssertEqual(own.label, "Classic")
        XCTAssertTrue(summaries[0].isFavorite)
        XCTAssertNotNil(summaries[0].recipe)
    }

    func testRatioTargetSetsYield() throws {
        let profile = try listResponse("""
        { "label": "Long", "dose": 18, "phases": [
          { "name": "Brew", "phase": "brew", "valve": 1, "duration": 40,
            "pump": { "target": "pressure", "pressure": 9, "flow": 0 },
            "targets": [ { "type": "ratio", "value": 2.5 } ] } ] }
        """)
        let recipe = try XCTUnwrap(GaggiMateProfile.recipe(from: profile))
        XCTAssertEqual(recipe.water, 45)
        XCTAssertEqual(recipe.targetTime, 25, "a ratio target ends the shot, so the 40 s duration is only a cap")
    }

    func testYieldIsNotRounded() throws {
        let profile = try listResponse("""
        { "label": "Exact", "dose": 18.3, "phases": [
          { "name": "Brew", "phase": "brew", "valve": 1, "duration": 30, "pump": 100,
            "targets": [ { "type": "volumetric", "value": 36.5 } ] } ] }
        """)
        XCTAssertEqual(try XCTUnwrap(GaggiMateProfile.recipe(from: profile)).water, 36.5)
        let ratio = try listResponse("""
        { "label": "Ratio", "dose": 18.3, "phases": [
          { "name": "Brew", "phase": "brew", "valve": 1, "duration": 30, "pump": 100,
            "targets": [ { "type": "ratio", "value": 2 } ] } ] }
        """)
        XCTAssertEqual(try XCTUnwrap(GaggiMateProfile.recipe(from: ratio)).water, 36.6, accuracy: 0.001)
    }

    func testFlowHoldIsLabelledFlow() throws {
        let profile = try listResponse("""
        { "label": "Flow", "phases": [
          { "name": "Steady", "phase": "brew", "valve": 1, "duration": 20,
            "pump": { "target": "flow", "pressure": 9, "flow": -1 } } ] }
        """)
        let tip = try XCTUnwrap(GaggiMateProfile.recipe(from: profile)?.tips.first)
        XCTAssertTrue(tip.contains("hold flow"), tip)
        XCTAssertFalse(tip.contains("hold pressure"), tip)
    }

    func testHoldPressureIsIgnored() throws {
        let profile = try listResponse("""
        { "label": "Hold", "phases": [
          { "name": "Pre", "phase": "preinfusion", "valve": 1, "duration": 5,
            "pump": { "target": "pressure", "pressure": 3, "flow": 0 } },
          { "name": "Hold", "phase": "brew", "valve": 1, "duration": 10,
            "pump": { "target": "pressure", "pressure": -1, "flow": -1 } },
          { "name": "Ramp", "phase": "brew", "valve": 1, "duration": 20,
            "pump": { "target": "pressure", "pressure": 6, "flow": 0 } } ] }
        """)
        let recipe = try XCTUnwrap(GaggiMateProfile.recipe(from: profile))
        XCTAssertEqual(recipe.pressure, 6)
        let tip = try XCTUnwrap(recipe.tips.first { $0.contains("Hold ·") })
        XCTAssertTrue(tip.contains("hold"), tip)
        XCTAssertFalse(tip.contains("-1"), tip)
    }

    // MARK: Recipe files

    func testMinimalRecipeFileGetsDefaults() throws {
        let json = """
        { "name": "Morning V60", "method": "v60",
          "steps": [ { "kind": "bloom", "time": 0, "target": 40 }, { "kind": "pour", "time": 40, "target": 240 } ] }
        """
        let recipes = try RecipeFile.decode(Data(json.utf8))
        XCTAssertEqual(recipes.count, 1)
        let recipe = recipes[0]
        XCTAssertEqual(recipe.name, "Morning V60")
        XCTAssertEqual(recipe.method, .v60)
        XCTAssertEqual(recipe.water, 240, "water defaults to the last pour target")
        XCTAssertEqual(recipe.dose, 15)
        XCTAssertGreaterThanOrEqual(recipe.targetTime, 40)
        XCTAssertTrue(recipe.id.hasPrefix("custom-"))
    }

    func testRecipeFileFormats() throws {
        let recipe = RecipeLibrary.blankRecipe()
        let single = try RecipeFile.encode([recipe])
        let list = try JSONEncoder().encode([recipe, recipe])
        let wrapped = Data("{\"recipes\": \(String(decoding: list, as: UTF8.self))}".utf8)

        XCTAssertEqual(try RecipeFile.decode(single).map(\.id), [recipe.id])
        XCTAssertEqual(try RecipeFile.decode(list).count, 2)
        XCTAssertEqual(try RecipeFile.decode(wrapped).count, 2)
        XCTAssertEqual(try RecipeFile.decode(single).first, recipe.validated(), "round trip keeps everything")
    }

    func testRecipeFileRejectsOtherJSON() {
        XCTAssertThrowsError(try RecipeFile.decode(Data("{\"BREWS\": []}".utf8)))
        XCTAssertThrowsError(try RecipeFile.decode(Data("[]".utf8)))
        XCTAssertThrowsError(try RecipeFile.decode(Data("not json".utf8)))
    }

    func testUnknownStepKindOnlySkipsThatRecipe() throws {
        let json = """
        [ { "name": "Known", "steps": [ { "kind": "pour", "time": 0, "target": 200 } ] },
          { "name": "From the future", "steps": [ { "kind": "teleport", "time": 0 } ] } ]
        """
        XCTAssertEqual(try RecipeFile.decode(Data(json.utf8)).map(\.name), ["Known"])
    }

    func testRecipeFileValidatesValues() throws {
        let json = """
        { "name": "Broken", "dose": -5, "water": 99999, "temperature": 300,
          "steps": [ { "kind": "pour", "time": 99999, "target": -10 } ] }
        """
        let recipe = try XCTUnwrap(RecipeFile.decode(Data(json.utf8)).first)
        XCTAssertGreaterThanOrEqual(recipe.dose, 1)
        XCTAssertLessThanOrEqual(recipe.water, InputLimits.maxWater)
        XCTAssertLessThanOrEqual(recipe.temperature, 100)
        XCTAssertLessThanOrEqual(recipe.steps[0].time, InputLimits.maxBrewSeconds)
        XCTAssertGreaterThanOrEqual(recipe.steps[0].target ?? -1, 0)
    }

    func testFileNameIsSafe() {
        var recipe = RecipeLibrary.blankRecipe()
        recipe.name = "4:6 / Kasuya?"
        XCTAssertEqual(RecipeFile.fileName(for: [recipe]), "46  Kasuya.json")
        XCTAssertEqual(RecipeFile.fileName(for: [recipe, recipe]), "BrewCurve recipes.json")
    }

    // MARK: Online recipe list

    func testFeedReplacesAndAddsPresets() {
        var a = RecipeLibrary.blankRecipe(); a.id = "a"; a.name = "A"
        var b = RecipeLibrary.blankRecipe(); b.id = "b"; b.name = "B"
        var newA = a; newA.name = "A v2"
        var c = RecipeLibrary.blankRecipe(); c.id = "c"; c.name = "C"

        let merged = RecipeFeed.merge(bundled: [a, b], remote: [c, newA, c])
        XCTAssertEqual(merged.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(merged[0].name, "A v2")
        XCTAssertNil(merged[2].isCustom, "online recipes are presets")
        XCTAssertEqual(RecipeFeed.merge(bundled: [a, b], remote: []).map(\.name), ["A", "B"])
    }

    func testCheckNowSaysWhatItFound() {
        var a = RecipeLibrary.blankRecipe(); a.id = "a"; a.name = "A"
        var dak = RecipeLibrary.blankRecipe(); dak.id = "dak"; dak.name = "DAK Coffee"
        var other = RecipeLibrary.blankRecipe(); other.id = "x"; other.name = "X"
        var newA = a; newA.name = "A v2"
        XCTAssertEqual(RecipeFeed.checkSummary(before: [a], after: [a]), "No new recipes")
        XCTAssertEqual(RecipeFeed.checkSummary(before: [a], after: [a, dak]), "1 new recipe found: DAK Coffee")
        XCTAssertEqual(RecipeFeed.checkSummary(before: [a], after: [newA, dak, other]),
                       "2 new recipes found: DAK Coffee, X · 1 recipe updated")
    }

    // MARK: Beanconqueror

    static let backupJSON = """
    {
      "SETTINGS": [ { "brew_rating": 10 } ],
      "BEANS": [
        { "name": "Gesha Village", "roaster": "Kawa", "roastingDate": "2026-09-01T00:00:00.000Z", "weight": 250,
          "roast": "Moderate-Light Roast", "aromatics": "jasmine", "note": "", "finished": false,
          "bean_information": [ { "country": "Ethiopia", "region": "Bench Maji", "variety": "Gesha", "processing": "Natural" } ],
          "config": { "uuid": "bean-1", "unix_timestamp": 1788220800 } },
        { "name": "No id" }
      ],
      "MILL": [ { "name": "Comandante C40 MK4", "note": "", "config": { "uuid": "mill-1", "unix_timestamp": 1 } } ],
      "PREPARATION": [
        { "name": "My V60", "type": "V60", "finished": false, "config": { "uuid": "prep-1", "unix_timestamp": 1 } },
        { "name": "Old press", "type": "FRENCH_PRESS", "finished": true, "config": { "uuid": "prep-2", "unix_timestamp": 1 } }
      ],
      "BREWS": [
        { "grind_size": "24", "grind_weight": 15, "method_of_preparation": "prep-1", "mill": "mill-1", "bean": "bean-1",
          "brew_temperature": 94, "brew_time": 165, "brew_time_milliseconds": 500, "brew_quantity": 250,
          "brew_beverage_quantity": 215, "rating": 8, "note": "juicy", "tds": 1.38,
          "config": { "uuid": "brew-1", "unix_timestamp": 1760000000 } },
        { "grind_size": "medium", "grind_weight": "16,5", "method_of_preparation": "", "mill": "", "bean": "",
          "brew_temperature": null, "brew_time": 0, "brew_quantity": 0, "brew_beverage_quantity": 230, "rating": 0,
          "config": { "uuid": "brew-2", "unix_timestamp": 1760100000 } }
      ]
    }
    """

    func testParsesBeanconquerorJSON() throws {
        let backup = try BeanconquerorBackup.parse(Data(Self.backupJSON.utf8))
        XCTAssertEqual(backup.ratingScale, 10)
        XCTAssertEqual(backup.beans.count, 1, "entries without a uuid are skipped")
        XCTAssertEqual(backup.mills.map(\.name), ["Comandante C40 MK4"])
        XCTAssertEqual(backup.preparations.count, 2)
        XCTAssertEqual(backup.brews.count, 2)

        let bean = backup.beans[0]
        XCTAssertEqual(bean.country, "Ethiopia")
        XCTAssertEqual(bean.processing, "Natural")
        XCTAssertEqual(bean.roastingDate, Date(timeIntervalSince1970: 1_788_220_800))

        let brew = backup.brews[0]
        XCTAssertEqual(brew.date, Date(timeIntervalSince1970: 1_760_000_000))
        XCTAssertEqual(brew.time, 165.5, accuracy: 0.001)
        XCTAssertEqual(brew.dose, 15)
        XCTAssertEqual(brew.water, 250)
        XCTAssertEqual(brew.beverage, 215)
        XCTAssertEqual(brew.tds, 1.38)
        XCTAssertEqual(backup.brews[1].tds, 0)
        XCTAssertEqual(backup.stars(for: brew.rating), 4, "8 of 10 → 4 stars")

        let second = backup.brews[1]
        XCTAssertEqual(second.dose, 16.5, "numbers stored as text with a decimal comma")
        XCTAssertEqual(second.temperature, 0)
        XCTAssertEqual(backup.stars(for: second.rating), 0, "0 = not rated")
    }

    func testBeanconquerorMappings() {
        XCTAssertEqual(BeanconquerorBackup.grindValue(from: "24"), 24)
        XCTAssertEqual(BeanconquerorBackup.grindValue(from: " 7,5 "), 7.5)
        XCTAssertNil(BeanconquerorBackup.grindValue(from: "medium-fine"))
        XCTAssertNil(BeanconquerorBackup.grindValue(from: ""))

        XCTAssertEqual(BeanconquerorBackup.roastLevel(from: "Cinnamon Roast"), .light)
        XCTAssertEqual(BeanconquerorBackup.roastLevel(from: "Full City + Roast"), .mediumDark)
        XCTAssertEqual(BeanconquerorBackup.roastLevel(from: "French Roast"), .dark)
        XCTAssertNil(BeanconquerorBackup.roastLevel(from: "Unknown"))

        XCTAssertEqual(BeanconquerorBackup.process(from: "Washed"), .washed)
        XCTAssertEqual(BeanconquerorBackup.process(from: "Anaerobic Natural"), .anaerobic)
        XCTAssertEqual(BeanconquerorBackup.process(from: "Wet hulled"), .other)
        XCTAssertNil(BeanconquerorBackup.process(from: ""))

        XCTAssertEqual(BeanconquerorBackup.method(from: "V60"), .v60)
        XCTAssertEqual(BeanconquerorBackup.method(from: "HARIO_SWITCH"), .hybrid)
        XCTAssertEqual(BeanconquerorBackup.method(from: "OREA"), .kalita)
        XCTAssertEqual(BeanconquerorBackup.method(from: "PORTAFILTER"), .espresso)
        XCTAssertEqual(BeanconquerorBackup.method(from: "GAGGIMATE"), .espresso)
        XCTAssertNil(BeanconquerorBackup.method(from: "AEROPRESS"))

        var backup = BeanconquerorBackup()
        backup.ratingScale = 100
        XCTAssertEqual(backup.stars(for: 1), 1, "any rating counts as at least one star")
        XCTAssertEqual(backup.stars(for: 1e300), 5)
    }

    func testRejectsOtherFiles() {
        XCTAssertThrowsError(try BeanconquerorBackup.parse(Data("[1, 2]".utf8)))
        XCTAssertThrowsError(try BeanconquerorBackup.parse(Data("{\"name\": \"x\"}".utf8)))
    }

    // MARK: ZIP

    func testReadsChunkedStoredZip() throws {
        let main = """
        { "BREWS": [ { "config": { "uuid": "b1", "unix_timestamp": 1 } } ],
          "BEANS": [ { "name": "One", "config": { "uuid": "bean-1", "unix_timestamp": 1 } } ] }
        """
        let chunk1 = "[ { \"config\": { \"uuid\": \"b2\", \"unix_timestamp\": 2 } } ]"
        let chunk2 = "[ { \"config\": { \"uuid\": \"b3\", \"unix_timestamp\": 3 } } ]"
        let zip = Self.storedZip([
            ("Beanconqueror.json", Data(main.utf8)),
            ("Beanconqueror_Brews_1.json", Data(chunk1.utf8)),
            ("Beanconqueror_Brews_2.json", Data(chunk2.utf8)),
        ])
        XCTAssertTrue(ZipArchive.isZip(zip))
        let backup = try BeanconquerorBackup.parse(zip)
        XCTAssertEqual(backup.brews.map(\.uuid), ["b1", "b2", "b3"])
        XCTAssertEqual(backup.beans.map(\.name), ["One"])
    }

    func testZipWithoutMainFileFails() {
        let zip = Self.storedZip([("other.json", Data("{}".utf8))])
        XCTAssertThrowsError(try BeanconquerorBackup.parse(zip)) { error in
            XCTAssertEqual(error as? BeanconquerorBackup.ImportError, .missingMainFile)
        }
    }

    func testDamagedZipFails() {
        var zip = Self.storedZip([("Beanconqueror.json", Data("{\"BREWS\": []}".utf8))])
        zip.removeLast(10)
        XCTAssertThrowsError(try ZipArchive(data: zip))
        XCTAssertThrowsError(try ZipArchive(data: Data([0x50, 0x4B, 0x03, 0x04])))
    }

    #if canImport(Compression)
    /// Created with Python's zipfile (ZIP_DEFLATED), like zip.js in Beanconqueror.
    func testReadsDeflatedZip() throws {
        let base64 = "UEsDBBQAAAAIAFJrTl3q55lxKAEAABUCAAASAAAAQmVhbmNvbnF1ZXJvci5qc29udZBfa8IwFMW/SslzHamoY77pVqTMOakFwSHlTmN7H5q4JF3nit99+WPdxljIQzj33nPPLy2ZxpPFioyDl5ZwqJh5kRlTJZAwIFKA0kxa7REaJ+0EP2BhlJbUNe5t6ZUB70W2WHP8yDVWTGmojqYW3dLLOXd2yIsH0G5Pn/ZHPXrXo1FG6djdG9O6sVYNw6LUpqs/pN2onblHbmIKHqROCf36HPlByAo0Cu5ZdqLmWp7syBLMhAt/lGLHlDIRrL4GVbK91d9BItOnb/bz9rw1+jSN16vO7y+3ZM2/3KMf3IVEvs+vRNEw9MP5Ww1co1vsMX2nwk//P4OO7/c3S9AeYdAZ2d3OmbrcT8l8bmPb9zKNl5N0kiXPi05axVmWLGYXMmdwtRwa9C9QSwECFAMUAAAACABSa05d6ueZcSgBAAAVAgAAEgAAAAAAAAAAAAAAgAEAAAAAQmVhbmNvbnF1ZXJvci5qc29uUEsFBgAAAAABAAEAQAAAAFgBAAAAAA=="
        let backup = try BeanconquerorBackup.parse(XCTUnwrap(Data(base64Encoded: base64)))
        XCTAssertEqual(backup.beans.first?.name, "Gesha")
        XCTAssertEqual(backup.brews.first?.grindSize, "24")
    }
    #endif

    /// Builds a ZIP with uncompressed entries (CRC left at 0; the reader doesn't check it).
    static func storedZip(_ files: [(String, Data)]) -> Data {
        var out = [UInt8]()
        var central = [UInt8]()
        func u16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8 & 0xFF)] }
        func u32(_ v: Int) -> [UInt8] { u16(v & 0xFFFF) + u16(v >> 16 & 0xFFFF) }
        for (name, data) in files {
            let nameBytes = Array(name.utf8)
            let offset = out.count
            out += u32(0x0403_4B50) + u16(20) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0)
            out += u32(data.count) + u32(data.count) + u16(nameBytes.count) + u16(0) + nameBytes + Array(data)
            central += u32(0x0201_4B50) + u16(20) + u16(20) + u16(0) + u16(0) + u16(0) + u16(0) + u32(0)
            central += u32(data.count) + u32(data.count) + u16(nameBytes.count) + u16(0) + u16(0)
            central += u16(0) + u16(0) + u32(0) + u32(offset) + nameBytes
        }
        let directoryOffset = out.count
        out += central
        out += u32(0x0605_4B50) + u16(0) + u16(0) + u16(files.count) + u16(files.count)
        out += u32(central.count) + u32(directoryOffset) + u16(0)
        return Data(out)
    }
}
