import XCTest
@testable import BrewLog

/// Same scenarios as BestGrindTest.kt.
final class BestGrindTests: XCTestCase {
    private func cup(_ grind: Double, _ stars: Double, _ date: Double = 0, grinder: String = "C40",
                     spec: GrinderSpec = GrinderSpec()) -> BestGrind.Cup {
        BestGrind.Cup(date: Date(timeIntervalSince1970: date), grinder: grinder, grinderName: grinder, spec: spec,
                      espresso: false, grind: grind, score: stars)
    }

    func testTheBestAverageWins() throws {
        let result = try XCTUnwrap(BestGrind.results([cup(24, 3), cup(22, 5), cup(22, 4), cup(20, 4)]).first)
        XCTAssertEqual(result.settings.map(\.grind), [20, 22, 24])
        XCTAssertEqual(result.best, BestGrind.Setting(grind: 22, score: 4.5, cups: 2))
        XCTAssertEqual(result.cups, 4)
    }

    func testATieGoesToMoreCupsThenToTheLastOne() {
        XCTAssertEqual(BestGrind.results([cup(22, 4, 9), cup(24, 4, 1), cup(24, 4, 2)]).first?.best.grind, 24)
        XCTAssertEqual(BestGrind.results([cup(24, 4, 1), cup(22, 4, 9), cup(20, 2, 5)]).first?.best.grind, 22)
    }

    func testTooLittleSaysNothing() {
        XCTAssertTrue(BestGrind.results([cup(22, 4), cup(24, 3)]).isEmpty)
        XCTAssertTrue(BestGrind.results([cup(22, 4), cup(22, 3), cup(22, 5)]).isEmpty)
        // Not rated.
        XCTAssertTrue(BestGrind.results([cup(22, 4), cup(24, 3), cup(26, 0)]).isEmpty)
    }

    func testEveryGrinderAndUnitCountsForItself() {
        let c40 = [cup(20, 3), cup(22, 4), cup(24, 3)]
        let ode = [cup(4, 3, grinder: "Ode"), cup(5, 5, grinder: "Ode"), cup(6, 3, grinder: "Ode"), cup(6, 3, grinder: "Ode")]
        let other = [cup(600, 5, spec: GrinderSpec(unit: .microns))]
        let results = BestGrind.results(c40 + ode + other)
        XCTAssertEqual(results.map(\.grinderName), ["Ode", "C40"])
        XCTAssertEqual(results.map(\.best.grind), [5, 22])
    }
}
