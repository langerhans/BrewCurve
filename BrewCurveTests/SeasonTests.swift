import XCTest
@testable import BrewLog

/// The same dates as web/tests/season.test.ts and SeasonTest.kt.
final class SeasonTests: XCTestCase {
    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    func testEaster() {
        let days = [2024, 2025, 2026, 2027, 2028, 2038].map { year -> String in
            let easter = Season.easterSunday(year)
            return "\(easter.month)/\(easter.day)"
        }
        XCTAssertEqual(days, ["3/31", "4/20", "4/5", "3/28", "4/16", "4/25"])
    }

    func testFollowsTheDate() {
        let expected: [(Int, Int, Int, Season)] = [
            (2026, 11, 30, .autumn), (2026, 12, 1, .christmas), (2026, 12, 26, .christmas), (2026, 12, 27, .winter),
            (2026, 12, 31, .newYear), (2027, 1, 1, .newYear), (2027, 1, 2, .winter), (2027, 2, 3, .winter),
            (2027, 2, 4, .carnival), (2027, 2, 9, .carnival), (2027, 2, 10, .winter), (2027, 2, 14, .valentine),
            (2027, 3, 20, .spring), (2027, 3, 21, .easter), (2027, 3, 29, .easter), (2027, 3, 30, .spring),
            (2027, 6, 1, .summer), (2027, 10, 1, .coffeeDay), (2027, 10, 24, .halloween), (2027, 11, 1, .autumn),
            (2026, 2, 14, .valentine), (2026, 2, 13, .carnival),
        ]
        for (year, month, day, season) in expected {
            XCTAssertEqual(Season.on(date(year, month, day)), season, "\(year)-\(month)-\(day)")
        }
    }

    func testWishesOnlyOnTheFeastItself() {
        XCTAssertNil(Season.christmas.wish(on: date(2026, 12, 23)))
        XCTAssertEqual(Season.christmas.wish(on: date(2026, 12, 24)), "Merry Christmas")
        XCTAssertEqual(Season.newYear.wish(on: date(2026, 12, 31)), "New Year's Eve")
        XCTAssertEqual(Season.newYear.wish(on: date(2027, 1, 1)), "Happy New Year")
        XCTAssertNil(Season.easter.wish(on: date(2027, 3, 27)))
        XCTAssertEqual(Season.easter.wish(on: date(2027, 3, 28)), "Happy Easter")
        XCTAssertEqual(Season.halloween.wish(on: nil), "Happy Halloween")
        XCTAssertNil(Season.winter.wish(on: nil))
    }

    func testEveryDrawingIsThere() {
        for season in Season.allCases {
            for name in [season.look.hat] + season.look.falling + season.look.burst {
                XCTAssertNotNil(UIImage(named: name), name)
            }
        }
        XCTAssertNotNil(UIImage(named: "drift"))
    }
}
