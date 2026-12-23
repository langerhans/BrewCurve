import XCTest
@testable import BrewLog

/// The same shelves as web/tests/dailyBean.test.ts and DailyBeanTest.kt.
final class DailyBeanTests: XCTestCase {
    private typealias Bag = DailyBean.Bag
    private typealias Cup = DailyBean.Cup

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// A Wednesday morning.
    private lazy var morning = at(23, 8)
    private var ids: [String: UUID] = [:]

    private func at(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private func id(_ name: String) -> UUID {
        if let known = ids[name] { return known }
        let new = UUID()
        ids[name] = new
        return new
    }

    private func bag(_ name: String, _ change: (inout Bag) -> Void = { _ in }) -> Bag {
        var bag = Bag(id: id(name), name: name)
        bag.decaf = DailyBean.isDecaf(name)
        change(&bag)
        return bag
    }

    private func cup(_ name: String, _ daysAgo: Double, score: Double = 0, espresso: Bool = false) -> Cup {
        Cup(bean: id(name), date: morning.addingTimeInterval(-daysAgo * 86_400), dose: 15, score: score, espresso: espresso)
    }

    private func picks(_ bags: [Bag], _ cups: [Cup], now: Date? = nil) -> [(name: String, reasons: [String])] {
        DailyBean.picks(bags: bags, cups: cups, espresso: false, now: now ?? morning, calendar: calendar).map { pick in
            (name: bags.first { $0.id == pick.id }?.name ?? "", reasons: pick.reasons)
        }
    }

    func testNeedsAChoice() {
        XCTAssertTrue(picks([bag("a")], []).isEmpty)
        XCTAssertTrue(picks([bag("a"), bag("b") { $0.remaining = 10 }], []).isEmpty)
        XCTAssertTrue(picks([bag("a"), bag("b") { $0.onShelf = false }], []).isEmpty)
    }

    func testAChangeAfterTheSameProcess() {
        let found = picks([bag("Guji"), bag("Yirga"), bag("Cake") { $0.process = .honey }],
                          [cup("Guji", 1), cup("Yirga", 2), cup("Guji", 3), cup("Cake", 5)])
        XCTAssertEqual(found.first?.name, "Cake")
        XCTAssertEqual(found.first?.reasons, ["A change after 3 washed coffees"])
    }

    func testAChangeAfterTheSameBag() {
        let found = picks([bag("Guji"), bag("Yirga")], [cup("Guji", 1), cup("Guji", 2), cup("Guji", 3), cup("Yirga", 4)])
        XCTAssertEqual(found.first?.reasons, ["A change after 3 cups of Guji"])
    }

    func testEmptiesABag() {
        let bags = [bag("rest") { $0.remaining = 20; $0.daysOffRoast = 25 }, bag("open") { $0.daysOffRoast = 25 }]
        let found = picks(bags, bags.map { cup($0.name, 2) })
        XCTAssertEqual(found.first?.name, "rest")
        XCTAssertEqual(found.first?.reasons, ["Enough for one last cup", "In its prime, 25 days off roast"])
    }

    func testWaitsUntilBeansHaveRestedForTwoWeeks() {
        let found = picks([bag("soon") { $0.remaining = 20; $0.daysOffRoast = 13 }, bag("ready") { $0.daysOffRoast = 14 },
                           bag("prime") { $0.daysOffRoast = 30 }], [])
        XCTAssertEqual(found.map(\.name), ["ready", "prime"])
        XCTAssertEqual(found.first?.reasons, ["Rested 14 days, ready now", "You haven't tried it yet"])
        XCTAssertTrue(picks([bag("a") { $0.daysOffRoast = 2 }, bag("b") { $0.daysOffRoast = 9 }], []).isEmpty)
    }

    func testHurriesWithOldBeans() {
        let found = picks([bag("old") { $0.daysOffRoast = 45 }, bag("now") { $0.daysOffRoast = 25 }], [cup("now", 1), cup("old", 12)])
        XCTAssertEqual(found.first?.reasons, ["Drink it soon, 45 days off roast", "You last had it 12 days ago"])
    }

    func testOpensANewBagOnTheWeekend() {
        let bags = [bag("new"), bag("known")]
        XCTAssertEqual(picks(bags, [cup("known", 1)], now: at(26, 10)).first?.reasons, ["Weekend, time to open a new one"])
        XCTAssertEqual(picks(bags, [cup("known", 1)]).first?.reasons, ["You haven't tried it yet"])
    }

    func testDecafInTheEvening() {
        let bags = [bag("Night Decaf"), bag("Guji") { $0.daysOffRoast = 25 }, bag("Yirga") { $0.daysOffRoast = 25 }]
        let cups = [cup("Guji", 1), cup("Night Decaf", 2), cup("Yirga", 3)]
        XCTAssertEqual(picks(bags, cups, now: at(23, 20)).first?.name, "Night Decaf")
        XCTAssertFalse(picks(bags, cups).contains { $0.name == "Night Decaf" })
    }

    func testFavouritesAndWhatYouDidNotLike() {
        let found = picks([bag("best"), bag("meh"), bag("last")],
                          [cup("last", 1), cup("best", 2, score: 5), cup("best", 3, score: 4.5), cup("meh", 4, score: 2), cup("meh", 5, score: 2)])
        XCTAssertEqual(found.map(\.name), ["best"])
        XCTAssertEqual(found.first?.reasons, ["One of your best, 4.8 stars", "Dialed in, quick for the morning"])
    }

    func testNoEspressoBeansForFilter() {
        let found = picks([bag("blend") { $0.roast = .dark; $0.daysOffRoast = 25 }, bag("filter") { $0.daysOffRoast = 25 }],
                          [cup("blend", 2, espresso: true), cup("blend", 3, espresso: true), cup("filter", 4)])
        XCTAssertEqual(found.first?.name, "filter")
    }

    func testStartsOverAfterTheNextCupAndTheNextDay() {
        let now = DailyBean.moment(cupsToday: 1, now: morning, calendar: calendar)
        XCTAssertEqual(now, "2026-12-23#1")
        XCTAssertNotEqual(now, DailyBean.moment(cupsToday: 2, now: morning, calendar: calendar))
        XCTAssertNotEqual(now, DailyBean.moment(cupsToday: 1, now: at(24, 8), calendar: calendar))
    }
}
