import XCTest
@testable import BrewLog

/// Same scenarios as BrewComparisonTest.kt.
final class BrewComparisonTests: XCTestCase {
    private let guji = UUID()

    private func cup(_ date: Double, bean: UUID? = nil, recipe: String = "v60", stars: Double = 0) -> BrewComparison.Cup {
        BrewComparison.Cup(date: Date(timeIntervalSince1970: date), beanID: bean, recipeID: recipe, score: stars)
    }

    private func partner(_ others: [BrewComparison.Cup]) -> UUID? {
        let now = cup(9, bean: guji)
        return BrewComparison.partner(now, in: others + [now])?.id
    }

    func testTheBestCupOfTheSameBeansAndRecipeComesFirst() {
        let best = cup(1, bean: guji, stars: 4.5)
        XCTAssertEqual(partner([cup(8, bean: guji), best, cup(7, bean: guji, recipe: "switch", stars: 5)]), best.id)
    }

    func testElseTheLastOfTheSameBeansThenOfTheSameRecipe() {
        let beans = cup(2, bean: guji, recipe: "switch"), recipe = cup(8), any = cup(9, recipe: "switch")
        XCTAssertEqual(partner([recipe, beans]), beans.id)
        XCTAssertEqual(partner([any, recipe]), recipe.id)
        XCTAssertEqual(partner([any]), any.id)
        XCTAssertNil(partner([]))
    }

    func testBrewsWithoutBeansAreNotOfTheSameBeans() {
        let a = cup(1), b = cup(2, bean: guji)
        XCTAssertEqual(BrewComparison.candidates(cup(5), in: [a, b]).map(\.id), [b.id, a.id])
    }

    func testRowsShowWhatDiffers() {
        var left = cup(1, stars: 4.5), right = cup(2)
        (left.beanName, right.beanName) = ("Guji", "Guji")
        (left.grind, right.grind) = ("fine", "coarse")
        (left.water, right.water) = (250, 260)
        (left.time, right.time) = (180, 182)
        let rows = Dictionary(uniqueKeysWithValues: BrewComparison.rows(left, right).map { ($0.title, $0) })
        XCTAssertEqual(rows["Rating"], .init(title: "Rating", left: "4.5 ★", right: "", differs: true))
        XCTAssertEqual(rows["Grind"], .init(title: "Grind", left: "fine", right: "coarse", differs: true))
        XCTAssertEqual(rows["Beans"], .init(title: "Beans", left: "Guji", right: "Guji", differs: false))
        XCTAssertEqual(rows["Water"], .init(title: "Water", left: "250 g", right: "260 g", differs: true))
        // Two seconds are nothing, and what neither brew has is left out.
        XCTAssertEqual(rows["Time"], .init(title: "Time", left: "3:00", right: "3:02", differs: false))
        XCTAssertNil(rows["Taste"])
        XCTAssertNil(rows["Extraction"])
    }
}
