import XCTest
@testable import BrewLog

final class BestCupTests: XCTestCase {
    private let bean = UUID()

    private func cup(_ rating: Double, daysAgo: Double, recipe: String = "v60", bean: UUID?? = .none, water: Double = 250,
                     scale: Bool = true) -> BestCup.Candidate {
        BestCup.Candidate(id: UUID(), recipeID: recipe, beanID: bean ?? self.bean, rating: rating,
                          date: Date(timeIntervalSinceNow: -daysAgo * 86_400), water: water, usedScale: scale)
    }

    private func pick(_ cups: [BestCup.Candidate], excluding: UUID? = nil) -> UUID? {
        BestCup.pick(cups, recipeID: "v60", beanID: bean, water: 250, excluding: excluding)
    }

    func testTheHighestRatingWinsThenTheMostRecent() {
        let old = cup(5, daysAgo: 9), recent = cup(5, daysAgo: 2), good = cup(4, daysAgo: 1)
        XCTAssertEqual(pick([old, good, recent]), recent.id)
        XCTAssertEqual(pick([old, good, recent], excluding: recent.id), old.id)
    }

    func testOnlyComparableGoodCupsCount() {
        XCTAssertNil(pick([cup(3, daysAgo: 1), cup(5, daysAgo: 1, recipe: "switch"), cup(5, daysAgo: 1, bean: UUID()),
                           cup(5, daysAgo: 1, water: 500), cup(5, daysAgo: 1, scale: false)]))
    }

    func testTheCurveIsThinnedAndScaledToTodaysWater() {
        let samples = (0...1000).map { WeightSample(t: Double($0) / 5, w: Double($0) / 4) }
        let curve = BestCup.curve(samples, from: 250, to: 300)
        XCTAssertLessThanOrEqual(curve.count, BestCup.maxPoints + 1)
        XCTAssertEqual(curve.last?.t ?? 0, 200, accuracy: 0.001)
        XCTAssertEqual(curve.last?.w ?? 0, 300, accuracy: 0.001)
        XCTAssertTrue(BestCup.curve(Array(samples.prefix(5)), from: 250, to: 250).isEmpty)
    }

    func testQuickRatio() {
        XCTAssertEqual(QuickRatio.text(weight: 288, coffee: 18), "1:16.0")
        XCTAssertNil(QuickRatio.text(weight: 0.4, coffee: 18))
        XCTAssertNil(QuickRatio.text(weight: 200, coffee: 0))
        XCTAssertEqual(QuickRatio.dose(from: 18.04), 18.0)
        XCTAssertNil(QuickRatio.dose(from: 1))
        XCTAssertNil(QuickRatio.dose(from: 400))
    }
}
