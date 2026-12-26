import XCTest
@testable import BrewLog

final class BrewMistakeTests: XCTestCase {
    private func check(espresso: Bool = true, scale: Bool = true, time: Double, weight: Double, target: Double = 36) -> BrewMistake? {
        BrewMistake.check(isEspresso: espresso, usedScale: scale, totalTime: time, finalWeight: weight, targetWater: target)
    }

    func testTooShortOrHardlyAnyWeightIsAMistake() {
        XCTAssertEqual(check(time: 0, weight: 0), .tooShort)
        XCTAssertEqual(check(scale: false, time: 5, weight: 0), .tooShort)
        XCTAssertEqual(check(time: 25, weight: 3), .tooLittle)
        XCTAssertEqual(check(espresso: false, time: 20, weight: 240, target: 240), .tooShort, "pour-overs need more time")
    }

    func testARealBrewIsFine() {
        XCTAssertNil(check(time: 28, weight: 36))
        XCTAssertNil(check(scale: false, time: 28, weight: 0), "without a scale the weight doesn't count")
        XCTAssertNil(check(espresso: false, time: 180, weight: 240, target: 240))
    }
}
