import XCTest
@testable import BrewLog

final class WhatsNewTests: XCTestCase {
    private let notes = WhatsNew(version: "2.14.0", ios: ["Compact brew tab"])

    private func pending(_ notes: WhatsNew?, installed: String = "2.14.0", lastSeen: String? = "2.13.0", onboarded: Bool = true) -> WhatsNew? {
        WhatsNew.pending(notes, installedVersion: installed, lastSeen: lastSeen, onboardingDone: onboarded)
    }

    func testShownOnceAfterAnUpdate() {
        XCTAssertEqual(pending(notes), notes)
        XCTAssertNil(pending(notes, lastSeen: "2.14.0"))
        XCTAssertEqual(pending(notes, lastSeen: nil), notes, "an existing install that never saw any")
    }

    func testNothingToShow() {
        XCTAssertNil(pending(notes, lastSeen: nil, onboarded: false), "a fresh install")
        XCTAssertNil(pending(WhatsNew(version: "2.14.0", ios: [])), "the release didn't change iOS")
        XCTAssertNil(pending(notes, installed: "0.1", lastSeen: nil), "notes of another version")
        XCTAssertNil(pending(nil, lastSeen: nil))
    }

    func testDecodesTheGeneratedFile() throws {
        let json = #"{"version":"2.14.0","ios":["A"],"android":[],"web":[]}"#
        XCTAssertEqual(try JSONDecoder().decode(WhatsNew.self, from: Data(json.utf8)).ios, ["A"])
    }
}

final class AppearanceModeTests: XCTestCase {
    func testAppearanceModes() {
        XCTAssertNil(AppearanceMode.system.colorScheme)
        XCTAssertEqual(AppearanceMode.dark.colorScheme, .dark)
        XCTAssertEqual(AppearanceMode(rawValue: "light"), .light)
        XCTAssertEqual(AppearanceMode.system.interfaceStyle, .unspecified)
        XCTAssertEqual(AppearanceMode.light.interfaceStyle, .light)
        XCTAssertEqual(AppearanceMode.dark.interfaceStyle, .dark)
    }
}
