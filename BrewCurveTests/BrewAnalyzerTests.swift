import XCTest
@testable import BrewLog

final class BrewAnalyzerTests: XCTestCase {
    override func setUp() { Lang.current = "en" }

    private let comandante = GrinderSpec(unit: .clicks, step: 1, adjustStep: 2, finerIsLower: true)

    // MARK: Helpers

    /// Simulates a scale trace: each pour starts at its scheduled time (+ delay) and rises at `rate` g/s
    /// up to its target (+ overshoot). Sampled at 10 Hz like the live recorder.
    private func simulate(_ recipe: Recipe, rate: Double = 6, delays: [Double] = [], overshoot: [Double] = [],
                          until end: Double) -> [WeightSample] {
        let pours = recipe.pourSteps
        var samples: [WeightSample] = []
        var weight = 0.0
        var t = 0.0
        while t <= end + 0.0001 {
            if let index = pours.indices.last(where: { pours[$0].time + (delays[safe: $0] ?? 0) <= t }) {
                let goal = (pours[index].target ?? 0) + (overshoot[safe: index] ?? 0)
                if weight < goal { weight = min(goal, weight + rate * 0.1) }
            }
            samples.append(WeightSample(t: (t * 10).rounded() / 10, w: weight))
            t += 0.1
        }
        return samples
    }

    private func input(_ recipe: Recipe, samples: [WeightSample], totalTime: Double, finalWeight: Double? = nil,
                       temp: Double? = nil, roast: RoastLevel? = .light, days: Int? = 14,
                       grinder: GrinderContext? = nil, feedback: Set<TasteFeedback> = [],
                       history: [PastBrew] = [], filterIdealRoast: RoastLevel? = nil) -> AnalysisInput {
        AnalysisInput(recipe: recipe, samples: samples, usedScale: true, totalTime: totalTime,
                      finalWeight: finalWeight ?? samples.map(\.w).max() ?? 0, dose: recipe.dose,
                      waterTemp: temp ?? recipe.temperature, roastLevel: roast, daysOffRoast: days,
                      filterName: "Test paper", filterFlow: .medium, filterIdealRoast: filterIdealRoast,
                      grinder: grinder, feedback: feedback, history: history)
    }

    private func kasuya() throws -> Recipe { try XCTUnwrap(RecipeLibrary.preset(id: "kasuya-46")) }

    // MARK: Pour detection

    func testDetectsEveryPourOfFourSix() throws {
        let recipe = try kasuya()
        let samples = simulate(recipe, until: 210)
        let segments = BrewAnalyzer.detectSegments(samples)
        XCTAssertEqual(segments.count, 5)
        for (segment, step) in zip(segments, recipe.pourSteps) {
            XCTAssertEqual(segment.start, step.time, accuracy: 0.3)
            XCTAssertEqual(segment.endWeight, step.target ?? 0, accuracy: 0.5)
        }

        let pours = BrewAnalyzer.matchPours(recipe: recipe, segments: segments)
        XCTAssertEqual(pours.count, 5)
        XCTAssertTrue(pours.allSatisfy(\.detected))
        XCTAssertEqual(pours.map(\.number), [0, 1, 2, 3, 4], "numbered after the bloom")
        XCTAssertEqual(pours[2].averageFlow ?? 0, 6, accuracy: 0.5)
    }

    func testFlagsLateStartAndOverpour() throws {
        let recipe = try kasuya()
        let samples = simulate(recipe, delays: [0, 9, 0, 0, 0], overshoot: [0, 12, 12, 12, 12], until: 215)
        let analysis = BrewAnalyzer.analyze(input(recipe, samples: samples, totalTime: 215, finalWeight: 312))

        let second = try XCTUnwrap(analysis.pours[safe: 1])
        XCTAssertEqual(second.startDelta ?? 0, 9, accuracy: 0.5)
        XCTAssertEqual(second.weightDelta ?? 0, 12, accuracy: 0.6)
        XCTAssertTrue(analysis.findings.contains { $0.title.contains("Pour 1 started 9 s late") },
                      "\(analysis.findings.map(\.title))")
        XCTAssertTrue(analysis.findings.contains { $0.title.contains("overpoured by 12 g") })
    }

