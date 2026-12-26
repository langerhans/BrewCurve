import XCTest
@testable import BrewLog

/// How a shot that follows the machine's pump ends. `MachineManager` reports through its callbacks, called here directly.
final class MachineShotTests: XCTestCase {
    private let keys = [SettingsKey.demoScale, SettingsKey.machineKind]
    private var before: [String: Any] = [:]
    private let machine = MachineManager()
    private var finishes = 0

    override func setUp() {
        super.setUp()
        for key in keys { before[key] = UserDefaults.standard.object(forKey: key) }
        machine.kind = .none
        finishes = 0
    }

    override func tearDown() {
        machine.kind = .none
        for key in keys { UserDefaults.standard.set(before[key], forKey: key) }
        super.tearDown()
    }

    /// A shot the machine started `seconds` ago.
    private func runningShot(startedAgo seconds: TimeInterval) throws -> BrewSession {
        let scale = ScaleManager()
        scale.isDemo = false
        let recipe = try XCTUnwrap(RecipeLibrary.presets.first { $0.method.isEspresso })
        let session = BrewSession(recipe: recipe, scale: scale, machine: machine)
        session.onAutoFinish = { [weak self, weak session] in
            self?.finishes += 1
            session?.finish()
        }
        session.activate()
        addTeardownBlock { session.deactivate() }
        machine.onShot?(true, Date().addingTimeInterval(-seconds))
        XCTAssertEqual(session.phase, .brewing)
        return session
    }

    /// A shot with a scale that only sends what the test feeds it.
    private func shotWithReadings(startedAgo seconds: TimeInterval) throws -> (BrewSession, (Double, Date) -> Void) {
        let scale = ScaleManager()
        scale.isDemo = true
        let recipe = try XCTUnwrap(RecipeLibrary.presets.first { $0.method.isEspresso })
        let session = BrewSession(recipe: recipe, scale: scale, machine: machine)
        session.onAutoFinish = { [weak session] in session?.finish() }
        session.activate()
        addTeardownBlock { session.deactivate() }
        session.ready()
        let feed = try XCTUnwrap(scale.onWeight)
        scale.onWeight = nil
        machine.onShot?(true, Date().addingTimeInterval(-seconds))
        XCTAssertEqual(session.phase, .brewing)
        return (session, feed)
    }

