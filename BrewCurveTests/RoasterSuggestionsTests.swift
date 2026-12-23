import XCTest
@testable import BrewLog

final class RoasterSuggestionsTests: XCTestCase {
    func testEachRoasterOnceMostUsedFirst() {
        let all = RoasterSuggestions.all(["Fjord", "  Bonanza ", "bonanza", "", "April", "Bonanza"])
        XCTAssertEqual(all, ["Bonanza", "April", "Fjord"])
    }

    func testTypingFiltersByNameStartFirst() {
        let known = ["Coffee Collective", "La Cabra", "Calendar Coffee"]
        XCTAssertEqual(RoasterSuggestions.matching(known, query: "ca"), ["Calendar Coffee", "La Cabra"])
        XCTAssertEqual(RoasterSuggestions.matching(known, query: "COFFEE"), ["Coffee Collective", "Calendar Coffee"])
    }

    func testNothingWhenTheNameIsAlreadyKnown() {
        XCTAssertEqual(RoasterSuggestions.matching(["La Cabra"], query: "la cabra"), [])
    }

    func testEmptyQueryShowsTheList() {
        XCTAssertEqual(RoasterSuggestions.matching(["A", "B"], query: " "), ["A", "B"])
    }
}

final class GearMigrationsTests: XCTestCase {
    func testZP6NamesAreRecognised() {
        XCTAssertTrue(GearMigrations.isZP6("1Zpresso ZP6 Special"))
        XCTAssertTrue(GearMigrations.isZP6("Zpresso zp 6"))
        XCTAssertFalse(GearMigrations.isZP6("1Zpresso J-Max"))
    }

    func testTheZP6PresetStartsAt5point5() {
        let preset = EquipmentPreset.grinders.first { $0.name == "1Zpresso ZP6 Special" }
        XCTAssertEqual(preset?.grinder?.defaultGrind, 5.5)
    }
}
