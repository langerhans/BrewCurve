import Foundation
import Observation
import UIKit

/// Drives a live brew: auto-start on first pour, step timing, buffered target pings, countdowns and recording.
@Observable
final class BrewSession {
    enum Phase: Equatable {
        /// Rinsing the paper (optional, pour-over only, first step).
        case rinsing
        /// Weighing the beans on the tared scale (optional, before the brewer goes on).
        case dosing
        /// Waiting for the user to put the brewer on the scale and press Ready.
        case preparing
        /// Tared. Waiting for the first pour (scale) or a manual start.
        case armed
        case brewing
        case finished
    }

    /// The recipe as planned (scaled to the dose chosen on the Brew tab).
    let plannedRecipe: Recipe
    /// The recipe brewed: the planned one, or scaled to the weighed dose when that is at least 0.5 g off.
    private(set) var recipe: Recipe
    /// Whether live weight from a scale is used. Decided when Ready is pressed.
    private(set) var usesScale: Bool
    private(set) var phase: Phase = .preparing
    private(set) var elapsed: TimeInterval = 0
    private(set) var weight: Double = 0
    private(set) var flowRate: Double = 0
    private(set) var samples: [WeightSample] = []
    /// What the live charts show, see `ChartFrame`.
    private(set) var chart = ChartFrame()
    private(set) var maxWeight: Double = 0
    private(set) var targetPinged: Set<Int> = []
    private(set) var startPinged: Set<Int> = []
    private(set) var zeroConfirmed = false
    /// Briefly set after a cue so the UI can flash.
    private(set) var flash: BrewCue?
    /// Espresso: pressure, temperature and flow recorded from the machine during the shot.
    private(set) var machineSamples: [MachineSample] = []
    /// The bean dose read from the scale when the beans were weighed, nil when they weren't.
    private(set) var weighedDose: Double?
    /// The last settled reading while weighing; "Ready" keeps it even after the cup is lifted off.
    private(set) var settledDose: Double?

    // Espresso shot (see `ShotMonitor`)
    /// Seconds into the shot of the first gram in the cup.
    var firstDropsTime: TimeInterval? { shotMonitor?.firstDropsTime }
    /// Grams in the cup per gram of coffee so far.
    var liveRatio: Double? { shotMonitor?.liveRatio }
    private(set) var peakPressure: Double = 0
    private(set) var currentPressure: Double?
    private(set) var currentTemperature: Double?
    /// The yield is (almost) reached but the app can't stop the machine: the shot screen says "Stop now".
    private(set) var stopRequested = false
    /// GaggiMate's targets when the shot started; they win over the recipe's (the machine's settings are right).
    private(set) var machineTargetTemperature: Double?
    private(set) var machineTargetPressure: Double?
    private var shotMonitor: ShotMonitor?

    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let quiet: Bool
    @ObservationIgnored private let scale: ScaleManager
    @ObservationIgnored private let sound: SoundPlayer?
    @ObservationIgnored private let voice: VoicePrompter?
    @ObservationIgnored private var previewed: Set<Int> = []
    @ObservationIgnored private let machine: MachineManager
    @ObservationIgnored private let monitor: PressureMonitor
    /// The weight comes from the scale connected to the espresso machine instead of BrewCurve's own scale connection.
    @ObservationIgnored private var weighsViaMachine = false
    @ObservationIgnored private var lastMachineSampleT: Double = -1
    @ObservationIgnored private var startDate: Date?
    @ObservationIgnored private var armDate: Date?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var recent: [(date: Date, grams: Double)] = []
    @ObservationIgnored private var lastSampleT: Double = -1
    @ObservationIgnored private var retareSent = false
    @ObservationIgnored private var finishPinged = false
    @ObservationIgnored private var dosePinged = false
    @ObservationIgnored private var prepared = false
    @ObservationIgnored private var lastTickSecond: Int?
    @ObservationIgnored private let pourIndices: [Int]
    @ObservationIgnored private let liveActivity: BrewLiveActivity?
    /// The brewer to take, for the Live Activity.
    @ObservationIgnored private let brewerName: String?
    @ObservationIgnored private let brewerShape: BrewerShape
    /// The milk is weighed before the shot, on its own screen.
    @ObservationIgnored private var milkComesFirst = false

    /// `quiet`: for tests, which call `tick()` themselves. No timer, sound, voice, haptics or Live Activity.
    init(recipe: Recipe, brewerName: String? = nil, brewerShape: BrewerShape? = nil, scale: ScaleManager = .shared,
         sound: SoundPlayer = .shared, machine: MachineManager = .shared, monitor: PressureMonitor = .shared,
         clock: @escaping () -> Date = { Date() }, quiet: Bool = false) {
        self.clock = clock
        self.quiet = quiet
        self.voice = quiet ? nil : VoicePrompter.shared
        self.liveActivity = quiet ? nil : BrewLiveActivity()
        self.plannedRecipe = recipe
        self.brewerName = brewerName
        self.brewerShape = brewerShape ?? recipe.method.shape
        self.recipe = recipe
        self.scale = scale
        self.sound = quiet ? nil : sound
        self.machine = machine
        self.monitor = monitor
        self.usesScale = scale.isReady || (recipe.method.isEspresso && machine.isConnected && machine.status.hasWeight)
        self.pourIndices = recipe.steps.indices.filter { recipe.steps[$0].kind.isPour && recipe.steps[$0].target != nil }
    }

    /// The curves and the time for the live charts. Drawing them is by far the most expensive part of the screen, and
    /// a fifth of a second is about a point on it: so they follow at that pace, not at that of the timer and the scale.
    struct ChartFrame {
        static let interval: TimeInterval = 0.2
        var samples: [WeightSample] = []
        var machineSamples: [MachineSample] = []
        var time: TimeInterval = 0
    }

