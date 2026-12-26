import XCTest
@testable import BrewLog

/// Stats, cups left, freshness and texts for the widgets.
final class WidgetStatsTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int = 9) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    func testStatsCountDaysStreakAndRatings() {
        let now = date(10, 18)
        let brews: [(date: Date, rating: Double)] = [
            (date(10, 8), 4), (date(10, 15), 0),   // today: 2, one unrated
            (date(9), 5), (date(8), 3),             // streak continues
            (date(6), 2),                           // gap on the 7th ends the streak
            (date(1), 5),                           // older than 7 days
        ]
        let stats = WidgetSnapshot.Stats.compute(brews, now: now, calendar: calendar)
        XCTAssertEqual(stats.brewsToday, 2)
        XCTAssertEqual(stats.perDay, [0, 0, 1, 0, 1, 1, 2], "Nov 4 … Nov 10, today last")
        XCTAssertEqual(stats.weekTotal, 5)
        XCTAssertEqual(stats.streak, 3)
        XCTAssertEqual(stats.averageRating ?? 0, (4 + 5 + 3 + 2) / 4.0, accuracy: 0.001, "unrated brews don't count")
        XCTAssertEqual(stats.lastRating, 0, "the newest brew wasn't rated")
    }

    func testStreakSurvivesUntilTheEndOfToday() {
        let brews: [(date: Date, rating: Double)] = [(date(9), 4), (date(8), 4)]
        XCTAssertEqual(WidgetSnapshot.Stats.compute(brews, now: date(10, 7), calendar: calendar).streak, 2,
                       "no coffee yet today doesn't break the streak")
        XCTAssertEqual(WidgetSnapshot.Stats.compute(brews, now: date(11, 7), calendar: calendar).streak, 0)
        XCTAssertEqual(WidgetSnapshot.Stats.compute([], now: date(10), calendar: calendar).weekTotal, 0)
    }

    func testCupsLeftAndFreshness() {
        var bean = WidgetSnapshot.BeanInfo(name: "Guji", roaster: "", roastDate: date(1), remaining: 160, bagWeight: 250, lastDose: 15)
        XCTAssertEqual(bean.cupsLeft, 10)
        XCTAssertEqual(bean.freshness(now: date(3), calendar: calendar), .resting)
        XCTAssertEqual(bean.freshness(now: date(15), calendar: calendar), .peak)
        XCTAssertEqual(bean.freshness(now: date(1).addingTimeInterval(43 * 86_400), calendar: calendar), .pastPeak)
        bean.lastDose = nil
        XCTAssertNil(bean.cupsLeft, "no brew yet: show grams instead")
        bean.lastDose = 18
        bean.remaining = -5
        XCTAssertEqual(bean.cupsLeft, 0)
    }

    /// The same days as web/tests/beanAge.test.ts and BeanAgeTest.kt.
    func testBeansRestForTwoWeeks() {
        XCTAssertEqual([0, 13, 14, 42, 43].map(BeanAge.phase), [.resting, .resting, .prime, .prime, .old])
        XCTAssertEqual([0, 5, 13, 14, 50].map(BeanAge.text),
                       ["Ready in 14 days", "Ready in 9 days", "Ready tomorrow", "14 d off roast", "50 d off roast"])
        XCTAssertEqual([5, 13, 14].map(BeanAge.short), ["Ready in 9 d", "Ready in 1 d", "14 d"])
        XCTAssertEqual([5, 20, 50].map { BeanAge.rest($0, ready: "Jan 4") },
                       ["Best from Jan 4, two weeks after roasting", "Rested and in its prime", "Past its prime, drink it soon"])
        XCTAssertEqual(BeanAge.days(from: date(1, 20), to: date(15, 7), calendar: calendar), 14, "whole days, whatever the hour")
    }

    /// Frozen: the roast date no longer counts, cups from before keep the age of the beans.
    func testFrozenBeansDoNotAge() {
        let bean = Bean(name: "Guji")
        bean.roastDate = Date(timeIntervalSinceNow: -60 * 86_400)
        bean.frozenAt = Date(timeIntervalSinceNow: -30 * 86_400)
        XCTAssertEqual(bean.ageText, "Frozen")
        XCTAssertNil(bean.daysOffRoast)
        XCTAssertEqual(bean.daysOffRoast(at: Date(timeIntervalSinceNow: -31 * 86_400)), 29)
        bean.frozenAt = nil
        XCTAssertEqual(bean.ageText, "60 d off roast")
    }

    func testOlderSnapshotsStillDecode() throws {
        // A snapshot written before activity/setup/lastDose existed.
        let json = #"{"brewsThisWeek":3,"updated":0,"bean":{"name":"Guji","roaster":"","remaining":100,"bagWeight":250}}"#
        let snapshot = try JSONDecoder().decode(WidgetSnapshot.self, from: Data(json.utf8))
        XCTAssertNil(snapshot.activity)
        XCTAssertNil(snapshot.stats())
        XCTAssertNil(snapshot.bean?.cupsLeft)
        XCTAssertEqual(AppLink(url: URL(string: "brewlog://start")!), .start)
    }

    func testSnapshotKeepsTheNewFields() throws {
        let snapshot = WidgetSnapshot.placeholder
        let copy = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(copy, snapshot)
        XCTAssertEqual(copy.best?.shape, .hybrid)
        XCTAssertEqual(copy.shelf?.count, 3)
    }

    func testAgo() {
        let now = date(10, 12)
        func ago(_ seconds: Double) -> String { WidgetSnapshot.ago(now.addingTimeInterval(-seconds), now: now, calendar: calendar) }
        XCTAssertEqual(ago(20), "Just now")
        XCTAssertEqual(ago(25 * 60), "25 min ago")
        XCTAssertEqual(ago(3 * 3600), "3 h ago")
        XCTAssertEqual(ago(26 * 3600), "Yesterday")
        XCTAssertEqual(ago(4 * 86_400), "4 days ago")
        XCTAssertEqual(ago(21 * 86_400), "3 weeks ago")
    }

    func testSetupGrindOnlyForTheSameRecipe() {
        var snapshot = WidgetSnapshot(next: .init(recipeName: "Ultimate V60", grind: "23 clicks"),
                                      setup: .init(recipeName: "Ultimate V60", dose: 15))
        XCTAssertEqual(snapshot.setupGrind, "23 clicks")
        snapshot.setup?.recipeName = "4:6 Method"
        XCTAssertNil(snapshot.setupGrind, "the grind belongs to another recipe")
    }

    func testTimelineIsRedrawnAfterMidnight() {
        let now = date(10, 21)
        let dates = WidgetTimes.dates(from: now, calendar: calendar)
        XCTAssertEqual(dates.first, now)
        XCTAssertEqual(dates, dates.sorted())
        XCTAssertTrue(dates.contains { $0 > date(11, 0) && $0 < date(11, 0).addingTimeInterval(60) })
    }
}
