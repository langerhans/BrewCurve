import SwiftData
import XCTest
@testable import BrewLog

@MainActor
final class BrewTrashTests: XCTestCase {
    private var folder: URL!
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }

    override func setUp() async throws {
        folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        container = try ModelContainer(for: Bean.self, Equipment.self, Brew.self, SavedRecipe.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func makeBrew() throws -> (Brew, Bean) {
        let bean = Bean(name: "Guji", roaster: "Eins")
        bean.remaining = 100
        context.insert(bean)
        let brew = Brew()
        context.insert(brew)
        brew.bean = bean
        brew.recipeName = "Everyday 3-Pour"
        brew.recipe = RecipeLibrary.presets.first
        brew.dose = 15
        brew.score = 4.3
        brew.tasteScores = [.sweetness: 3.7]
        brew.milkWeight = 120
        brew.samples = [WeightSample(t: 0, w: 0), WeightSample(t: 2, w: 40)]
        try context.save()
        return (brew, bean)
    }

    private func brews() throws -> [Brew] { try context.fetch(FetchDescriptor<Brew>()) }

    func testUndoBringsEverythingBack() throws {
        let (brew, bean) = try makeBrew()
        let id = brew.id
        let trash = BrewTrash(folder: folder)
        trash.delete([brew], from: context)
        XCTAssertTrue(try brews().isEmpty)
        XCTAssertEqual(trash.entries.map(\.recipeName), ["Everyday 3-Pour"])
        XCTAssertEqual(trash.entries.first?.beanName, "Guji · Eins")
        XCTAssertEqual(trash.justDeleted.count, 1)

        trash.undo(into: context)
        let copy = try XCTUnwrap(brews().first)
        XCTAssertEqual(copy.id, id)
        XCTAssertEqual(copy.score, 4.3)
        XCTAssertEqual(copy.tasteScores, [.sweetness: 3.7])
        XCTAssertEqual(copy.milkWeight, 120)
        XCTAssertEqual(copy.samples.count, 2)
        XCTAssertEqual(copy.bean?.id, bean.id)
        XCTAssertEqual(bean.remaining, 100, "deleting a brew doesn't touch the bag")
        XCTAssertTrue(trash.entries.isEmpty)
        XCTAssertTrue(trash.justDeleted.isEmpty)
    }

    func testADiscardedBrewTakesItsCoffeeAlongAgain() throws {
        let (brew, bean) = try makeBrew()
        let trash = BrewTrash(folder: folder)
        trash.delete([brew], from: context, putBack: true)
        XCTAssertEqual(bean.remaining, 115)
        trash.restore(trash.entries, into: context)
        XCTAssertEqual(bean.remaining, 100)
        XCTAssertEqual(try brews().count, 1)
    }

    func testStaysForThirtyDaysOverRestarts() throws {
        let (brew, _) = try makeBrew()
        let now = Date()
        BrewTrash(folder: folder).delete([brew], from: context, now: now)

        let later = BrewTrash(folder: folder, now: now.addingTimeInterval(29.5 * 86_400))
        XCTAssertEqual(later.entries.count, 1)
        XCTAssertEqual(later.entries.first?.daysLeft(now: now.addingTimeInterval(29.5 * 86_400)), 1)
        XCTAssertTrue(BrewTrash(folder: folder, now: now.addingTimeInterval(30.5 * 86_400)).entries.isEmpty)
        XCTAssertTrue(BrewTrash(folder: folder, now: now).entries.isEmpty, "gone for good")
    }

    func testABrewIsKeptWhenTheTrashCannotBeWritten() throws {
        let (brew, bean) = try makeBrew()
        // A file where the folder should be: nothing can be written there.
        try Data().write(to: folder)
        let trash = BrewTrash(folder: folder)
        trash.delete([brew], from: context, putBack: true)
        XCTAssertEqual(try brews().map(\.id), [brew.id])
        XCTAssertEqual(bean.remaining, 100, "nothing was discarded")
        XCTAssertTrue(trash.entries.isEmpty)
        XCTAssertTrue(trash.justDeleted.isEmpty)
        XCTAssertTrue(trash.deleteFailed)

        try FileManager.default.removeItem(at: folder)
        trash.delete([brew], from: context)
        XCTAssertTrue(try brews().isEmpty)
        XCTAssertFalse(trash.deleteFailed)
    }
}