    /// `time`: the recording goes on for the last drops after `elapsed` stopped.
    private func refreshChart(time: TimeInterval? = nil) {
        chart = ChartFrame(samples: samples, machineSamples: machineSamples, time: time ?? elapsed)
    }

    // MARK: Lifecycle

    func activate() {
        sound?.prepare()
        scale.onWeight = { [weak self] grams, date in
            guard self?.weighsViaMachine == false else { return }
            self?.ingest(grams, at: date)
        }
        if isEspresso {
            machine.onShot = { [weak self] started, date in self?.machineShot(started: started, at: date) }
            machine.onConnectionLost = { [weak self] date in self?.machineLost(at: date) }
            machine.onReading = { [weak self] status, date in self?.machineReading(status, at: date) }
            monitor.onPressure = { [weak self] bar, date in self?.monitorReading(bar, at: date) }
        }
        if !quiet {
            let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
        if AppSettings.keepAwake { UIApplication.shared.isIdleTimerDisabled = true }
        // Only once per brew, so the view appearing again doesn't ask again.
        if !prepared {
            prepared = true
            if AppSettings.rinsePaper && !isEspresso {
                phase = .rinsing
            } else if AppSettings.weighBeansFirst {
                weighBeans()
            }
        }
        milkComesFirst = false
        if phase != .finished { showLiveActivity() }
    }

    /// "Weigh the milk: Before the shot": the Live Activity starts with that step, before `activate()`.
    func waitForMilk() {
        milkComesFirst = true
        showLiveActivity()
    }

    /// The brew is thrown away: nothing may finish (and save) it any more, also not while the screen still closes.
    /// The machine's pump stops too.
    func discard() {
        if phase == .brewing && followsMachine && machine.status.isPullingShot { machine.stopShot() }
        onAutoFinish = nil
        cancelPendingFinish()
        timer?.invalidate()
        timer = nil
    }

    func deactivate() {
        timer?.invalidate()
        timer = nil
        // Holds the view, which holds this session.
        onAutoFinish = nil
        scale.onWeight = nil
        if isEspresso {
            machine.onShot = nil
            machine.onConnectionLost = nil
            machine.onReading = nil
            machine.cancelShot()
            monitor.onPressure = nil
            monitor.shotFinished()
        }
        if phase == .dosing { scale.dosingFinished() }
        // Brew discarded mid-way: stop the scale timer / demo simulation too.
        if usesScale && !weighsViaMachine && (phase == .armed || phase == .brewing) { scale.brewFinished() }
        liveActivity?.end(nil)
        voice?.stop()
        sound?.stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    // MARK: Before the pour

    /// Rinsing, weighing the beans or setting up: time and flow don't mean anything yet.
    var isPreparing: Bool { phase == .rinsing || phase == .dosing || phase == .preparing }

    /// A scale is used, or would be with "Ready" pressed now (it may connect while the paper is being rinsed).
    var hasScale: Bool {
        isPreparing ? scale.isReady || (isEspresso && machine.isConnected && machine.status.hasWeight) : usesScale
    }

    /// What to do now, until the first pour.
    var prepareTitle: String {
        switch phase {
        case .rinsing:
            return tr("Rinse the paper")
        case .dosing:
            return tr(isEspresso ? "Weigh the beans" : "Pour in the beans")
        case .preparing:
            if isEspresso { return tr("Lock in the portafilter, cup on the scale") }
            return tr(hasScale ? "Put it on the scale" : "Add the coffee")
        case .armed, .brewing, .finished:
            if isEspresso { return tr(followsMachine ? "Start the shot" : "Ready for the shot") }
            return tr(usesScale ? "Start pouring" : "Ready when you are")
        }
    }

    /// The stations up to the pour, each in a word or two.
    var stages: [String] {
        let beans = phase == .dosing || (phase == .rinsing && AppSettings.weighBeansFirst && scale.isReady)
        let rinse = AppSettings.rinsePaper && !isEspresso ? [tr("Rinse")] : []
        return rinse + [tr(beans ? "Beans" : "Set up"), tr(isEspresso ? "Shot" : "Pour")]
    }

    /// Which of the `stages` is on.
    var stage: Int {
        if phase == .rinsing { return 0 }
        return isPreparing ? stages.count - 2 : stages.count - 1
    }

    // MARK: Rinsing the paper

    /// The beans on the scale while rinsing, against the plan: what the scale shows, or the dose already weighed once
    /// they are off it again. Nil without a scale, or with something on it that can't be the beans.
    var rinsingDose: Double? {
        guard phase == .rinsing, scale.isReady else { return nil }
        if BeanDosing.status(weight: weight, dose: plannedDose) != .empty,
           BeanDosing.couldBeBeans(weight: weight, dose: plannedDose) { return weight }
        if let settledDose { return settledDose }
        return BeanDosing.couldBeBeans(weight: weight, dose: plannedDose) ? max(weight, 0) : nil
    }

    /// Paper rinsed (or skipped): on to weighing the beans if that's switched on and they weren't weighed meanwhile.
    func rinseDone() {
        guard phase == .rinsing else { return }
        phase = .preparing
        tapHaptic()
        if let settledDose {
            // Close to the plan (see `BeanDosing.doseWhileRinsing`), so the recipe stays as it is.
            weighedDose = BeanDosing.acceptedDose(weight: settledDose, planned: plannedDose)
        } else if AppSettings.weighBeansFirst {
            weighBeans()
        }
    }

    // MARK: Weighing the beans

    /// The planned bean dose (the recipe is already scaled to it).
    var plannedDose: Double { plannedRecipe.dose }

    /// The dose to save with the brew.
    var dose: Double { weighedDose ?? plannedDose }

    /// Weighing the beans needs BrewCurve's own scale.
    var canWeighBeans: Bool { scale.isReady && (phase == .preparing || phase == .dosing) }

    var doseStatus: BeanDosing.Status { BeanDosing.status(weight: weight, dose: plannedDose) }

    /// Tare the scale and weigh the beans against the planned dose.
    func weighBeans() {
        guard scale.isReady, phase == .preparing else { return }
        phase = .dosing
        dosePinged = false
        settledDose = nil
        scale.prepareForDosing(dose: plannedDose)
        tapHaptic()
    }

    /// The scale shows a weight that can be zeroed: while rinsing, preparing, weighing the beans and waiting for the
    /// pour. Not while brewing: zeroing then would put a drop into the recorded curve.
    var canTare: Bool {
        switch phase {
        case .rinsing, .preparing, .dosing: return scale.isReady
        case .armed: return usesScale
        case .brewing, .finished: return false
        }
    }

    /// Zeroes the scale (a cup put on it, the brewer, the portafilter). Where the pour is awaited the timer waits for
    /// the scale to show about 0 g again, so the weight from before the tare can't start it.
    func tare() {
        guard canTare else { return }
        switch phase {
        case .dosing:
            tareDose()
        case .armed:
            if weighsViaMachine { machine.tareScale() } else { scale.tare() }
            armDate = clock()
            zeroConfirmed = false
            retareSent = false
            recent.removeAll()
            tapHaptic()
        case .rinsing:
            // Zeroed with the weighed thing still on the scale: it was the cup. Zeroing the brewer keeps the dose.
            if let settledDose, abs(weight - settledDose) < BeanDosing.rescaleThreshold {
                self.settledDose = nil
                dosePinged = false
            }
            recent.removeAll()
            scale.tare()
            tapHaptic()
        default:
            scale.tare()
            tapHaptic()
        }
    }

    /// Tare while weighing (e.g. after putting the cup on the scale).
    func tareDose() {
        guard phase == .dosing else { return }
        scale.tare()
        settledDose = nil
        dosePinged = false
        recent.removeAll()
        tapHaptic()
    }

    /// Ends weighing: keeps the settled (or current) reading as the dose and scales the recipe to it when it is
    /// at least 0.5 g off the plan. Nothing weighed: the plan stays.
    private func finishDosing() {
        guard phase == .dosing else { return }
        let reading = settledDose ?? (BeanDosing.status(weight: weight, dose: plannedDose) == .empty ? nil : weight)
        if let reading {
            let dose = BeanDosing.acceptedDose(weight: reading, planned: plannedDose)
            weighedDose = dose
            recipe = BeanDosing.recipe(plannedRecipe, forDose: dose)
        }
        scale.dosingFinished()
        phase = .preparing
    }

    /// Optional: brew with the planned dose without weighing.
    func skipDosing() {
        guard phase == .dosing else { return }
        scale.dosingFinished()
        phase = .preparing
    }

    /// "Ready": tare the scale and wait for the first pour. While weighing it keeps the weighed dose first.
    func ready() {
        finishDosing()
        weighsViaMachine = !scale.isReady && isEspresso && machine.isConnected && machine.status.hasWeight
        usesScale = scale.isReady || weighsViaMachine
        phase = .armed
        armDate = clock()
        zeroConfirmed = false
        retareSent = false
        recent.removeAll()
        if weighsViaMachine {
            machine.tareScale()
        } else if usesScale {
            scale.prepareForBrew(recipe: recipe)
        }
        if followsMachine { machine.prepareForShot(recipe: recipe) }
        if isEspresso { monitor.prepareForShot(recipe: recipe) }
        tapHaptic()
    }

    /// "Back" while waiting for the pour: one screen back to Ready (tare, put the brewer on) so the beans can be
    /// weighed again. A dose weighed before is dropped (the plan stays) and weighing starts again.
    func stepBack() {
        guard phase == .armed else { return }
        scale.dosingFinished()
        // The demo machine would pull its planned shot while the beans are weighed.
        if isEspresso { machine.cancelShot() }
        phase = .preparing
        zeroConfirmed = false
        retareSent = false
        recent.removeAll()
        let hadWeighed = weighedDose != nil
        weighedDose = nil
        recipe = plannedRecipe
        tapHaptic()
        if hadWeighed { weighBeans() }
    }

    /// The first seconds of a brew: the live screen offers "Back", in case it was started by accident.
    private(set) var justStarted = false
    static let justStartedSeconds: TimeInterval = 15

    /// Started by accident (a tap, a bumped scale): back to Ready without closing the brew. The timer and everything
    /// recorded are dropped; the weighed dose, the recipe scaled to it and the gear stay.
    func undoStart() {
        guard phase == .brewing else { return }
        if usesScale && !weighsViaMachine { scale.brewFinished() }
        if isEspresso {
            if followsMachine && machine.status.isPullingShot { machine.stopShot() }
            machine.cancelShot()
            monitor.shotFinished()
        }
        voice?.stop()
        phase = .preparing
        startDate = nil
        elapsed = 0
        justStarted = false
        samples = []
        machineSamples = []
        refreshChart()
        maxWeight = 0
        targetPinged = []
        startPinged = []
        previewed = []
        finishPinged = false
        lastTickSecond = nil
        flash = nil
        shotMonitor = nil
        stopRequested = false
        cancelPendingFinish()
        focusLatch = PressureFocusLatch()
        zeroConfirmed = false
        retareSent = false
        recent.removeAll()
        tapHaptic()
        showLiveActivity()
    }

    // MARK: Espresso machine

    var isEspresso: Bool { recipe.method.isEspresso }

    /// Espresso with a connected machine: the shot timer starts and stops with the machine's pump.
    var followsMachine: Bool { isEspresso && machine.isConnected }

    /// The machine reports the pump live (GaggiMate, DE1). La Marzocco's cloud reports it seconds late, so there the
    /// scale or pressure sensor may start the timer too.
    private var machineStartsShot: Bool { followsMachine && machine.kind.capabilities.contains(.startStop) }

    /// Espresso with live pressure, from the machine or (for machines BrewCurve can't connect to) the BOOKOO Espresso Monitor.
    var hasPressure: Bool { isEspresso && (usesSensor || (machine.isConnected && machine.status.hasPressure != false)) }

    /// The BOOKOO Espresso Monitor gives the pressure: only when the machine doesn't measure it itself.
    private var usesSensor: Bool { monitor.isReady && !machine.readsPressure }

    /// The pressure comes from the sensor (set by hand on the machine), not from the machine itself.
    var pressureFromSensor: Bool { usesSensor }

    /// The live screen is about the pressure (big number, big graph): Settings → Pressure view. Fixed once the shot runs.
    var pressureFocus: Bool { focusLatch.value(live: livePressureFocus) }

    private var livePressureFocus: Bool {
        isEspresso && PressureFocus.isActive(mode: .current, sensorIsSource: usesSensor, hasPressure: hasPressure)
    }

    private var focusLatch = PressureFocusLatch()

    private func machineShot(started: Bool, at date: Date) {
        if started {
            switch phase {
            case .rinsing, .dosing, .preparing:
                ready()
                begin(at: date)
            case .armed:
                begin(at: date)
            case .brewing:
                // Running on after a pause or a lost connection.
                cancelPendingFinish()
            case .finished:
                break
            }
        } else if phase == .brewing {
            pumpStopped(at: date)
        }
    }

    /// When the machine stopped the pump: the shot's time, although the brew only finishes at `finishAt` (see `tick`).
    @ObservationIgnored private var pumpStoppedAt: Date?
    @ObservationIgnored private var finishAt: Date?
    /// When the connection to the machine was lost during the shot.
    @ObservationIgnored private var machineLostAt: Date?
    /// The weight in the cup and when it last changed: a scale nothing happens on keeps sending too.
    @ObservationIgnored private var changedWeight = 0.0
    @ObservationIgnored private var weightChangedAt = Date.distantPast
    /// The cup has settled at the yield while the machine still reported the shot.
    @ObservationIgnored private var cupSettled = false

    /// The pump stopped: so long the last drops still count for the weight, not for the time.
    static let lastDropsWait: TimeInterval = 3
    /// A shot whose machine is gone ends after this long without a change in the cup.
    static let machineLostWait: TimeInterval = 30
    /// After "Stop now", a cup that doesn't change for this long is done, even far from the yield.
    static let stopNowWait: TimeInterval = 5

    /// The shot's time ends with the pump. Give the last drops a few seconds, then finish.
    private func pumpStopped(at date: Date, wait: TimeInterval = lastDropsWait) {
        pumpStoppedAt = date
        finishAt = clock().addingTimeInterval(wait)
        machineLostAt = nil
    }

    /// A lost connection says nothing about the pump: keep recording. See `checkMachineLost`.
    private func machineLost(at date: Date) {
        guard phase == .brewing else { return }
        if cupSettled { pumpStopped(at: date) } else { machineLostAt = date }
    }

    /// After a lost connection the settled cup or the user ends the shot (see `checkShot`). Otherwise it is over when
    /// the machine comes back idle, or when nothing has happened for `machineLostWait`: no machine, and no change in the cup.
    private func checkMachineLost(now: Date) {
        guard let lost = machineLostAt else { return }
        if machine.isConnected && !machine.status.isBrewing {
            pumpStopped(at: max(lost, cupFilledAt ?? lost))
        } else if now.timeIntervalSince(max(lost, weightChangedAt)) >= Self.machineLostWait {
            pumpStopped(at: max(lost, cupFilledAt ?? lost), wait: 0)
        }
    }

    /// After "Stop now" the settled cup ends the shot (see `checkShot`). One that was taken away, or that stays short of the
    /// yield, never settles near it: the shot is over then too.
    private func checkStoppedByHand(now: Date) {
        guard stopRequested, !machineStartsShot, pumpStoppedAt == nil, machineLostAt == nil else { return }
        if weight < maxWeight / 2 || now.timeIntervalSince(weightChangedAt) >= Self.stopNowWait {
            pumpStopped(at: cupFilledAt ?? now, wait: 0)
        }
    }

    /// When the last gram fell into the cup, nil without a scale. Taking the cup away afterwards doesn't count.
    private var cupFilledAt: Date? {
        guard usesScale, zeroConfirmed, let startDate else { return nil }
        let filled = finalWeight - 1
        return WeightCleanup.despiked(samples).first { $0.w >= filled }.map { startDate.addingTimeInterval($0.t) }
    }

    private func cancelPendingFinish() {
        pumpStoppedAt = nil
        finishAt = nil
        machineLostAt = nil
    }

    /// The time of the brew: up to now, or until the machine's pump stopped.
    private func shotSeconds(from start: Date, now: Date) -> TimeInterval {
        max((pumpStoppedAt ?? now).timeIntervalSince(start), 0)
    }

    private func machineReading(_ status: MachineStatus, at date: Date) {
        if let temperature = status.temperature, temperature.isFinite { currentTemperature = temperature }
        if weighsViaMachine, let grams = status.weight { ingest(grams, at: date) }
        // A machine without its own pressure reading leaves the curve to the pressure sensor.
        guard !usesSensor else { return }
        recordPressure(status.pressure ?? 0, temperature: status.temperature, flow: status.flow, at: date)
    }

    private func monitorReading(_ bar: Double, at date: Date) {
        // A machine that measures the pressure itself (GaggiMate) is the source; the sensor isn't needed then.
        guard usesSensor else { return }
        // Without a machine connection, rising pressure means the pump started: start the shot timer.
        if phase == .armed && !machineStartsShot && bar >= 1 { begin(at: date) }
        let status = machine.isConnected ? machine.status : nil
        recordPressure(bar, temperature: status?.temperature, flow: status?.flow, at: date)
    }

    private func recordPressure(_ bar: Double, temperature: Double?, flow: Double?, at date: Date) {
        guard phase == .brewing, let startDate else { return }
        if bar.isFinite {
            currentPressure = bar
            peakPressure = max(peakPressure, bar)
        }
        // The analysis takes the end of the curve for the end of the shot: 0 bar after it would look like channeling.
        guard pumpStoppedAt == nil, machineSamples.count < Self.maxSamples else { return }
        let t = date.timeIntervalSince(startDate)
        guard t - lastMachineSampleT >= 0.2 else { return }
        lastMachineSampleT = t
        machineSamples.append(MachineSample(t: (t * 100).rounded() / 100,
                                            p: (bar * 100).rounded() / 100,
                                            c: temperature.map { ($0 * 10).rounded() / 10 },
                                            f: flow.map { ($0 * 100).rounded() / 100 }))
    }

    func startManually() {
        begin(at: clock())
    }

    func finish() {
        guard phase == .brewing, let startDate else { return }
        let now = clock()
        let running = now.timeIntervalSince(startDate)
        // Nobody heard the pump stop: the cup knows best how long the shot was.
        if let lost = machineLostAt { pumpStoppedAt = cupFilledAt.map { max(lost, $0) } }
        elapsed = shotSeconds(from: startDate, now: now)
        cancelPendingFinish()
        phase = .finished
        if usesScale {
            if !weighsViaMachine { scale.brewFinished() }
            // Never at zero: all it showed was the cup, so the brew counts as one without a scale.
            if zeroConfirmed { appendSample(t: running, grams: weight, force: true) } else { usesScale = false }
        }
        refreshChart(time: running)
        learnStopLag()
        // Ending the session by hand also stops the pump if the machine is still pulling the shot.
        if followsMachine && machine.status.isPullingShot { machine.stopShot() }
        timer?.invalidate()
        timer = nil
        liveActivity?.end(liveActivityState(), keepFor: 120)
        // Let the app suspend in the background again (the audio engine keeps it awake while brewing).
        sound?.stop()
        tapHaptic()
    }

    /// Water poured (or the shot's yield): the weight the scale stayed on longest at the end, so neither a spike
    /// nor lifting the dripper afterwards distorts it (see `WeightCleanup.settledFinalWeight`).
    var finalWeight: Double {
        guard usesScale else { return recipe.water }
        return WeightCleanup.settledFinalWeight(samples) ?? maxWeight
    }

    // MARK: Derived state for the UI

    var currentStepIndex: Int? {
        recipe.steps.lastIndex(where: { $0.time <= elapsed })
    }

    var nextStepIndex: Int? {
        recipe.steps.firstIndex(where: { $0.time > elapsed })
    }

    /// Seconds until the next step starts.
    var timeToNextStep: TimeInterval? {
        guard phase == .brewing, let next = nextStepIndex else { return nil }
        return recipe.steps[next].time - elapsed
    }

    /// Progress (0…1) of the countdown ring toward the next step or the target time.
    var countdownProgress: Double {
        guard phase == .brewing else { return 0 }
        let previousTime = currentStepIndex.map { recipe.steps[$0].time } ?? 0
        let nextTime = nextStepIndex.map { recipe.steps[$0].time } ?? recipe.targetTime
        let span = max(nextTime - previousTime, 1)
        return min(max((elapsed - previousTime) / span, 0), 1)
    }

    /// The pour the user should be doing right now (allows starting up to 3 s early).
    var activePourIndex: Int? {
        guard !pourIndices.isEmpty else { return nil }
        let t = phase == .brewing ? elapsed : 0
        var active = pourIndices.last(where: { recipe.steps[$0].time <= t })
        if let next = pourIndices.first(where: { recipe.steps[$0].time > t }),
           recipe.steps[next].time - t <= 3,
           active.map({ targetPinged.contains($0) }) ?? true {
            active = next
        }
        return active ?? pourIndices.first
    }

    var activeTarget: Double? {
        activePourIndex.flatMap { recipe.steps[$0].target }
    }

    /// The previous cumulative target, used to show progress within the current pour.
    var activePourBase: Double {
        guard let active = activePourIndex, let position = pourIndices.firstIndex(of: active), position > 0 else { return 0 }
        return recipe.steps[pourIndices[position - 1]].target ?? 0
    }

    /// Grams over the active target (positive = overpour) once beyond a small tolerance.
    var overpour: Double? {
        guard usesScale, let target = activeTarget else { return nil }
        let over = weight - target
        return over > max(2, target * 0.02) ? over : nil
    }

    /// The current ping buffer in grams.
    var pingLead: Double {
        switch AppSettings.pingLeadMode {
        case .fixed:
            return max(AppSettings.pingLeadGrams, 0)
        case .auto:
            // Water in the air + scale latency + human reaction time ≈ flow × reaction time.
            let lead = max(flowRate, 0) * AppSettings.reactionTime + 1.0
            return min(max(lead, 1.5), 10)
        }
    }

    var isPastTargetTime: Bool { elapsed >= recipe.targetTime }

    // MARK: Engine

    /// Hard limits so a forgotten brew or a misbehaving device can't grow memory without bound.
    static let maxRecentReadings = 120
    static let maxSamples = Int(InputLimits.maxBrewSeconds * 10) + 10
    /// A shot that started before the scale was zeroed: tare again after this long without a zero reading.
    static let shotTareWait: TimeInterval = 2

    private func ingest(_ grams: Double, at date: Date) {
        guard grams.isFinite else { return }
        weight = grams
        recent.append((date, grams))
        recent.removeAll { date.timeIntervalSince($0.date) > 3 }
        if recent.count > Self.maxRecentReadings { recent.removeFirst(recent.count - Self.maxRecentReadings) }
        flowRate = Self.slope(of: recent, window: 1.2, now: date)

        switch phase {
        case .rinsing:
            let now = date.timeIntervalSinceReferenceDate
            guard scale.isReady, let settled = BeanDosing.stableWeight(
                recent.map { ($0.date.timeIntervalSinceReferenceDate, $0.grams) }, now: now) else { return }
            settledDose = BeanDosing.doseWhileRinsing(settled: settled, planned: plannedDose, previous: settledDose)
            // Only once it has settled: rinse water runs past the dose without a ping.
            if !dosePinged && BeanDosing.status(weight: settled, dose: plannedDose) == .onTarget {
                dosePinged = true
                sound?.cue(.target)
            }
        case .armed:
            guard usesScale else { return }
            // The pump starts the shot, so any weight before it is a cup put on after Ready.
            if machineStartsShot && zeroConfirmed && grams >= 1 {
                zeroConfirmed = false
                retareSent = false
                armDate = date
            }
            guard let armDate else { return }
            if !zeroConfirmed {
                if abs(grams) < 1.0 && date.timeIntervalSince(armDate) > 0.25 {
                    zeroConfirmed = true
                } else if date.timeIntervalSince(armDate) > 3, !retareSent {
                    if weighsViaMachine { machine.tareScale() } else { scale.tare() }
                    retareSent = true
                }
            } else if grams >= AppSettings.autoStartThreshold && !machineStartsShot {
                // Backdate the start to when the weight first left zero.
                var onset = date
                for reading in recent.reversed() {
                    if reading.grams > 0.3 { onset = reading.date } else { break }
                }
                begin(at: onset)
            }
        case .dosing:
            let now = date.timeIntervalSinceReferenceDate
            if let settled = BeanDosing.stableWeight(recent.map { ($0.date.timeIntervalSinceReferenceDate, $0.grams) }, now: now) {
                settledDose = settled
            }
            // One ping when the dose is reached, so you can stop adding beans without staring at the number.
            if !dosePinged && doseStatus == .onTarget {
                dosePinged = true
                sound?.cue(.target)
            }
        case .brewing:
            guard let startDate else { return }
            // The shot started before the tare reached the scale ("Start shot" right after Ready, or the machine
            // started first): until the scale reads zero its weight is the cup, not the shot, and would stop the
            // machine at once. Wait for the zero; tare once more if it doesn't come.
            if usesScale && !zeroConfirmed {
                if abs(grams) < 1.0 {
                    zeroConfirmed = true
                } else {
                    if date.timeIntervalSince(startDate) > Self.shotTareWait, !retareSent {
                        if weighsViaMachine { machine.tareScale() } else { scale.tare() }
                        retareSent = true
                    }
                    return
                }
            }
            maxWeight = max(maxWeight, grams)
            if abs(grams - changedWeight) >= 0.5 {
                changedWeight = grams
                weightChangedAt = date
            }
            appendSample(t: date.timeIntervalSince(startDate), grams: grams, force: false)
            checkShot(grams: grams, at: date.timeIntervalSince(startDate))
            // Auto stop cues the yield itself; without it the recipe's yield ping stays.
            if !(shotMonitor.map { $0.autoStop && $0.yield > 0 } ?? false) { checkTargetPing() }
        default:
            break
        }
    }

    private func begin(at date: Date) {
        startDate = date
        elapsed = max(clock().timeIntervalSince(date), 0)
        phase = .brewing
        justStarted = true
        samples = [WeightSample(t: 0, w: 0)]
        lastSampleT = 0
        if usesScale && !weighsViaMachine { scale.brewStarted() }
        machineSamples = []
        lastMachineSampleT = -1
        refreshChart()
        if isEspresso {
            // Measured by a scale: the monitor stops at the yield and ends the shot once the cup has settled.
            shotMonitor = usesScale ? ShotMonitor(yield: recipe.water, dose: dose, stopLag: stopLag,
                                                  autoStop: AppSettings.autoStopShot) : nil
            peakPressure = 0
            currentPressure = nil
            stopRequested = false
            cancelPendingFinish()
            cupSettled = false
            if !zeroConfirmed { retareSent = false }
            changedWeight = 0
            weightChangedAt = .distantPast
            focusLatch.latch(livePressureFocus)
            if machine.isConnected {
                machineTargetTemperature = machine.status.targetTemperature
                machineTargetPressure = machine.status.targetPressure
            }
        }
        // The first step at 0:00 is silent; just mark it as started.
        for (index, step) in recipe.steps.enumerated() where step.time <= 0 {
            startPinged.insert(index)
        }
        // Espresso runs silently: the shot is over before announcements would help.
        if !isEspresso, let first = recipe.steps.first(where: { $0.time <= 0 }) {
            voice?.say(StepAnnouncement.text(for: first), delay: 0)
        }
        showLiveActivity()
    }

    private func tapHaptic() {
        if !quiet { Haptics.tap() }
    }

    private func showLiveActivity() {
        liveActivity?.show(recipe: recipe, brewerName: brewerName, brewerShape: brewerShape, state: liveActivityState())
    }

    /// Called when the shot is over, or when a brew runs past the maximum duration (e.g. the user walked away).
    @ObservationIgnored var onAutoFinish: (() -> Void)?

    /// Every 0.05 s, from the timer. Tests call it themselves and move `clock` instead of waiting.
    func tick() {
        guard phase == .brewing, let startDate else {
            if startDate == nil { liveActivity?.update(liveActivityState()) }
            return
        }
        let now = clock()
        let running = now.timeIntervalSince(startDate)
        checkMachineLost(now: now)
        checkStoppedByHand(now: now)
        elapsed = shotSeconds(from: startDate, now: now)
        if justStarted && elapsed >= Self.justStartedSeconds { justStarted = false }
        if running - chart.time >= ChartFrame.interval { refreshChart(time: running) }
        if running >= InputLimits.maxBrewSeconds || finishAt.map({ now >= $0 }) == true {
            finishAt = nil
            onAutoFinish?()
            return
        }
        checkStepStarts()
        checkStepPreview()
        checkCountdownTicks()
        checkFinishPing()
        liveActivity?.update(liveActivityState())
    }

    /// What the Lock Screen / Dynamic Island shows right now.
    func liveActivityState() -> BrewLiveActivity.State {
        guard let start = startDate else { return waitingState() }
        let finished = phase == .finished
        // Like the app: in the seconds before the next pour the scale already tracks its target, so show that pour.
        let upcoming = activePourIndex.flatMap { $0 > (currentStepIndex ?? -1) ? $0 : nil }
        let current = (upcoming ?? currentStepIndex).map { recipe.steps[$0] }
        var nextLabel: String?
        var nextDate: Date?
        if let next = nextStepIndex.map({ recipe.steps[$0] }) {
            nextLabel = next.headline
            nextDate = start.addingTimeInterval(next.time)
        } else if elapsed < recipe.targetTime {
            nextLabel = tr("Target time")
            nextDate = start.addingTimeInterval(recipe.targetTime)
        }
        return BrewLiveActivity.State(
            startDate: start,
            finishedAt: finished ? start.addingTimeInterval(elapsed) : nil,
            stepTitle: finished ? tr("Brew finished") : (current?.headline ?? tr("Brewing")),
            stepSymbol: finished ? "checkmark.circle.fill" : (current?.kind.symbol ?? "drop.fill"),
            nextLabel: finished ? nil : nextLabel,
            nextDate: finished ? nil : nextDate,
            // Whole grams: the Lock Screen doesn't need decimals, and it avoids updates for scale noise.
            weight: usesScale ? (finished ? finalWeight : max(weight, 0)).rounded() : nil,
            pourTarget: usesScale && !finished ? activeTarget : nil,
            pourBase: activePourBase,
            stepNumber: (upcoming ?? currentStepIndex).map { $0 + 1 } ?? 0,
            isUpcoming: !finished && upcoming != nil,
            stepDate: finished ? nil : currentStepIndex.map { start.addingTimeInterval(recipe.steps[$0].time) } ?? start,
            targetReached: usesScale && !finished && (activeTarget.map { weight >= $0 - pingLead } ?? false),
            over: finished ? nil : overpour?.rounded(),
            dose: dose
        )
    }

    /// Before the timer runs: what to do now, and the beans on the scale while they are weighed.
    private func waitingState() -> BrewLiveActivity.State {
        var state = BrewLiveActivity.State(stepTitle: prepareTitle, stepSymbol: "cup.and.saucer.fill", pourBase: 0)
        state.dose = dose
        state.nextLabel = "\(dose.grams1) : \(recipe.water.grams)"
        state.shortTitle = stages[stage]
        if milkComesFirst {
            state.stepTitle = tr("Weigh the milk")
            state.shortTitle = tr("Milk")
        } else if phase == .dosing {
            state.isDosing = true
            state.weight = (max(weight, 0) * 10).rounded() / 10
            state.pourTarget = plannedDose
            state.targetReached = doseStatus == .onTarget
            state.over = doseStatus == .over ? weight - plannedDose : nil
        } else if phase == .armed {
            state.nextLabel = recipe.steps.first?.headline
            // Until the tare has reached the scale it still shows the brewer.
            if usesScale && zeroConfirmed {
                state.weight = max(weight, 0).rounded()
                state.pourTarget = activeTarget
            }
        }
        return state
    }

    private func checkStepStarts() {
        for (index, step) in recipe.steps.enumerated() where step.time > 0 && step.time <= elapsed && !startPinged.contains(index) {
            startPinged.insert(index)
            // Don't replay cues that were missed (e.g. app was suspended)
            if elapsed - step.time < 2 {
                fire(.nextStep)
                if !isEspresso { voice?.say(StepAnnouncement.text(for: step)) }
            }
        }
    }

    /// "Next, pour to 250 grams." a few seconds ahead, when the previous step leaves time for it.
    private func checkStepPreview() {
        guard !isEspresso, AppSettings.voicePrompts, AppSettings.voicePreview, let next = nextStepIndex, !previewed.contains(next),
              let remaining = timeToNextStep, remaining <= StepAnnouncement.leadTime else { return }
        previewed.insert(next)
        let previousStart = currentStepIndex.map { recipe.steps[$0].time } ?? 0
        let gap = recipe.steps[next].time - previousStart
        if remaining > StepAnnouncement.leadTime - 1, gap >= StepAnnouncement.leadTime + 6 {
            voice?.say(StepAnnouncement.preview(for: recipe.steps[next]), delay: 0)
        }
    }

    /// 3-2-1 ticks before each step, or (by default) only before the valve has to be opened or closed.
    private func checkCountdownTicks() {
        guard !isEspresso, let next = nextStepIndex, let remaining = timeToNextStep else { return }
        let valve = AppSettings.valveCountdown && recipe.valveChange(at: next) != nil
        guard AppSettings.countdownTicks || valve else { return }
        let second = Int(remaining.rounded(.up))
        if (1...3).contains(second), second != lastTickSecond, remaining < Double(second) {
            lastTickSecond = second
            guard Double(second) - remaining < 0.2 else { return }
            // Valve ticks also buzz, so you notice them with the kettle in your hand.
            if valve { sound?.cue(.tick) } else { sound?.play(.tick) }
        }
    }

    private func checkFinishPing() {
        guard !isEspresso, !finishPinged, AppSettings.finishPing, elapsed >= recipe.targetTime else { return }
        finishPinged = true
        // Skip if a recipe step already chimes at this exact moment (e.g. "remove dripper")
        if recipe.steps.contains(where: { abs($0.time - recipe.targetTime) < 1.5 }) { return }
        if elapsed - recipe.targetTime < 2 {
            fire(.finish)
            voice?.say(StepAnnouncement.finished)
        }
    }

    private func checkTargetPing() {
        guard let index = activePourIndex, let target = recipe.steps[index].target, !targetPinged.contains(index) else { return }
        if weight >= target - pingLead {
            targetPinged.insert(index)
            // Espresso: without auto stop this is the moment to stop the shot by hand.
            fire(.target, sound: isEspresso)
        }
    }

    /// Tells the machine to stop at the yield. The status doesn't always name a profile's phases as a shot
    /// (e.g. "Prefill", "Fill"), so this doesn't wait for one; if the pump still runs a moment later, it asks again,
    /// and after that shows "Stop now".
    private func stopMachine() {
        machine.stopShot()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.phase == .brewing, self.machine.status.isPullingShot else { return }
            self.machine.stopShot()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, self.phase == .brewing, self.machine.status.isPullingShot else { return }
                self.stopRequested = true
            }
        }
    }

