import XCTest
@testable import BrewLog

/// scripts/advice-cases.json: brews with the tips they get, word for word the same as on Android and web
/// (web/tests/advice.test.ts writes them).
final class AdviceTests: XCTestCase {
    override func setUp() { Lang.current = "en" }

    private struct Past: Decodable {
        var recipe: String?
        var grind: Double?
        var stars: Double
        var words: Set<TasteFeedback>?
        var time: Double
        var temp: Double?
        var ratio: Double?
    }

    private struct Case: Decodable {
        var name: String
        var recipe: String
        var time: Double
        var water: Double
        var dose: Double?
        var temp: Double
        var roast: RoastLevel?
        var days: Int?
        var process: ProcessMethod?
        var paper: String?
        var flow: FilterFlow?
        var paperFor: RoastLevel?
        var grind: Double?
        var words: Set<TasteFeedback>?
        var stars: Double?
        var scores: [String: Double]?
        var extraction: Double?
        var tds: Double?
        var waterLogged: Bool?
        var elsewhere: [Set<TasteFeedback>]?
        var history: [Past]?
        var curve: [[Double]]?
        var machine: [[Double]]?
        var tips: [String]
        var headline: String
        var nextGrind: Double?
    }

    /// The curve between its corners.
    private func readings(_ corners: [[Double]], step: Double) -> [[Double]] {
        guard corners.count > 1, let end = corners.last?.first else { return [] }
        var k = 0
        var rows: [[Double]] = []
        for i in 0...Int((end / step).rounded()) {
            let t = Double(i) * step
            while k < corners.count - 2 && t > corners[k + 1][0] { k += 1 }
            let a = corners[k], b = corners[k + 1]
            let part = ramp(t, a[0], b[0])
            var row = [t]
            for column in 1..<a.count { row.append(a[column] + (b[column] - a[column]) * part) }
            rows.append(row)
        }
        return rows
    }

    private func input(_ c: Case) throws -> AnalysisInput {
        let recipe = try XCTUnwrap(RecipeLibrary.preset(id: c.recipe), c.recipe)
        let dose = c.dose ?? recipe.dose
        let history = (c.history ?? []).enumerated().map { i, past in
            PastBrew(date: Date(timeIntervalSince1970: Double(-i) * 86_400), recipeID: past.recipe ?? c.recipe, grindValue: past.grind,
                     rating: past.stars, feedback: past.words ?? [], totalTime: past.time,
                     waterTemp: past.temp ?? c.temp, ratio: past.ratio ?? c.water / dose)
        }
        let spec = GrinderSpec(unit: .clicks, step: 1, adjustStep: 2, finerIsLower: true)
        var input = AnalysisInput(recipe: recipe, samples: [], usedScale: c.curve != nil, totalTime: c.time, finalWeight: c.water, dose: dose,
                                  waterTemp: c.temp, roastLevel: c.roast, daysOffRoast: c.days, filterName: c.paper ?? "Paper",
                                  filterFlow: c.flow, filterIdealRoast: c.paperFor,
                                  grinder: c.grind.map { GrinderContext(name: "C40", spec: spec, currentValue: $0) },
                                  feedback: c.words ?? [], history: history, alternatives: RecipeLibrary.presets)
        input.samples = readings(c.curve ?? [], step: 0.1).map { WeightSample(t: $0[0], w: $0[1]) }
        input.machine = readings(c.machine ?? [], step: 0.5).map { MachineSample(t: $0[0], p: $0[1], c: $0[2]) }
        input.score = c.stars ?? 0
        for (name, score) in c.scores ?? [:] { input.tasteScores[try XCTUnwrap(TasteAspect(rawValue: name))] = score }
        input.process = c.process
        input.extraction = c.extraction
        input.tds = c.tds
        input.waterLogged = c.waterLogged ?? false
        input.elsewhere = c.elsewhere ?? []
        return input
    }

    func testGivesTheSameTipsAsTheOtherApps() throws {
        let cases = try JSONDecoder().decode([Case].self, from: ToolsTests.repositoryFile("scripts/advice-cases.json"))
        XCTAssertGreaterThan(cases.count, 100)
        for c in cases {
            let analysis = BrewAnalyzer.analyze(try input(c))
            let tips = analysis.suggestions.map { tip -> String in
                // The date in the detail of "history" reads differently on every platform.
                let detail = tip.key == "history" ? "" : tip.detail
                let evidence = tip.evidence.joined(separator: "; ")
                return "\(tip.key) \(tip.priority) | \(tip.title) | \(detail) | \(evidence)"
            }
            XCTAssertEqual(tips, c.tips, c.name)
            XCTAssertEqual(analysis.headline, c.headline, c.name)
            XCTAssertEqual(analysis.suggestedGrind, c.nextGrind, c.name)
        }
    }

    /// The tips of the table have their own icons.
    func testEveryTipHasASymbol() {
        for key in ["grind", "temp-up", "puck", "bloom", "ratio", "strength", "paper", "steep", "46-sweet", "clean", "water", "history"] {
            XCTAssertNotEqual(Suggestion(key: key, title: "", detail: "", priority: 0, evidence: []).symbol, "cup.and.saucer.fill", key)
        }
    }
}
