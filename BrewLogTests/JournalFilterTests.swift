import XCTest
@testable import BrewLog

final class JournalFilterTests: XCTestCase {
    func testAllMatchesEverything() {
        let filter = JournalFilter()
        XCTAssertFalse(filter.isActive)
        XCTAssertTrue(filter.matches(isEspresso: true, isReviewed: true, bean: nil, recipe: "A"))
        XCTAssertTrue(filter.matches(isEspresso: false, isReviewed: false, bean: "B", recipe: "A"))
    }

    func testKind() {
        var filter = JournalFilter(kind: .espresso)
        XCTAssertTrue(filter.matches(isEspresso: true, isReviewed: true, bean: nil, recipe: "A"))
        XCTAssertFalse(filter.matches(isEspresso: false, isReviewed: true, bean: nil, recipe: "A"))
        filter.kind = .filter
        XCTAssertFalse(filter.matches(isEspresso: true, isReviewed: true, bean: nil, recipe: "A"))
        XCTAssertTrue(filter.matches(isEspresso: false, isReviewed: true, bean: nil, recipe: "A"))
    }

    func testToReviewBeanAndRecipeCombine() {
        let filter = JournalFilter(kind: .all, toReview: true, bean: "Booze Cruise · DAK", recipe: "9 Bar Espresso")
        XCTAssertTrue(filter.isActive)
        XCTAssertTrue(filter.matches(isEspresso: true, isReviewed: false, bean: "Booze Cruise · DAK", recipe: "9 Bar Espresso"))
        XCTAssertFalse(filter.matches(isEspresso: true, isReviewed: true, bean: "Booze Cruise · DAK", recipe: "9 Bar Espresso"))
        XCTAssertFalse(filter.matches(isEspresso: true, isReviewed: false, bean: nil, recipe: "9 Bar Espresso"))
        XCTAssertFalse(filter.matches(isEspresso: true, isReviewed: false, bean: "Booze Cruise · DAK", recipe: "Other"))
    }

    func testOptionsMostFrequentFirst() {
        XCTAssertEqual(JournalFilter.options(["B", "A", nil, "", "B", "C", "A", "B"]), ["B", "A", "C"])
    }

    func testBeansAreGroupedByRoaster() {
        func bean(_ name: String, _ roaster: String) -> JournalFilter.BeanOption {
            .init(name: name, roaster: roaster, display: roaster.isEmpty ? name : "\(name) · \(roaster)")
        }
        let groups = JournalFilter.beansByRoaster([
            bean("Kenya", "DAK"), bean("Blackberry Dust", "DAK"), bean("Guji", ""), bean("Kenya", "DAK"), bean("Ruiru", "April"),
        ])
        XCTAssertEqual(groups.map(\.roaster), ["April", "DAK", ""])
        XCTAssertEqual(groups[1].beans.map(\.name), ["Blackberry Dust", "Kenya"])
        XCTAssertEqual(groups[2].beans.map(\.name), ["Guji"])
    }
}


final class PickerOptionGroupTests: XCTestCase {
    func testBeansAreListedUnderTheirRoaster() {
        let options = [
            PickerOption(id: UUID(), name: "Sticky Pudding", group: "DAK Coffee"),
            PickerOption(id: UUID(), name: "Äthiopien", group: "Pure Coffee"),
            PickerOption(id: UUID(), name: "Blackberry Dust", group: "DAK COFFEE"),
            PickerOption(id: UUID(), name: "Guji", group: ""),
        ]
        let groups = PickerOption.grouped(options)
        XCTAssertEqual(groups.map(\.title), ["DAK Coffee", "Pure Coffee", "Other"])
        XCTAssertEqual(groups[0].options.map(\.name), ["Blackberry Dust", "Sticky Pudding"])
    }

    // MARK: Sections by time

    private var utc: Calendar {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func day(_ text: String) -> Date { ISO8601DateFormatter().date(from: text + "T09:00:00Z")! }

    func testJournalIsGroupedByTime() {
        let now = day("2026-12-22")
        let dates = ["2026-12-22", "2026-12-21", "2026-12-17", "2026-12-16", "2026-12-02", "2026-11-30", "2025-12-22"].map(day)
        let groups = JournalSections.group(dates, date: { $0 }, now: now, calendar: utc)
        XCTAssertEqual(groups.map(\.title), ["Today", "Yesterday", "Last 7 days", "December", "November", "December 2025"])
        XCTAssertEqual(groups.map(\.items.count), [1, 1, 2, 1, 1, 1])
    }

    func testLastWeekEndsToday() {
        let now = day("2026-12-22")
        let days = LastWeek.days(["2026-12-22", "2026-12-22", "2026-12-16", "2026-12-15"].map(day), now: now, calendar: utc)
        XCTAssertEqual(days.map(\.cups), [1, 0, 0, 0, 0, 0, 2])
    }

    func testSparklineIsScaledAndSmall() {
        let samples = (0...1_000).map { WeightSample(t: Double($0) / 10, w: Double($0) / 4) }
        let points = SparklineCache.reduce(samples)
        XCTAssertLessThanOrEqual(points.count, 42)
        XCTAssertEqual(points.first, CGPoint(x: 0, y: 0))
        XCTAssertEqual(points.last, CGPoint(x: 1, y: 1))
        XCTAssertTrue(SparklineCache.reduce([WeightSample(t: 0, w: 0), WeightSample(t: 5, w: 0)]).isEmpty)
    }
}
