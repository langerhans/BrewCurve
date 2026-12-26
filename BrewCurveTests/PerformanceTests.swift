import XCTest
@testable import BrewLog

/// Work the app must not do more often than needed.
final class PerformanceTests: XCTestCase {
    private var demoWasOn = false

    override func setUp() {
        super.setUp()
        demoWasOn = UserDefaults.standard.bool(forKey: SettingsKey.demoScale)
    }

    override func tearDown() {
        UserDefaults.standard.set(demoWasOn, forKey: SettingsKey.demoScale)
        super.tearDown()
    }

    /// New readings reach the charts with the next frame, not one by one; a finished brew shows all of them.
    func testLiveChartsFollowAtTheirOwnPace() {
        let scale = ScaleManager()
        scale.isDemo = true
        let session = BrewSession(recipe: RecipeLibrary.blankRecipe(), scale: scale, machine: MachineManager(), quiet: true)
        session.activate()
        defer { session.deactivate() }
        session.ready()
        session.startManually()
        XCTAssertEqual(session.chart.samples.count, 1)

        let start = Date()
        for step in 1...20 { scale.onWeight?(Double(step - 1), start.addingTimeInterval(Double(step) * 0.15)) }
        XCTAssertGreaterThan(session.samples.count, 15)
        XCTAssertEqual(session.chart.samples.count, 1, "no timer tick in between")

        session.finish()
        XCTAssertEqual(session.chart.samples, session.samples)
        XCTAssertEqual(session.chart.time, session.elapsed)
    }

    func testChartCurvesMatchTheSingleOnes() {
        let samples = (0..<300).map { WeightSample(t: Double($0) * 0.1, w: $0 == 90 ? 400 : min(Double($0) * 0.8, 180)) }
        let curves = WeightCleanup.chartCurves(samples)
        XCTAssertEqual(curves.weight, WeightCleanup.despiked(samples))
        XCTAssertEqual(curves.flows, WeightCleanup.smoothedFlows(samples))
    }

    func testStoredCurvesAreDecodedAgainWhenTheyChange() {
        let brew = Brew()
        brew.samples = [WeightSample(t: 0, w: 0), WeightSample(t: 1, w: 5)]
        XCTAssertEqual(brew.samples.last?.w, 5)
        XCTAssertEqual(brew.samples.last?.w, 5, "from the cache")
        brew.samples = [WeightSample(t: 0, w: 0), WeightSample(t: 1, w: 7)]
        XCTAssertEqual(brew.samples.last?.w, 7)

        var recipe = RecipeLibrary.blankRecipe()
        brew.recipe = recipe
        XCTAssertEqual(brew.recipe, recipe)
        recipe.name = "Another"
        brew.recipe = recipe
        XCTAssertEqual(brew.recipe?.name, "Another")
        brew.recipe = nil
        XCTAssertNil(brew.recipe)
    }

    func testUnreadableDataGivesNothing() {
        let cache = DecodedCache<Recipe>(megabytes: 1)
        XCTAssertNil(cache.value(for: nil))
        XCTAssertNil(cache.value(for: Data("{".utf8)))
    }
}
