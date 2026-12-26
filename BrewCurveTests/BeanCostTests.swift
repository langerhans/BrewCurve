import XCTest
@testable import BrewLog

/// Same scenarios as BeanCostTest.kt.
final class BeanCostTests: XCTestCase {
    func testACupCostsItsShareOfTheBag() throws {
        XCTAssertEqual(try XCTUnwrap(BeanCost.of(dose: 15, price: 15, bagWeight: 250)), 0.9, accuracy: 1e-9)
        XCTAssertNil(BeanCost.of(dose: 15, price: nil, bagWeight: 250))
        XCTAssertNil(BeanCost.of(dose: 15, price: 15, bagWeight: 0))
        XCTAssertNil(BeanCost.of(dose: 0, price: 15, bagWeight: 250))
        XCTAssertNil(BeanCost.of(dose: 15, price: -2, bagWeight: 250))
    }

    func testMoneyInTheCurrencyOfTheRegion() {
        XCTAssertEqual(BeanCost.text(0.9, locale: Locale(identifier: "de_DE")).replacingOccurrences(of: "\u{A0}", with: " "), "0,90 €")
        XCTAssertEqual(BeanCost.text(0.9, locale: Locale(identifier: "en_US")), "$0.90")
        XCTAssertEqual(BeanCost.symbol(locale: Locale(identifier: "de_DE")), "€")
    }
}
