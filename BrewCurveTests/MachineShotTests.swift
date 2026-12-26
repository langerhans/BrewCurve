import XCTest
@testable import BrewLog

/// How a shot that follows the machine's pump ends. `MachineManager` reports through its callbacks, called here directly.
/// The time is the test's own: nothing waits for a shot, so a slow simulator can't change the result.
final class MachineShotTests: XCTestCase {
    private let keys = [SettingsKey.demoScale, SettingsKey.machineKind]
    private var before: [String: Any] = [:]
    private var now = Date()
    private lazy var machine = MachineManager(clock: { [unowned self] in self.now })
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
        let session = BrewSession(recipe: recipe, scale: scale, machine: machine, clock: { [unowned self] in self.now })
        session.onAutoFinish = { [weak self, weak session] in
            self?.finishes += 1
            session?.finish()
        }
        session.activate()
        addTeardownBlock { session.deactivate() }
        machine.onShot?(true, now.addingTimeInterval(-seconds))
        XCTAssertEqual(session.phase, .brewing)
        return session
    }

    /// A shot with a scale that only sends what the test feeds it.
    private func shotWithReadings(startedAgo seconds: TimeInterval) throws -> (BrewSession, (Double, Date) -> Void) {
        let scale = ScaleManager()
        scale.isDemo = true
        let recipe = try XCTUnwrap(RecipeLibrary.presets.first { $0.method.isEspresso })
        let session = BrewSession(recipe: recipe, scale: scale, machine: machine, clock: { [unowned self] in self.now })
        session.onAutoFinish = { [weak session] in session?.finish() }
        session.activate()
        addTeardownBlock { session.deactivate() }
        session.ready()
        let feed = try XCTUnwrap(scale.onWeight)
        scale.onWeight = nil
        machine.onShot?(true, now.addingTimeInterval(-seconds))
        XCTAssertEqual(session.phase, .brewing)
        return (session, feed)
    }

    /// Moves the time on in the steps of the session's timer.
    private func pass(_ seconds: TimeInterval, _ session: BrewSession) {
        for _ in 0..<Int((seconds / 0.05).rounded()) {
            now.addTimeInterval(0.05)
            session.tick()
        }
    }

    /// For the demo machine, which reports with a real timer. The limit only matters when the condition never comes.
    private func waitUntil(_ condition: () -> Bool) {
        let limit = Date().addingTimeInterval(60)
        while !condition() && Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
    }

    func testTheShotTimeEndsWithThePump() throws {
        let session = try runningShot(startedAgo: 28)
        machine.onShot?(false, now)
        pass(1.5, session)
        XCTAssertEqual(session.phase, .brewing, "the last drops")
        XCTAssertEqual(session.elapsed, 28, accuracy: 0.1)
        pass(2, session)
        XCTAssertEqual(session.phase, .finished)
        XCTAssertEqual(session.elapsed, 28, accuracy: 0.1)
        XCTAssertEqual(finishes, 1)
    }

    /// 0 bar after the pump stopped isn't part of the shot: it looked like channeling.
    func testThePressureCurveEndsWithThePump() throws {
        let session = try runningShot(startedAgo: 28)
        var status = MachineStatus()
        status.pressure = 9
        machine.onReading?(status, now.addingTimeInterval(-1))
        machine.onShot?(false, now)
        status.pressure = 0
        machine.onReading?(status, now.addingTimeInterval(1))
        XCTAssertEqual(session.machineSamples.map(\.p), [9])
    }

    func testStoppedByHandDuringTheLastDropsKeepsThePumpTime() throws {
        let session = try runningShot(startedAgo: 28)
        machine.onShot?(false, now)
        pass(1, session)
        session.finish()
        XCTAssertEqual(session.elapsed, 28, accuracy: 0.1)
    }

    func testAPumpThatStartsAgainKeepsTheShotGoing() throws {
        let session = try runningShot(startedAgo: 8)
        machine.onShot?(false, now)
        pass(0.5, session)
        machine.onShot?(true, now)
        pass(3.5, session)
        XCTAssertEqual(session.phase, .brewing)
        XCTAssertEqual(session.elapsed, 12, accuracy: 0.1)
    }

    func testALostConnectionEndsTheShotAfter30SecondsWithoutAScale() throws {
        let session = try runningShot(startedAgo: 48)
        machine.onConnectionLost?(now.addingTimeInterval(-28.5))
        pass(0.5, session)
        XCTAssertEqual(session.phase, .brewing)
        pass(1.5, session)
        XCTAssertEqual(session.phase, .finished)
        XCTAssertEqual(session.elapsed, 19.5, accuracy: 0.1)
    }

    func testALostConnectionKeepsRecordingWhileTheCupFills() throws {
        let (session, feed) = try shotWithReadings(startedAgo: 48)
        feed(0, now.addingTimeInterval(-47))
        machine.onConnectionLost?(now.addingTimeInterval(-35))
        feed(20, now.addingTimeInterval(-1))
        pass(1, session)
        XCTAssertEqual(session.phase, .brewing)
        XCTAssertEqual(session.elapsed, 49, accuracy: 0.1)
    }

    /// The pump stopped while nobody could tell: the machine is back and idle.
    func testAMachineThatComesBackIdleEndsTheShot() throws {
        let session = try runningShot(startedAgo: 30)
        machine.onConnectionLost?(now.addingTimeInterval(-5))
        machine.kind = .demo
        pass(3.5, session)
        XCTAssertEqual(session.phase, .finished)
        XCTAssertEqual(session.elapsed, 25, accuracy: 0.1)
    }

    /// The scale only ever showed the cup: that isn't the yield.
    func testTheCupIsNotSavedAsTheYield() throws {
        let scale = ScaleManager()
        scale.isDemo = true
        let recipe = try XCTUnwrap(RecipeLibrary.presets.first { $0.method.isEspresso })
        let session = BrewSession(recipe: recipe, scale: scale, machine: machine, clock: { [unowned self] in self.now })
        session.activate()
        addTeardownBlock { session.deactivate() }
        session.ready()
        scale.onWeight?(182, now)
        machine.onShot?(true, now)
        scale.onWeight?(182, now)
        session.finish()
        XCTAssertFalse(session.usesScale)
        XCTAssertEqual(session.finalWeight, recipe.water)
    }

    /// Without a machine nobody says when the pump stops, and a cup that is gone never settles.
    func testACupTakenAwayAfterStopNowEndsTheShot() throws {
        let start = now.addingTimeInterval(-26)
        let (session, feed) = try shotWithReadings(startedAgo: 26)
        for t in stride(from: 0.0, through: 25, by: 0.1) { feed(min(t * 1.5, 36), start.addingTimeInterval(t)) }
        XCTAssertTrue(session.stopRequested || session.phase == .finished)
        feed(-182, now)
        pass(0.3, session)
        XCTAssertEqual(session.phase, .finished)
        XCTAssertEqual(session.finalWeight, 36, accuracy: 1)
    }

    func testDiscardingARunningShotStopsThePump() throws {
        machine.kind = .demo
        let session = try runningShot(startedAgo: 5)
        machine.startShot()
        // The demo machine starts its shot 2.5 s after "Ready".
        now.addTimeInterval(3)
        waitUntil { machine.status.isPullingShot }
        XCTAssertTrue(machine.status.isPullingShot)
        session.discard()
        waitUntil { !machine.status.isPullingShot }
        XCTAssertFalse(machine.status.isPullingShot)
    }

    /// Switched off half way: the scale keeps sending, but nothing happens in the cup any more.
    func testAMachineThatStaysAwayEndsTheShotOnceTheCupStopsFilling() throws {
        let start = now.addingTimeInterval(-55)
        let (session, feed) = try shotWithReadings(startedAgo: 55)
        for t in stride(from: 0.0, through: 20, by: 0.1) { feed(t, start.addingTimeInterval(t)) }
        machine.onConnectionLost?(start.addingTimeInterval(20))
        for t in stride(from: 20.1, through: 54, by: 0.1) { feed(20, start.addingTimeInterval(t)) }
        pass(0.5, session)
        XCTAssertEqual(session.phase, .finished)
        XCTAssertEqual(session.elapsed, 20, accuracy: 0.1)
    }

    func testADiscardedShotIsNeverFinished() throws {
        let session = try runningShot(startedAgo: 5)
        machine.onShot?(false, now)
        session.discard()
        pass(3.5, session)
        XCTAssertEqual(finishes, 0)
    }

    /// The screen that closes only calls `deactivate()`.
    func testAClosedShotIsNeverFinished() throws {
        let session = try runningShot(startedAgo: 5)
        machine.onShot?(false, now)
        session.deactivate()
        pass(3.5, session)
        XCTAssertEqual(finishes, 0)
        XCTAssertNil(session.onAutoFinish)
    }

    func testBackToPreparationCancelsThePendingFinish() throws {
        let session = try runningShot(startedAgo: 5)
        machine.onShot?(false, now)
        session.undoStart()
        session.ready()
        session.startManually()
        pass(3.5, session)
        XCTAssertEqual(session.phase, .brewing)
        XCTAssertEqual(finishes, 0)
    }
}
