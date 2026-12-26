import SwiftData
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

    func testOnlyTheOldPresetValueIsCorrected() throws {
        let store = try memoryStore()
        let context = ModelContext(store)
        let grinders = [("1Zpresso ZP6 Special", 4.5), ("My ZP6", 5), ("Ode", 4.5)].map { name, start in
            Equipment(name: name, type: .grinder, grinder: GrinderSpec(unit: .numbers, defaultGrind: start))
        }
        grinders.forEach(context.insert)
        GearMigrations.apply(context: context, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        XCTAssertEqual(grinders.map(\.grindDefault), [5.5, 5, 4.5])
    }
}
