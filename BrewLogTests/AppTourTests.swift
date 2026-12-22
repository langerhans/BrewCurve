import XCTest
@testable import BrewLog

final class AppTourTests: XCTestCase {
    /// Rebuilding the Brew tab puts a second copy of each element in the same place before the old one goes away.
    func testAnOldCopyLeavingKeepsTheNewOne() {
        let tour = AppTour()
        tour.start(espresso: false)
        tour.next()
        tour.next()
        XCTAssertEqual(tour.current?.anchor, "brew.scaleCard")
        let old = UUID(), new = UUID()
        let frame = CGRect(x: 10, y: 50, width: 44, height: 44)
        tour.report("brew.scaleCard", frame: frame, from: old)
        tour.report("brew.scaleCard", frame: frame, from: new)
        tour.report("brew.scaleCard", frame: frame.offsetBy(dx: 5, dy: 0), from: old)
        XCTAssertEqual(tour.currentFrame, frame, "the newest copy counts")
        tour.remove("brew.scaleCard", from: old)
        XCTAssertEqual(tour.currentFrame, frame)
        XCTAssertFalse(tour.isWaiting)
        tour.remove("brew.scaleCard", from: new)
        XCTAssertTrue(tour.isWaiting)
    }

    /// The system may report a bar item as gone while it is still shown: the tour goes on.
    func testAStepForABarItemNeverWaits() {
        let tour = AppTour()
        tour.start(espresso: false)
        tour.next()
        XCTAssertEqual(tour.current?.anchor, "brew.scale")
        XCTAssertFalse(tour.isWaiting, "no place known yet: the card shows without a highlight")
        let old = UUID(), new = UUID()
        let frame = CGRect(x: 20, y: 66, width: 90, height: 36)
        tour.report("brew.scale", frame: frame.offsetBy(dx: 40, dy: 0), from: old)
        tour.report("brew.scale", frame: frame, from: new)
        tour.remove("brew.scale", from: old)
        tour.remove("brew.scale", from: new)
        XCTAssertEqual(tour.currentFrame, frame)
    }
}
