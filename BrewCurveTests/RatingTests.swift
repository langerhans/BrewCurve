import XCTest
import SwiftData
@testable import BrewLog

final class RatingTests: XCTestCase {
    func testBrewsRatedBeforeHalfStarsKeepTheirRating() {
        let brew = Brew()
        brew.rating = 4 // what older versions stored
        XCTAssertEqual(brew.score, 4)
        brew.feedbackRaw = "perfect"
        XCTAssertEqual(brew.feedback, [.perfect])
        XCTAssertEqual(TasteFeedback.perfect.title, "Got the best out of it")
    }

    func testHalfStarsKeepWholeStarsInStep() {
        let brew = Brew()
        brew.score = 4.5
        XCTAssertEqual(brew.score, 4.5)
        XCTAssertEqual(brew.rating, 4)
        brew.score = 0.5
        XCTAssertEqual(brew.rating, 1, "still counts as rated")
        XCTAssertEqual(brew.score, 0.5)
        brew.rating = 3 // changed without knowing half stars
        XCTAssertEqual(brew.score, 3)
        brew.score = 0
        XCTAssertFalse(brew.isReviewed)
    }

    func testTasteScores() {
        let brew = Brew()
        brew.tasteScores[.body] = 2
        brew.tasteScores[.aroma] = 5
        XCTAssertEqual(brew.tasteScoresRaw, "aroma:5,body:2")
        brew.tasteScores[.aroma] = nil
        XCTAssertEqual(brew.tasteScores, [.body: 2])
        brew.tasteScoresRaw = "body:9,colour:3,acidity:x,aftertaste:1"
        XCTAssertEqual(brew.tasteScores, [.aftertaste: 1])
    }

    func testSlidingGivesTenths() {
        let brew = Brew()
        brew.score = 4.3
        XCTAssertEqual(brew.score, 4.3)
        XCTAssertEqual(brew.rating, 4)
        XCTAssertEqual(StarScore.text(brew.score), "4.3")
        XCTAssertEqual(StarScore.snapped(3.26), 3.3)
        XCTAssertEqual(StarScore.snapped(0.1), 0.5)
        brew.tasteScores[.body] = 2.4
        XCTAssertEqual(brew.tasteScoresRaw, "body:2.4")
        XCTAssertEqual(brew.tasteScores, [.body: 2.4])
    }

    func testBackupFields() throws {
        let json = """
        { "app": "BrewLog", "format": 1, "data": {
          "beans": [ { "id": "a", "name": "Guji", "verdict": "ordinary", "buyAgain": "no" },
                     { "id": "b", "name": "Old" }, { "id": "c", "name": "New", "verdict": "legendary" } ],
          "brews": [ { "id": "1", "rating": 4, "stars": 4.5, "tasteScores": { "body": 3, "acidity": 8, "x": 2, "aroma": "hi" } },
                     { "id": "2", "rating": 3 }, { "id": "3", "rating": 2, "stars": 4.5 } ] } }
        """
        let backup = try BrewCurveBackup.decode(Data(json.utf8))
        XCTAssertEqual(backup.beans.map(\.verdict), [.ordinary, nil, nil])
        XCTAssertEqual(backup.beans.map(\.buyAgain), [.no, nil, nil])
        XCTAssertEqual(backup.brews.map(\.stars), [4.5, nil, nil])
        XCTAssertEqual(backup.brews[0].tasteScores, ["body": 3])
    }

    @MainActor
    func testBackupRoundTrip() throws {
        func container() throws -> ModelContainer {
            try ModelContainer(for: Bean.self, Equipment.self, Brew.self, SavedRecipe.self,
                               configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        let source = try container()
        let bean = Bean(name: "Guji")
        bean.verdict = .standout
        bean.buyAgain = .yes
        bean.roastDate = Date(timeIntervalSinceNow: -60 * 86_400)
        bean.frozenAt = Date(timeIntervalSinceNow: -30 * 86_400)
        source.mainContext.insert(bean)
        let brew = Brew()
        source.mainContext.insert(brew)
        brew.bean = bean
        brew.score = 3.5
        brew.tasteScores = [.sweetness: 4]
        try source.mainContext.save()

        let target = try container()
        let data = try DataImporter.exportBackup(from: source.mainContext)
        _ = try DataImporter.importBackup(BrewCurveBackup.decode(data), into: target.mainContext)
        let copy = try XCTUnwrap(target.mainContext.fetch(FetchDescriptor<Brew>()).first)
        XCTAssertEqual(copy.score, 3.5)
        XCTAssertEqual(copy.rating, 3)
        XCTAssertEqual(copy.tasteScores, [.sweetness: 4])
        XCTAssertEqual(copy.bean?.verdict, .standout)
        XCTAssertEqual(copy.bean?.buyAgain, .yes)
        // Frozen: the roast date no longer counts, cups from before keep the age of the beans.
        XCTAssertEqual(copy.bean?.ageText, "Frozen")
        XCTAssertNil(copy.bean?.daysOffRoast)
        XCTAssertEqual(copy.bean?.daysOffRoast(at: Date(timeIntervalSinceNow: -31 * 86_400)), 29)
        copy.bean?.frozenAt = nil
        XCTAssertEqual(copy.bean?.ageText, "60 d off roast")
    }
}
