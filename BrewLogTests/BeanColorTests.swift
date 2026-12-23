import XCTest
@testable import BrewLog

/// The same pictures as BeanColorTest.kt.
final class BeanColorTests: XCTestCase {
    /// 20 × 20 pixels: `middle` in the inner 10 × 10, `rim` around it.
    private func picture(middle: UInt32, rim: UInt32) -> [UInt8] {
        (0..<400).flatMap { index -> [UInt8] in
            let inside = (5..<15).contains(index % 20) && (5..<15).contains(index / 20)
            let color = inside ? middle : rim
            return [UInt8(color >> 16 & 255), UInt8(color >> 8 & 255), UInt8(color & 255), 255]
        }
    }

    private func found(middle: UInt32, rim: UInt32) -> UInt32? {
        BeanColor.prominent(rgba: picture(middle: middle, rim: rim), width: 20, height: 20)
    }

    func testTheBagBeatsTheTable() {
        XCTAssertEqual(found(middle: 0xE02890, rim: 0x9C7A58), 0xE02890, "a pink bag on a wooden table")
        XCTAssertEqual(found(middle: 0x2060D0, rim: 0xFFFFFF), 0x2060D0)
    }

    func testDarkColorsAreBrightened() {
        XCTAssertEqual(found(middle: 0x004000, rim: 0x101010), 0x189E18)
    }

    func testABagWithoutColorHasNone() {
        XCTAssertNil(found(middle: 0xFFFFFF, rim: 0x303030))
        XCTAssertNil(BeanColor.prominent(rgba: [], width: 0, height: 0))
    }

    func testReadsAPhoto() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 200)).image { context in
            UIColor(red: 0.1, green: 0.4, blue: 0.9, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
        }
        let color = try XCTUnwrap(BeanColor.prominent(photo: XCTUnwrap(image.jpegData(compressionQuality: 0.8))))
        XCTAssertGreaterThan(color & 255, 180)
        XCTAssertLessThan(color >> 16, 90)
    }
}