    /// Where the stop lead is learned: per machine and scale.
    private var stopLagKey: String { StopLagLearner.key(machine: machine.kind, scaleOnMachine: weighsViaMachine) }

    /// The stop lead for this shot: learned for this machine and scale, otherwise the setting.
    private var stopLag: Double {
        StopLagLearner.lag(for: stopLagKey, manual: AppSettings.shotStopLag, learning: AppSettings.shotStopLearn)
    }

    /// The lead the shot used and what it learned (nil when this shot didn't teach anything).
    private(set) var learnedStopLag: Double?

    /// Only shots the app stopped on the machine teach the lead: a stop by hand or by the machine has its own delay.
    private func learnStopLag() {
        guard AppSettings.shotStopLearn, appStopsShot, !stopRequested, let shot = shotMonitor, shot.stopped,
              let weightAtStop = shot.weightAtStop, let flowAtStop = shot.flowAtStop else { return }
        learnedStopLag = StopLagLearner.record(key: stopLagKey, start: shot.stopLag, weightAtStop: weightAtStop,
                                               flowAtStop: flowAtStop, finalWeight: finalWeight)
    }

    /// Whether BrewCurve stops the shot at the yield itself (scale on the app, machine it can control).
    var appStopsShot: Bool {
        isEspresso && followsMachine && machine.canControl && usesScale && !weighsViaMachine && AppSettings.autoStopShot
    }

