import SwiftData
import UIKit
import XCTest
@testable import BrewLog

@MainActor
final class DeletedBeanTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }

    override func setUp() async throws {
        container = try ModelContainer(for: Bean.self, Equipment.self, Brew.self, SavedRecipe.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func makeBean() throws -> Bean {
        let bean = Bean(name: "Guji", roaster: "Eins")
        bean.origin = "Ethiopia"
        bean.varietal = "Heirloom"
        bean.process = .natural
        bean.roastLevel = .medium
        bean.roastDate = Date(timeIntervalSince1970: 1_700_000_000)
        bean.tastingNotes = "Blueberry"
        bean.notes = "From the market"
        bean.bagWeight = 500
        bean.remaining = 120
        bean.price = 18.5
        bean.isArchived = true
        bean.frozenAt = Date(timeIntervalSince1970: 1_700_500_000)
        bean.createdAt = Date(timeIntervalSince1970: 1_699_000_000)
        bean.externalID = "beanconqueror:1"
        bean.verdict = BeanVerdict.allCases.first
        bean.buyAgain = BuyAgain.allCases.first
        bean.photo = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).jpegData(withCompressionQuality: 1) {
            UIColor.brown.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        context.insert(bean)
        return bean
    }

    private func makeBrew(_ bean: Bean?) -> Brew {
        let brew = Brew()
        context.insert(brew)
        brew.bean = bean
        return brew
    }

    private func beans() throws -> [Bean] { try context.fetch(FetchDescriptor<Bean>()) }

    private func backup() throws -> BrewCurveBackup {
        try BrewCurveBackup.decode(DataImporter.exportBackup(from: context))
    }

    func testUndoBringsBackTheBeanAndItsBrews() throws {
        let bean = try makeBean()
        let id = bean.id
        let own = [makeBrew(bean), makeBrew(bean)]
        let other = makeBrew(nil)
        try context.save()
        let before = try backup()
        let photo = try XCTUnwrap(bean.photo)

        let deleted = DeletedBean(deleting: bean, from: context)
        XCTAssertEqual(deleted.name, "Guji")
        XCTAssertTrue(try beans().isEmpty)
        XCTAssertTrue(own.allSatisfy { $0.bean == nil })

        deleted.restore(into: context)
        let copy = try XCTUnwrap(beans().first)
        XCTAssertEqual(copy.id, id)
        XCTAssertEqual(copy.photo, photo)
        XCTAssertEqual(Set((copy.brews ?? []).map(\.id)), Set(own.map(\.id)))
        XCTAssertNil(other.bean)
        // The backup has every field of a bean.
        XCTAssertEqual(String(describing: try backup().beans), String(describing: before.beans))
    }

    func testUndoLeavesWhatChangedMeanwhile() throws {
        let bean = try makeBean()
        let id = bean.id
        let moved = makeBrew(bean), kept = makeBrew(bean), gone = makeBrew(bean)
        try context.save()
        let deleted = DeletedBean(deleting: bean, from: context)

        // One brew got other beans, one was deleted, and a sync brought the bean back.
        let newBean = Bean(name: "Huila")
        context.insert(newBean)
        moved.bean = newBean
        context.delete(gone)
        let synced = Bean(name: "Guji")
        synced.id = id
        context.insert(synced)
        try context.save()

        deleted.restore(into: context)
        XCTAssertEqual(try beans().count, 2, "no second copy")
        XCTAssertEqual(moved.bean?.id, newBean.id)
        XCTAssertEqual(kept.bean?.id, id)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Brew>()), 2)
    }
}