    private func wait(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    func testTheShotTimeEndsWithThePump() throws {
        let session = try runningShot(startedAgo: 28)
        machine.onShot?(false, Date())
        wait(1.5)
        XCTAssertEqual(session.phase, .brewing, "the last drops")
        XCTAssertEqual(session.elapsed, 28, accuracy: 0.2)
        wait(2)
        XCTAssertEqual(session.phase, .finished)
        XCTAssertEqual(session.elapsed, 28, accuracy: 0.2)
        XCTAssertEqual(finishes, 1)
    }

    /// 0 bar after the pump stopped isn't part of the shot: it looked like channeling.
    func testThePressureCurveEndsWithThePump() throws {
        let session = try runningShot(startedAgo: 28)
        var status = MachineStatus()
        status.pressure = 9
        machine.onReading?(status, Date().addingTimeInterval(-1))
        machine.onShot?(false, Date())
        status.pressure = 0
        machine.onReading?(status, Date().addingTimeInterval(1))
        XCTAssertEqual(session.machineSamples.map(\.p), [9])
    }

    func testStoppedByHandDuringTheLastDropsKeepsThePumpTime() throws {
        let session = try runningShot(startedAgo: 28)
        machine.onShot?(false, Date())
        wait(1)
        session.finish()
        XCTAssertEqual(session.elapsed, 28, accuracy: 0.2)
    }

    func testAPumpThatStartsAgainKeepsTheShotGoing() throws {
        let session = try runningShot(startedAgo: 8)
        machine.onShot?(false, Date())
        wait(0.5)
        machine.onShot?(true, Date())
        wait(3.5)
        XCTAssertEqual(session.phase, .brewing)
        XCTAssertEqual(session.elapsed, 12, accuracy: 0.4)
    }

    func testALostConnectionEndsTheShotAfter30SecondsWithoutAScale() throws {
        let session = try runningShot(startedAgo: 48)
        machine.onConnectionLost?(Date().addingTimeInterval(-28.5))
        wait(0.5)
        XCTAssertEqual(session.phase, .brewing)
        wait(1.5)
        XCTAssertEqual(session.phase, .finished)
        XCTAssertEqual(session.elapsed, 19.5, accuracy: 0.2)
    }

    func testALostConnectionKeepsRecordingWhileTheCupFills() throws {
        let (session, feed) = try shotWithReadings(startedAgo: 48)
        feed(0, Date().addingTimeInterval(-47))
        machine.onConnectionLost?(Date().addingTimeInterval(-35))
        feed(20, Date().addingTimeInterval(-1))
        wait(1)
        XCTAssertEqual(session.phase, .brewing)
        XCTAssertEqual(session.elapsed, 49, accuracy: 0.3)
    }

    /// The pump stopped while nobody could tell: the machine is back and idle.
    func testAMachineThatComesBackIdleEndsTheShot() throws {
        let session = try runningShot(startedAgo: 30)
        machine.onConnectionLost?(Date().addingTimeInterval(-5))
        machine.kind = .demo
        wait(3.5)
        XCTAssertEqual(session.phase, .finished)
        XCTAssertEqual(session.elapsed, 25, accuracy: 0.2)
    }

    /// The scale only ever showed the cup: that isn't the yield.
    func testTheCupIsNotSavedAsTheYield() throws {
        let scale = ScaleManager()
        scale.isDemo = true
        let recipe = try XCTUnwrap(RecipeLibrary.presets.first { $0.method.isEspresso })
        let session = BrewSession(recipe: recipe, scale: scale, machine: machine)
        session.activate()
        addTeardownBlock { session.deactivate() }
        session.ready()
        scale.onWeight?(182, Date())
        machine.onShot?(true, Date())
        scale.onWeight?(182, Date())
        session.finish()
        XCTAssertFalse(session.usesScale)
        XCTAssertEqual(session.finalWeight, recipe.water)
    }

    /// Without a machine nobody says when the pump stops, and a cup that is gone never settles.
    func testACupTakenAwayAfterStopNowEndsTheShot() throws {
        let start = Date().addingTimeInterval(-26)
        let (session, feed) = try shotWithReadings(startedAgo: 26)
        for t in stride(from: 0.0, through: 25, by: 0.1) { feed(min(t * 1.5, 36), start.addingTimeInterval(t)) }
        XCTAssertTrue(session.stopRequested || session.phase == .finished)
        feed(-182, Date())
        wait(0.3)
        XCTAssertEqual(session.phase, .finished)
        XCTAssertEqual(session.finalWeight, 36, accuracy: 1)
    }

    func testDiscardingARunningShotStopsThePump() throws {
        machine.kind = .demo
        let session = try runningShot(startedAgo: 5)
        machine.startShot()
        for _ in 0..<40 where !machine.status.isPullingShot { wait(0.1) }
        XCTAssertTrue(machine.status.isPullingShot)
        session.discard()
        // The demo machine reports twice a second.
        wait(0.8)
        XCTAssertFalse(machine.status.isPullingShot)
    }

    /// Switched off half way: the scale keeps sending, but nothing happens in the cup any more.
    func testAMachineThatStaysAwayEndsTheShotOnceTheCupStopsFilling() throws {
        let start = Date().addingTimeInterval(-55)
        let (session, feed) = try shotWithReadings(startedAgo: 55)
        for t in stride(from: 0.0, through: 20, by: 0.1) { feed(t, start.addingTimeInterval(t)) }
        machine.onConnectionLost?(start.addingTimeInterval(20))
        for t in stride(from: 20.1, through: 54, by: 0.1) { feed(20, start.addingTimeInterval(t)) }
        wait(0.5)
        XCTAssertEqual(session.phase, .finished)
        XCTAssertEqual(session.elapsed, 20, accuracy: 0.2)
    }

    func testADiscardedShotIsNeverFinished() throws {
        let session = try runningShot(startedAgo: 5)
        machine.onShot?(false, Date())
        session.discard()
        wait(3.5)
        XCTAssertEqual(finishes, 0)
    }

    /// The screen that closes only calls `deactivate()`.
    func testAClosedShotIsNeverFinished() throws {
        let session = try runningShot(startedAgo: 5)
        machine.onShot?(false, Date())
        session.deactivate()
        wait(3.5)
        XCTAssertEqual(finishes, 0)
        XCTAssertNil(session.onAutoFinish)
    }

    func testBackToPreparationCancelsThePendingFinish() throws {
        let session = try runningShot(startedAgo: 5)
        machine.onShot?(false, Date())
        session.undoStart()
        session.ready()
        session.startManually()
        wait(3.5)
        XCTAssertEqual(session.phase, .brewing)
        XCTAssertEqual(finishes, 0)
    }
}