    /// Espresso: stop just before the yield (the machine if the app controls it, else "Stop now"), finish when settled.
    private func checkShot(grams: Double, at t: TimeInterval) {
        guard var shot = shotMonitor else { return }
        let action = shot.ingest(grams: grams, flow: flowRate, at: t)
        shotMonitor = shot
        switch action {
        case .stop:
            // The scale is on the app, so the machine doesn't know the weight: the app stops it.
            if followsMachine && machine.canControl {
                stopMachine()
                fire(.target)
            } else {
                stopRequested = true
                // You stop the shot yourself: this one is worth a sound.
                fire(.target, sound: true)
            }
        case .finish:
            // With a machine that reports its pump live, the pump stopping ends the shot (see `machineShot`).
            // La Marzocco's cloud can miss or delay that, so there the settled cup ends it too.
            if machineStartsShot { cupSettled = true } else { onAutoFinish?() }
        case .none:
            break
        }
    }

    /// Flashes the card and plays the cue. Espresso stays silent (only the flash and a buzz) unless `sound` is set:
    /// steps, pings and drawdown cues belong to filter brewing.
    private func fire(_ cue: BrewCue, sound playsSound: Bool = false) {
        if isEspresso && !playsSound {
            if !quiet { Haptics.play(cue) }
        } else {
            sound?.cue(cue)
        }
        flash = cue
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            if self?.flash == cue { self?.flash = nil }
        }
    }

    private func appendSample(t: Double, grams: Double, force: Bool) {
        guard force || t - lastSampleT >= 0.1, samples.count < Self.maxSamples else { return }
        lastSampleT = t
        samples.append(WeightSample(t: (t * 100).rounded() / 100, w: (grams * 10).rounded() / 10))
    }

    /// Least-squares slope (g/s) over the last `window` seconds.
    static func slope(of readings: [(date: Date, grams: Double)], window: Double, now: Date) -> Double {
        let points = readings.filter { now.timeIntervalSince($0.date) <= window }
        guard points.count >= 3, let first = points.first else { return 0 }
        let xs = points.map { $0.date.timeIntervalSince(first.date) }
        let ys = points.map(\.grams)
        let n = Double(points.count)
        let meanX = xs.reduce(0, +) / n
        let meanY = ys.reduce(0, +) / n
        var numerator = 0.0, denominator = 0.0
        for (x, y) in zip(xs, ys) {
            numerator += (x - meanX) * (y - meanY)
            denominator += (x - meanX) * (x - meanX)
        }
        guard denominator > 0.0001 else { return 0 }
        return numerator / denominator
    }
}
