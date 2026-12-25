import XCTest
import SwiftData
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

    @MainActor
    func testThePriceSurvivesABackupAndReachesTheStatistics() throws {
        func container() throws -> ModelContainer {
            try ModelContainer(for: Bean.self, Equipment.self, Brew.self, SavedRecipe.self,
                               configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        // Kept until the end: a context alone doesn't hold on to its store.
        let containers = [try container(), try container()]
        defer { withExtendedLifetime(containers) {} }
        let source = ModelContext(containers[0]), copy = ModelContext(containers[1])
        let bean = Bean(name: "Guji")
        bean.price = 12.5
        source.insert(bean)
        let brew = Brew()
        source.insert(brew)
        brew.dose = 20
        brew.bean = bean
        XCTAssertEqual(try XCTUnwrap(brew.statsEntry.cost), 1, accuracy: 1e-9)

        _ = try DataImporter.importData(try DataImporter.exportBackup(from: source), into: copy)
        XCTAssertEqual(try copy.fetch(FetchDescriptor<Bean>()).first?.price, 12.5)
    }
}