    func testSplitsContinuousPourAtIntermediateTarget() throws {
        let recipe = try XCTUnwrap(RecipeLibrary.preset(id: "hoffmann-ultimate-v60"))
        // Bloom 0→60 g in 10 s, then one continuous pour from 0:45 to 500 g at 8 g/s (ends at 1:40).
        var samples: [WeightSample] = []
        var t = 0.0
        while t <= 210 {
            let w: Double
            if t < 10 { w = t * 6 }
            else if t < 45 { w = 60 }
            else { w = min(60 + (t - 45) * 8, 500) }
            samples.append(WeightSample(t: (t * 10).rounded() / 10, w: w))
            t += 0.1
        }
        let analysis = BrewAnalyzer.analyze(input(recipe, samples: samples, totalTime: 210))
        XCTAssertEqual(analysis.pours.count, 3)
        XCTAssertTrue(analysis.pours.allSatisfy(\.detected), "all pours detected: \(analysis.pours.map(\.detected))")
        XCTAssertEqual(analysis.pours[1].reached ?? 0, 300, accuracy: 9)
        XCTAssertEqual(analysis.pours[2].actualStart ?? 0, 75, accuracy: 1.5)
    }

    // MARK: Findings (the tips are checked by AdviceTests)

    func testOnPlanBrewIsBalanced() throws {
        let recipe = try kasuya()
        let analysis = BrewAnalyzer.analyze(input(recipe, samples: simulate(recipe, until: 210), totalTime: 210))
        XCTAssertEqual(analysis.lean, .balanced)
        XCTAssertFalse(analysis.findings.contains { $0.level == .warning }, "\(analysis.findings.map(\.title))")
    }

    func testFindsWhatDoesNotFitTheRecipeAndTheBeans() throws {
        let recipe = try kasuya()
        let analysis = BrewAnalyzer.analyze(input(recipe, samples: simulate(recipe, until: 210), totalTime: 210,
                                                  temp: 86, roast: .light, filterIdealRoast: .dark))
        for title in ["Cool water", "Dark-roast paper", "No grinder selected"] {
            XCTAssertTrue(analysis.findings.contains { $0.title.contains(title) }, "\(title): \(analysis.findings.map(\.title))")
        }
    }

    func testFinishingRightAfterLastPourDoesNotCountAsFast() throws {
        let recipe = try kasuya()
        let grinder = GrinderContext(name: "Comandante C40", spec: comandante, currentValue: 24)
        // Last pour ends at ~3:10 and Finish is tapped 2 s later: the drawdown was never recorded.
        let analysis = BrewAnalyzer.analyze(input(recipe, samples: simulate(recipe, until: 192), totalTime: 192,
                                                  grinder: grinder, feedback: [.sour]))
        XCTAssertTrue(analysis.findings.contains { $0.title == "Drawdown not recorded" })
        XCTAssertFalse(analysis.findings.contains { $0.title.contains("finished fast") })
        XCTAssertTrue(analysis.suggestions.first { $0.key == "grind" }?.evidence.isEmpty ?? true,
                      "no time-based evidence when the time is unreliable")
    }

    func testSlopeEstimatesFlowRate() {
        let now = Date()
        let readings = (0..<12).map { i in (date: now.addingTimeInterval(Double(i) * 0.1 - 1.1), grams: Double(i) * 0.5) }
        XCTAssertEqual(BrewSession.slope(of: readings, window: 1.2, now: now), 5, accuracy: 0.01)
        XCTAssertEqual(BrewSession.slope(of: [], window: 1.2, now: now), 0)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
