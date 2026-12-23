import XCTest
@testable import BrewLog

/// The files themselves are checked by web/tests/lang.test.ts.
final class LangTests: XCTestCase {
    override func setUp() { Lang.current = "de" }
    override func tearDown() { Lang.current = "en" }

    func testRemembersThePickedLanguage() {
        Lang.pick("en")
        Lang.refresh()
        XCTAssertEqual(Lang.current, "en")
        Lang.pick("fr")
        XCTAssertEqual(Lang.current, "en", "a language it doesn't speak")
        Lang.pick("en")
    }

    func testFillsInValuesAndFallsBackToTheEnglishText() {
        XCTAssertEqual(tr("{n} clicks", ["n": 3]), "3 Klicks")
        XCTAssertEqual(tr("Not translated yet: {n}", ["n": 3]), "Not translated yet: 3")
        XCTAssertEqual(tr("Not translated|yet"), "Not translated")
        XCTAssertEqual(tr("{a} and {b}, {c}", ["a": "{b}", "b": 2]), "{b} and 2, {c}", "values are not filled in again")
        XCTAssertEqual(num("15.7"), "15,7")
        XCTAssertEqual(num1(15.66), "15,7")
    }

    func testGrindSettings() {
        let clicks = GrinderSpec(unit: .clicks, step: 1, adjustStep: 1), dial = GrinderSpec(unit: .dial, step: 0.1, adjustStep: 0.2)
        XCTAssertEqual(clicks.format(24), "24 Klicks")
        XCTAssertEqual(clicks.formatDelta(1), "1 Klick")
        XCTAssertEqual(dial.format(7.5), "7,5")
        XCTAssertEqual(clicks.plain(24), "24 clicks", "English in the question to Claude")
        XCTAssertEqual(dial.plain(7.5), "7.5")
    }

    func testHasWordsForEveryTipOfTheTable() throws {
        struct Tip: Decodable { var tip: String }
        struct Table: Decodable { var filter: [Tip]; var espresso: [Tip] }
        let table = try JSONDecoder().decode(Table.self, from: ToolsTests.repositoryFile("Shared/advice.json"))
        let filter = table.filter.flatMap { ["tips.\($0.tip).title", "tips.\($0.tip).detail"] }
        let espresso = table.espresso.flatMap { row in
            (row.tip.hasPrefix("grind-") ? ["why"] : ["title", "detail"]).map { "espresso-tips.\(row.tip).\($0)" }
        }
        XCTAssertFalse(filter.isEmpty || espresso.isEmpty)
        XCTAssertEqual((filter + espresso).filter { !Lang.has($0) }, [])
    }

    func testAnalysesABrewInGerman() throws {
        let recipe = try XCTUnwrap(RecipeLibrary.preset(id: "everyday-3-pour"))
        let spec = GrinderSpec(unit: .clicks, step: 1, adjustStep: 2, finerIsLower: true)
        let analysis = BrewAnalyzer.analyze(AnalysisInput(
            recipe: recipe, samples: [], usedScale: false, totalTime: 205, finalWeight: 250, dose: recipe.dose, waterTemp: 94,
            roastLevel: .light, daysOffRoast: 14, filterName: "Paper", filterFlow: nil, filterIdealRoast: nil,
            grinder: GrinderContext(name: "C40", spec: spec, currentValue: 24), feedback: [.bitter], history: []))
        let tip = try XCTUnwrap(analysis.suggestions.first)
        XCTAssertEqual(tip.title, "Gröber mahlen: 28 Klicks")
        XCTAssertEqual(tip.detail, "Stell deine C40 von 24 Klicks auf 28 Klicks. Gröberer Kaffee gibt weniger ab und läuft schneller durch: weniger bitter, weniger harsch.")
        XCTAssertEqual(tip.evidence.first, "Die Brühung dauerte 3:25, 40 s länger als geplant")
        XCTAssertEqual(analysis.headline, "Überextrahiert: Die Brühdaten passen zum bitteren Geschmack.")
    }
}
