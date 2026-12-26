import XCTest
@testable import BrewLog

/// The logic is Kotlin's (android/shared) and tested there, in WeightCleanupTest.kt. These check that the samples
/// and results survive the way there and back.
final class WeightCleanupTests: XCTestCase {
    func testCurvesComeBackCleanedWithTheirTimes() {
        // A pour of 4 g/s with a knock at 5 s.
        var samples = (0..<100).map { WeightSample(t: Double($0) * 0.2, w: Double($0) * 0.8) }
        let clean = samples
        samples[25].w += 60
        let curves = WeightCleanup.chartCurves(samples)
        XCTAssertEqual(curves.weight, WeightCleanup.despiked(samples))
        XCTAssertEqual(curves.weight.map(\.t), clean.map(\.t))
        for (found, real) in zip(curves.weight, clean) { XCTAssertEqual(found.w, real.w, accuracy: 1.7, "\(real.t) s") }
        XCTAssertEqual(curves.flows.count, 100)
        for flow in curves.flows[15..<85] { XCTAssertEqual(flow, 4, accuracy: 0.6) }
    }

    func testFinalWeight() throws {
        let samples = (0...20).map { WeightSample(t: Double($0) * 0.5, w: $0 < 20 ? 36.4 : 36.6) }
        XCTAssertEqual(try XCTUnwrap(WeightCleanup.settledFinalWeight(samples)), 36.4, accuracy: 0.001)
        XCTAssertNil(WeightCleanup.settledFinalWeight([]))
    }
}
