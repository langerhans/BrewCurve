package com.brewlog.app.brewing

import com.brewlog.app.analysis.WeightCleanup
import com.brewlog.app.domain.AppSettings
import com.brewlog.app.domain.InputLimits
import com.brewlog.app.domain.MachineSample
import com.brewlog.app.machine.MachineStatus
import com.brewlog.app.domain.PingLeadMode
import com.brewlog.app.domain.Recipe
import com.brewlog.app.domain.StepAnnouncement
import com.brewlog.app.domain.StopLagLearner
import com.brewlog.app.domain.WeightSample
import com.brewlog.app.domain.roundHalfAway
import com.brewlog.app.domain.valveChange
import com.brewlog.app.scale.ScaleCommands
import com.brewlog.app.scale.monotonicMillis
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.max

enum class BrewCue {
    /** Short, high, soft "ding" just before the pour target is reached. */
    TARGET,
    /** Gentle two-note chime: time for the next step. */
    NEXT_STEP,
    /** Calm three-note phrase: target brew time reached. */
    FINISH,
    /** Very soft tick for the 3-2-1 countdown. */
    TICK,
}

enum class BrewPhase {
    /** Optional paper rinse step before weighing / preparing (pour-over only). */
    RINSING,
    /** Weighing the beans on the tared scale (optional, before the brewer goes on). */
    DOSING,
    PREPARING, ARMED, BREWING, FINISHED,
}

/** Immutable snapshot of the live brew for the UI. */
data class BrewSnapshot(
    val phase: BrewPhase = BrewPhase.PREPARING,
    val usesScale: Boolean = false,
    val elapsed: Double = 0.0,
    val weight: Double = 0.0,
    val flowRate: Double = 0.0,
    /**
     * The curves and the time for the charts. Drawing them is by far the most expensive part of the live screen, and a
     * fifth of a second is about a point on it: so they follow at that pace ([BrewSession.CHART_INTERVAL]), not at that
     * of the timer and the scale. In between the lists are the same objects, so the charts aren't drawn again.
     */
    val samples: List<WeightSample> = emptyList(),
    val chartTime: Double = 0.0,
    val zeroConfirmed: Boolean = false,
    val currentStepIndex: Int? = null,
    val nextStepIndex: Int? = null,
    val timeToNextStep: Double? = null,
    val countdownProgress: Double = 0.0,
    val activeTarget: Double? = null,
    /** Index of the pour the scale is tracking; can be the next step shortly before it starts. */
    val activePourIndex: Int? = null,
    val activePourBase: Double = 0.0,
    val overpour: Double? = null,
    val pingLead: Double = 1.5,
    val flash: BrewCue? = null,
    /** The bean dose read from the scale, null when the beans weren't weighed. */
    val weighedDose: Double? = null,
    val doseStatus: BeanDosing.Status = BeanDosing.Status.EMPTY,
    /** The beans on the scale while rinsing, see [BrewSession.rinsingDose]. */
    val rinsingDose: Double? = null,
    /** Espresso: pressure/temperature/flow recorded during the shot, at the pace of [samples]. */
    val machineSamples: List<MachineSample> = emptyList(),
    val liveRatio: Double? = null,
    val firstDropsTime: Double? = null,
    val peakPressure: Double = 0.0,
    val currentPressure: Double? = null,
    val currentTemperature: Double? = null,
    val stopRequested: Boolean = false,
)

/**
 * Drives a live brew: auto-start on first pour, step timing, buffered target pings, countdowns and recording.
 * 1:1 port of BrewSession.swift. Feed it [ingest] (scale readings) and [tick] (every 50 ms).
 */
class BrewSession(
    /** The recipe as planned (scaled to the dose chosen on the Brew tab). */
    val plannedRecipe: Recipe,
    private val scale: ScaleCommands,
    private val settings: () -> AppSettings,
    private val onCue: (BrewCue) -> Unit,
    private val clock: () -> Long = ::monotonicMillis,
    private val machine: ShotMachine? = null,
    /** Live pressure from the BOOKOO Espresso Monitor is available (readings arrive via [monitorReading]). */
    private val monitorReady: () -> Boolean = { false },
    private val prepareMonitor: (Recipe) -> Unit = {},
    /** Spoken step prompts (only called when they are switched on). */
    private val onSpeak: (String) -> Unit = {},
    /** Learned stop leads per machine and scale (null: always the setting). */
    private val stopLags: StopLagStore? = null,
) {
    /** The recipe brewed: the planned one, or scaled to the weighed dose when that is at least 0.5 g off. */
    var recipe: Recipe = plannedRecipe
        private set

    val isEspresso: Boolean get() = recipe.isEspresso

    /** Espresso with a connected machine: the shot timer starts and stops with the machine's pump. */
    val followsMachine: Boolean get() = isEspresso && machine?.isConnected == true
    private val machineStartsShot: Boolean
        get() = followsMachine && machine?.kind?.capabilities?.contains(com.brewlog.app.machine.MachineCapability.START_STOP) == true

    /** Espresso with live pressure, from the BOOKOO Espresso Monitor or the machine. */
    val hasPressure: Boolean get() = isEspresso && (monitorReady() || (machine?.isConnected == true && machine.status.hasPressure != false))

    /** What the machine was set to when the shot started; null without a machine that says so. */
    var machineTargetTemperature: Double? = null
        private set
    var machineTargetPressure: Double? = null
        private set

    /** The brew temperature to save with a shot (see [ShotMonitor.shotTemperature]). */
    fun shotTemperature(planned: Double): Double {
        val measured = machineSamples.mapNotNull { it.c }
        return ShotMonitor.shotTemperature(planned, machineTargetTemperature, if (measured.isEmpty()) null else measured.average())
    }

    /** The recipe to save with the brew: a shot is judged against the pressure the machine was set to. */
    val judgedRecipe: Recipe
        get() = if (isEspresso) recipe.copy(pressure = ShotMonitor.targetPressure(recipe.pressure, machineTargetPressure)) else recipe

    private var shotMonitor: ShotMonitor? = null
    var stopRequested: Boolean = false
        private set
    var peakPressure: Double = 0.0
        private set
    var currentPressure: Double? = null
        private set
    var currentTemperature: Double? = null
        private set
    val firstDropsTime: Double? get() = shotMonitor?.firstDropsTime
    val liveRatio: Double? get() = shotMonitor?.liveRatio

    /** The weight comes from the scale connected to the espresso machine instead of BrewCurve's own connection. */
    private var weighsViaMachine = false
    private val machineSamples = ArrayList<MachineSample>()
    private var lastMachineSampleT = -1.0

    var usesScale: Boolean = scale.isReady || (recipe.isEspresso && machine?.isConnected == true && machine.status.hasWeight)
        private set
    var phase: BrewPhase = BrewPhase.PREPARING
        private set
    var elapsed: Double = 0.0
        private set

    /** Called when a brew runs past the maximum duration (e.g. the user walked away). */
    var onAutoFinish: (() -> Unit)? = null

    private var weight = 0.0
    private var flowRate = 0.0
    private val samples = ArrayList<WeightSample>()
    // What the charts show, see [BrewSnapshot.samples].
    private var chartSamples: List<WeightSample> = emptyList()
    private var chartMachineSamples: List<MachineSample> = emptyList()
    private var chartTime = 0.0
    private var maxWeight = 0.0
    private val targetPinged = HashSet<Int>()
    private val startPinged = HashSet<Int>()
    private var zeroConfirmed = false
    private var startMs: Long? = null
    private var armMs: Long? = null
    private val recent = ArrayDeque<Pair<Long, Double>>()
    private var lastSampleT = -1.0
    private var retareSent = false
    private var finishPinged = false
    private var lastTickSecond: Int? = null
    private var flash: BrewCue? = null
    private var flashUntil = 0L
    private var weighedDose: Double? = null
    private var dosePinged = false
    private var prepared = false
    private val previewed = HashSet<Int>()
    private val pourIndices: List<Int> =
        recipe.steps.indices.filter { recipe.steps[it].kind.isPour && recipe.steps[it].target != null }

    private val _state = MutableStateFlow(BrewSnapshot(usesScale = usesScale))
    val state: StateFlow<BrewSnapshot> = _state.asStateFlow()

    /**
     * Water poured (or the shot's yield): the weight the scale stayed on longest at the end, so neither a spike nor
     * lifting the dripper afterwards distorts it (see [WeightCleanup.settledFinalWeight]).
     */
    val finalWeight: Double get() = if (usesScale) WeightCleanup.settledFinalWeight(samples) ?: maxWeight else recipe.water

    fun recordedSamples(): List<WeightSample> = samples.toList()

    fun recordedMachineSamples(): List<MachineSample> = machineSamples.toList()

    // MARK: Weighing the beans

    /** The planned bean dose (the recipe is already scaled to it). */
    val plannedDose: Double get() = plannedRecipe.dose

    /** The last settled reading while weighing; "Ready" keeps it even after the cup is lifted off. */
    private var settledDose: Double? = null

    /** The dose to save with the brew. */
    val dose: Double get() = weighedDose ?: plannedDose

    /** Weighing the beans needs a scale. */
    val canWeighBeans: Boolean get() = scale.isReady && (phase == BrewPhase.PREPARING || phase == BrewPhase.DOSING)

    /** Called once when the live screen opens: starts by rinsing paper / weighing beans if switched on. */
    fun prepare() {
        // Only once per brew, so recreating the screen (e.g. rotating) doesn't ask again.
        if (prepared) return
        prepared = true
        if (settings().rinsePaper && !isEspresso) {
            phase = BrewPhase.RINSING
            publish()
        } else if (settings().weighBeansFirst) {
            weighBeans()
        }
    }

    /**
     * The beans on the scale while rinsing, against the plan: what the scale shows, or the dose already weighed once
     * they are off it again. Null without a scale, or with something on it that can't be the beans.
     */
    private fun rinsingDose(): Double? {
        if (phase != BrewPhase.RINSING || !scale.isReady) return null
        val beans = BeanDosing.couldBeBeans(weight, plannedDose)
        if (beans && BeanDosing.status(weight, plannedDose) != BeanDosing.Status.EMPTY) return weight
        return settledDose ?: if (beans) maxOf(weight, 0.0) else null
    }

    /** Paper rinsed (or skipped): on to weighing the beans if that's switched on and they weren't weighed meanwhile. */
    fun rinseDone() {
        if (phase != BrewPhase.RINSING) return
        phase = BrewPhase.PREPARING
        val weighed = settledDose
        // Close to the plan (see [BeanDosing.doseWhileRinsing]), so the recipe stays as it is.
        if (weighed != null) weighedDose = BeanDosing.acceptedDose(weighed, plannedDose)
        publish()
        if (weighed == null && settings().weighBeansFirst) {
            weighBeans()
        }
    }

    /** Tare the scale and weigh the beans against the planned dose. */
    fun weighBeans() {
        if (!scale.isReady || phase != BrewPhase.PREPARING) return
        phase = BrewPhase.DOSING
        dosePinged = false
        settledDose = null
        scale.prepareForDosing(plannedDose)
        publish()
    }

    /**
     * Zeroes the scale (a cup put on it, the brewer, the portafilter) while rinsing, preparing, weighing the beans and
     * waiting for the pour. Not while brewing: zeroing then would put a drop into the recorded curve. Where the pour is
     * awaited the timer waits for the scale to show about 0 g again, so the weight from before the tare can't start it.
     */
    fun tare() {
        when (phase) {
            BrewPhase.DOSING -> tareDose()
            BrewPhase.ARMED -> {
                if (!usesScale) return
                if (weighsViaMachine) machine?.tareScale() else scale.tare()
                armMs = clock()
                zeroConfirmed = false
                retareSent = false
                recent.clear()
                publish()
            }
            BrewPhase.RINSING -> {
                if (!scale.isReady) return
                // Zeroed with the weighed thing still on the scale: it was the cup. Zeroing the brewer keeps the dose.
                if (settledDose?.let { abs(weight - it) < BeanDosing.RESCALE_THRESHOLD } == true) {
                    settledDose = null
                    dosePinged = false
                }
                recent.clear()
                scale.tare()
                publish()
            }
            BrewPhase.PREPARING -> if (scale.isReady) { scale.tare(); publish() }
            BrewPhase.BREWING, BrewPhase.FINISHED -> Unit
        }
    }

    /** Tare while weighing (e.g. after putting the cup on the scale). */
    fun tareDose() {
        if (phase != BrewPhase.DOSING) return
        scale.tare()
        settledDose = null
        dosePinged = false
        recent.clear()
        publish()
    }

    /**
     * Ends weighing: keeps the settled (or current) reading as the dose and scales the recipe to it when it is at
     * least 0.5 g off the plan. Nothing weighed: the plan stays.
     */
    private fun finishDosing() {
        if (phase != BrewPhase.DOSING) return
        val reading = settledDose ?: weight.takeIf { BeanDosing.status(it, plannedDose) != BeanDosing.Status.EMPTY }
        if (reading != null) {
            val dose = BeanDosing.acceptedDose(reading, plannedDose)
            weighedDose = dose
            recipe = BeanDosing.recipe(plannedRecipe, dose)
        }
        scale.dosingFinished()
        phase = BrewPhase.PREPARING
    }

    /**
     * "Back" while waiting for the pour: one screen back to Ready (tare, put the brewer on) so the beans can be
     * weighed again. A dose weighed before is dropped (the plan stays) and weighing starts again.
     */
    fun stepBack() {
        if (phase != BrewPhase.ARMED) return
        scale.dosingFinished()
        // The demo machine would pull its planned shot while the beans are weighed.
        if (isEspresso) machine?.cancelShot()
        phase = BrewPhase.PREPARING
        zeroConfirmed = false
        retareSent = false
        recent.clear()
        val hadWeighed = weighedDose != null
        weighedDose = null
        recipe = plannedRecipe
        publish()
        if (hadWeighed) weighBeans()
    }

    /**
     * Started by accident (a tap, a bumped scale): back to Ready without closing the brew. The timer and everything
     * recorded are dropped; the weighed dose, the recipe scaled to it and the gear stay.
     */
    fun undoStart() {
        if (phase != BrewPhase.BREWING) return
        if (usesScale && !weighsViaMachine) scale.brewFinished()
        if (isEspresso) {
            if (followsMachine && machine?.status?.isPullingShot == true) machine.stopShot()
            machine?.cancelShot()
        }
        phase = BrewPhase.PREPARING
        startMs = null
        elapsed = 0.0
        samples.clear()
        machineSamples.clear()
        refreshChart()
        maxWeight = 0.0
        targetPinged.clear()
        startPinged.clear()
        previewed.clear()
        finishPinged = false
        lastTickSecond = null
        flash = null
        shotMonitor = null
        stopRequested = false
        cancelPendingFinish()
        machineStopSentAt = null
        focusLatched = null
        zeroConfirmed = false
        retareSent = false
        recent.clear()
        publish()
    }

    /** Optional: brew with the planned dose without weighing. */
    fun skipDosing() {
        if (phase != BrewPhase.DOSING) return
        scale.dosingFinished()
        phase = BrewPhase.PREPARING
        publish()
    }

    // MARK: Lifecycle

    /** Listens to the machine (espresso only). Returns the cleanup. */
    fun attach(): () -> Unit {
        val m = machine
        if (!isEspresso || m == null) return {}
        val offShot = m.onShot { started, at -> machineShot(started, at) }
        val offLost = m.onConnectionLost { at -> machineLost(at) }
        val offReading = m.onReading { status, at -> machineReading(status, at) }
        return { offShot(); offLost(); offReading() }
    }

    /** "Ready": tare the scale and wait for the first pour. While weighing it keeps the weighed dose first. */
    fun ready() {
        finishDosing()
        weighsViaMachine = !scale.isReady && isEspresso && machine?.isConnected == true && machine.status.hasWeight
        usesScale = scale.isReady || weighsViaMachine
        phase = BrewPhase.ARMED
        armMs = clock()
        zeroConfirmed = false
        retareSent = false
        recent.clear()
        if (weighsViaMachine) machine?.tareScale() else if (usesScale) scale.prepareForBrew(recipe)
        if (followsMachine) machine?.prepareForShot(recipe)
        if (isEspresso) prepareMonitor(recipe)
        publish()
    }

    /** Espresso: starts the shot on the machine if BrewCurve can, otherwise just the timer. */
    fun startShot() {
        if (isEspresso && machine?.canControl == true) machine.startShot() else startManually()
    }

    private fun machineShot(started: Boolean, atMs: Long) {
        if (started) {
            when (phase) {
                BrewPhase.RINSING, BrewPhase.DOSING, BrewPhase.PREPARING -> { ready(); begin(atMs) }
                BrewPhase.ARMED -> begin(atMs)
                // Running on after a pause or a lost connection.
                BrewPhase.BREWING -> cancelPendingFinish()
                BrewPhase.FINISHED -> Unit
            }
        } else if (phase == BrewPhase.BREWING) {
            pumpStopped(atMs)
        }
    }

    /** The shot's time ends with the pump. Give the last drops a few seconds, then finish. */
    private fun pumpStopped(atMs: Long, wait: Long = LAST_DROPS_MS) {
        pumpStoppedAt = atMs
        finishAt = clock() + wait
        machineLostAt = null
    }

    /** A lost connection says nothing about the pump: keep recording. See [checkMachineLost]. */
    private fun machineLost(atMs: Long) {
        if (phase != BrewPhase.BREWING) return
        if (cupSettled) pumpStopped(atMs) else machineLostAt = atMs
    }

    /**
     * After a lost connection the settled cup or the user ends the shot (see [checkShot]). Otherwise it is over when the
     * machine comes back idle, or when nothing has happened for [MACHINE_LOST_MS]: no machine, and no change in the cup.
     */
    private fun checkMachineLost(now: Long) {
        val lost = machineLostAt ?: return
        if (machine?.isConnected == true && !machine.status.isBrewing) {
            pumpStopped(max(lost, cupFilledAt() ?: lost))
        } else if (now - max(lost, weightChangedAt) >= MACHINE_LOST_MS) {
            pumpStopped(max(lost, cupFilledAt() ?: lost), wait = 0)
        }
    }

    /**
     * After "Stop now" the settled cup ends the shot (see [checkShot]). One that was taken away, or that stays short of the
     * yield, never settles near it: the shot is over then too.
     */
    private fun checkStoppedByHand(now: Long) {
        if (!stopRequested || machineStartsShot || pumpStoppedAt != null || machineLostAt != null) return
        if (weight < maxWeight / 2 || now - weightChangedAt >= STOP_NOW_MS) pumpStopped(cupFilledAt() ?: now, wait = 0)
    }

    /** When the last gram fell into the cup, null without a scale. Taking the cup away afterwards doesn't count. */
    private fun cupFilledAt(): Long? {
        val start = startMs ?: return null
        if (!usesScale || !zeroConfirmed) return null
        val filled = finalWeight - 1
        return WeightCleanup.despiked(samples).firstOrNull { it.w >= filled }?.let { start + (it.t * 1000).toLong() }
    }

    private fun cancelPendingFinish() {
        pumpStoppedAt = null
        finishAt = null
        machineLostAt = null
    }

    private val usesSensor: Boolean get() = monitorReady() && (machine == null || !machine.readsPressure)

    /** The pressure comes from the sensor (set by hand on the machine), not from the machine itself. */
    val pressureFromSensor: Boolean get() = usesSensor

    /** Settings → Pressure view, decided live until the shot starts, then fixed for that shot. */
    val pressureFocus: Boolean get() = focusLatched ?: livePressureFocus
    private var focusLatched: Boolean? = null
    private val livePressureFocus: Boolean
        get() = isEspresso && com.brewlog.app.analysis.PressureFocus.isActive(settings().pressureFocus, usesSensor, hasPressure)

    private fun machineReading(status: MachineStatus, atMs: Long) {
        val grams = status.weight
        if (weighsViaMachine && grams != null) ingest(grams, atMs)
        if (status.temperature != null) currentTemperature = status.temperature
        // With the pressure sensor connected, its (faster, group-head) readings make the curve.
        if (usesSensor) return
        recordPressure(status.pressure ?: 0.0, status.temperature, status.flow, atMs)
    }

    /** A reading from the BOOKOO Espresso Monitor. */
    fun monitorReading(bar: Double, atMs: Long) {
        if (!isEspresso || !usesSensor) return
        // Without a machine connection, rising pressure means the pump started: start the shot timer.
        if (phase == BrewPhase.ARMED && !machineStartsShot && bar >= 1) begin(atMs)
        val status = if (machine?.isConnected == true) machine.status else null
        recordPressure(bar, status?.temperature, status?.flow, atMs)
    }

    private fun recordPressure(bar: Double, temperature: Double?, flow: Double?, atMs: Long) {
        currentPressure = bar
        if (bar > peakPressure) peakPressure = bar
        if (temperature != null) currentTemperature = temperature
        if (phase != BrewPhase.BREWING || machineSamples.size >= MAX_SAMPLES) return
        // The analysis takes the end of the curve for the end of the shot: 0 bar after it would look like channeling.
        if (pumpStoppedAt != null) return
        val start = startMs ?: return
        val t = (atMs - start) / 1000.0
        if (t - lastMachineSampleT < 0.2) return
        lastMachineSampleT = t
        machineSamples.add(MachineSample(
            t = roundHalfAway(t * 100) / 100, p = roundHalfAway(bar * 100) / 100,
            c = temperature?.let { roundHalfAway(it * 10) / 10 }, f = flow?.let { roundHalfAway(it * 100) / 100 },
        ))
    }

    /** When the machine stopped the pump: the shot's time, although the brew only finishes at [finishAt] (see [tick]). */
    private var pumpStoppedAt: Long? = null
    private var finishAt: Long? = null
    /** When the connection to the machine was lost during the shot. */
    private var machineLostAt: Long? = null
    /** The weight in the cup and when it last changed: a scale nothing happens on keeps sending too. */
    private var changedWeight = 0.0
    private var weightChangedAt = 0L
    /** The cup has settled at the yield while the machine still reported the shot. */
    private var cupSettled = false
    /** When the app last told the machine to stop at the yield; see [checkMachineStop]. */
    private var machineStopSentAt: Long? = null
    private var machineStopRetries = 0

    private val stopLagKey: String
        get() = StopLagLearner.key(machine?.kind?.name?.lowercase() ?: "none", weighsViaMachine)

    private fun stopLagFor(s: AppSettings): Double =
        if (s.shotStopLearn) stopLags?.get(stopLagKey)?.lag ?: s.shotStopLag else s.shotStopLag

    /** The lead this shot learned (null when it didn't teach anything). */
    var learnedStopLag: Double? = null
        private set

    /** Only shots the app stopped on the machine teach the lead: a stop by hand or by the machine has its own delay. */
    private fun learnStopLag() {
        val store = stopLags ?: return
        val shot = shotMonitor ?: return
        if (!settings().shotStopLearn || !appStopsShot || !shot.stopped || stopRequested) return
        val next = StopLagLearner.next(store.get(stopLagKey), shot.stopLag, shot.weightAtStop ?: return,
            shot.flowAtStop ?: return, finalWeight) ?: return
        store.put(stopLagKey, next)
        learnedStopLag = next.lag
    }

    /** Whether BrewCurve stops the shot at the yield itself (scale on the app, machine it can control). */
    val appStopsShot: Boolean
        get() = isEspresso && followsMachine && machine?.canControl == true && usesScale && !weighsViaMachine && settings().autoStopShot

    /**
     * The status doesn't always name a profile's phases as a shot, so the stop isn't sent only while it does. If the
     * pump still runs 1.5 s after the stop, ask again; after that show "Stop now".
     */
    private fun checkMachineStop(now: Long) {
        val sent = machineStopSentAt ?: return
        if (now - sent < 1_500) return
        if (machine?.status?.isPullingShot != true) { machineStopSentAt = null; return }
        if (machineStopRetries == 0) {
            machine.stopShot()
            machineStopRetries = 1
            machineStopSentAt = now
        } else {
            machineStopSentAt = null
            stopRequested = true
        }
    }

    fun startManually() = begin(clock())

    fun finish() {
        if (phase != BrewPhase.BREWING) return
        val start = startMs ?: return
        val now = clock()
        val running = (now - start) / 1000.0
        // Nobody heard the pump stop: the cup knows best how long the shot was.
        machineLostAt?.let { lost -> pumpStoppedAt = cupFilledAt()?.let { max(lost, it) } }
        elapsed = shotSeconds(start, now)
        cancelPendingFinish()
        phase = BrewPhase.FINISHED
        if (usesScale) {
            if (!weighsViaMachine) scale.brewFinished()
            // Never at zero: all it showed was the cup, so the brew counts as one without a scale.
            if (zeroConfirmed) appendSample(running, weight, force = true) else usesScale = false
        }
        refreshChart(running)
        learnStopLag()
        // Ending the brew by hand also stops the pump if the machine is still pulling the shot.
        if (followsMachine && machine?.status?.isPullingShot == true) machine.stopShot()
        publish()
    }

    /** The time of the brew: up to now, or until the machine's pump stopped. */
    private fun shotSeconds(start: Long, now: Long): Double = max(((pumpStoppedAt ?: now) - start) / 1000.0, 0.0)

    /** Brew discarded mid-way: stop the machine's pump and the scale timer / demo simulation too. Nothing may finish (and save) it any more. */
    fun discard() {
        onAutoFinish = null
        cancelPendingFinish()
        if (phase == BrewPhase.DOSING) scale.dosingFinished()
        if (usesScale && !weighsViaMachine && (phase == BrewPhase.ARMED || phase == BrewPhase.BREWING)) scale.brewFinished()
        if (isEspresso) {
            if (phase == BrewPhase.BREWING && followsMachine && machine?.status?.isPullingShot == true) machine.stopShot()
            machine?.cancelShot()
        }
    }

    // MARK: Engine

    fun ingest(grams: Double, atMs: Long) {
        if (!grams.isFinite()) return
        weight = grams
        recent.addLast(atMs to grams)
        while (recent.isNotEmpty() && atMs - recent.first().first > 3_000) recent.removeFirst()
        while (recent.size > MAX_RECENT_READINGS) recent.removeFirst()
        flowRate = slope(recent, 1.2, atMs)

        when (phase) {
            BrewPhase.RINSING -> if (scale.isReady) {
                BeanDosing.stableWeight(recent, atMs)?.let { settled ->
                    settledDose = BeanDosing.doseWhileRinsing(settled, plannedDose, settledDose)
                    // Only once it has settled: rinse water runs past the dose without a ping.
                    if (!dosePinged && BeanDosing.status(settled, plannedDose) == BeanDosing.Status.ON_TARGET) {
                        dosePinged = true
                        onCue(BrewCue.TARGET)
                    }
                }
            }
            BrewPhase.DOSING -> {
                BeanDosing.stableWeight(recent, atMs)?.let { settledDose = it }
                // One ping when the dose is reached, so you can stop adding beans without staring at the number.
                if (!dosePinged && BeanDosing.status(grams, plannedDose) == BeanDosing.Status.ON_TARGET) {
                    dosePinged = true
                    onCue(BrewCue.TARGET)
                }
            }
            BrewPhase.ARMED -> {
                if (!usesScale) return
                // The pump starts the shot, so any weight before it is a cup put on after Ready.
                if (machineStartsShot && zeroConfirmed && grams >= 1.0) {
                    zeroConfirmed = false
                    retareSent = false
                    armMs = atMs
                }
                val arm = armMs ?: return
                if (!zeroConfirmed) {
                    if (abs(grams) < 1.0 && atMs - arm > 250) {
                        zeroConfirmed = true
                    } else if (atMs - arm > 3_000 && !retareSent) {
                        if (weighsViaMachine) machine?.tareScale() else scale.tare()
                        retareSent = true
                    }
                } else if (grams >= settings().autoStartThreshold && !machineStartsShot) {
                    // Backdate the start to when the weight first left zero.
                    var onset = atMs
                    for ((time, value) in recent.reversed()) {
                        if (value > 0.3) onset = time else break
                    }
                    begin(onset)
                }
            }
            BrewPhase.BREWING -> {
                val start = startMs ?: return
                // The shot started before the tare reached the scale ("Start shot" right after Ready, or the machine
                // started first): until the scale reads zero its weight is the cup, not the shot, and would stop
                // the machine at once. Wait for the zero; tare once more if it doesn't come.
                if (usesScale && !zeroConfirmed) {
                    if (abs(grams) < 1.0) {
                        zeroConfirmed = true
                    } else {
                        if (atMs - start > SHOT_TARE_WAIT_MS && !retareSent) {
                            if (weighsViaMachine) machine?.tareScale() else scale.tare()
                            retareSent = true
                        }
                        return
                    }
                }
                maxWeight = max(maxWeight, grams)
                if (abs(grams - changedWeight) >= 0.5) {
                    changedWeight = grams
                    weightChangedAt = atMs
                }
                val t = (atMs - start) / 1000.0
                appendSample(t, grams, force = false)
                if (isEspresso) checkShot(grams, t)
                // With auto stop the stop itself is the cue at the yield.
                if (shotMonitor?.let { it.autoStop && it.yield > 0 } != true) checkTargetPing()
            }
            else -> Unit
        }
    }

    private fun checkShot(grams: Double, t: Double) {
        val shot = shotMonitor ?: return
        val action = shot.ingest(grams, flowRate, t)
        when (action) {
            ShotMonitor.Action.STOP -> {
                // The scale is on the app, so the machine doesn't know the weight: the app stops it.
                if (followsMachine && machine?.canControl == true) {
                    machine.stopShot()
                    machineStopSentAt = clock()
                    machineStopRetries = 0
                    fire(BrewCue.TARGET)
                } else {
                    stopRequested = true
                    // You stop the shot yourself: this one is worth a sound.
                    fire(BrewCue.TARGET, sound = true)
                }
            }
            ShotMonitor.Action.FINISH -> {
                if (machineStartsShot) cupSettled = true else onAutoFinish?.invoke()
            }
            ShotMonitor.Action.NONE -> Unit
        }
    }

    fun tick() {
        val now = clock()
        if (flash != null && now >= flashUntil) flash = null
        if (phase == BrewPhase.BREWING) {
            val start = startMs ?: return
            val running = (now - start) / 1000.0
            checkMachineLost(now)
            checkStoppedByHand(now)
            elapsed = shotSeconds(start, now)
            if (running - chartTime >= CHART_INTERVAL) refreshChart(running)
            if (running >= InputLimits.MAX_BREW_SECONDS || finishAt?.let { now >= it } == true) {
                finishAt = null
                onAutoFinish?.invoke()
                return
            }
            checkMachineStop(now)
            checkStepStarts()
            checkStepPreview()
            checkCountdownTicks()
            checkFinishPing()
        }
        publish()
    }

    private fun begin(atMs: Long) {
        startMs = atMs
        elapsed = max((clock() - atMs) / 1000.0, 0.0)
        phase = BrewPhase.BREWING
        samples.clear()
        samples.add(WeightSample(0.0, 0.0))
        lastSampleT = 0.0
        machineSamples.clear()
        lastMachineSampleT = -1.0
        refreshChart()
        cancelPendingFinish()
        cupSettled = false
        changedWeight = 0.0
        weightChangedAt = 0
        machineStopSentAt = null
        focusLatched = livePressureFocus
        if (isEspresso) {
            val s = settings()
            if (!zeroConfirmed) retareSent = false
            shotMonitor = if (usesScale) {
                ShotMonitor(
                    yield = recipe.water,
                    dose = dose,
                    stopLag = stopLagFor(s),
                    autoStop = s.autoStopShot,
                )
            } else null
            peakPressure = 0.0
            currentPressure = null
            stopRequested = false
            machineTargetTemperature = machine?.takeIf { it.isConnected }?.status?.targetTemperature
            machineTargetPressure = machine?.takeIf { it.isConnected }?.status?.targetPressure
        }
        if (usesScale && !weighsViaMachine) scale.brewStarted()
        // The first step at 0:00 is silent; just mark it as started.
        recipe.steps.forEachIndexed { index, step -> if (step.time <= 0) startPinged.add(index) }
        recipe.steps.firstOrNull { it.time <= 0 }?.let { speak(StepAnnouncement.text(it)) }
        publish()
    }

    private fun checkStepStarts() {
        recipe.steps.forEachIndexed { index, step ->
            if (step.time > 0 && step.time <= elapsed && index !in startPinged) {
                startPinged.add(index)
                // Don't replay cues that were missed (e.g. app was in the background)
                if (elapsed - step.time < 2) {
                    fire(BrewCue.NEXT_STEP)
                    speak(StepAnnouncement.text(step))
                }
            }
        }
    }

    /** "Next, pour to 250 grams." a few seconds ahead, when there's a calm moment for it. */
    private fun checkStepPreview() {
        val s = settings()
        if (!s.voicePrompts || !s.voicePreview) return
        val next = nextStepIndex() ?: return
        val remaining = timeToNextStep() ?: return
        if (next in previewed || remaining > StepAnnouncement.LEAD_TIME) return
        previewed.add(next)
        val previousStart = currentStepIndex()?.let { recipe.steps[it].time } ?: 0.0
        val gap = recipe.steps[next].time - previousStart
        if (remaining > StepAnnouncement.LEAD_TIME - 1 && gap >= StepAnnouncement.LEAD_TIME + 6) {
            speak(StepAnnouncement.preview(recipe.steps[next]))
        }
    }

    /** Espresso runs silently: the shot is over before announcements would help. */
    private fun speak(text: String) {
        if (settings().voicePrompts && !isEspresso) onSpeak(text)
    }

    private fun checkCountdownTicks() {
        if (isEspresso) return
        val next = nextStepIndex() ?: return
        // Hario Switch: tick before the valve opens or closes even when ticks before every step are off.
        val valve = settings().valveCountdown && recipe.valveChange(next) != null
        if (!settings().countdownTicks && !valve) return
        val remaining = timeToNextStep() ?: return
        val second = ceil(remaining).toInt()
        if (second in 1..3 && second != lastTickSecond && remaining < second) {
            lastTickSecond = second
            if (second - remaining < 0.2) onCue(BrewCue.TICK)
        }
    }

    private fun checkFinishPing() {
        if (isEspresso || finishPinged || !settings().finishPing || elapsed < recipe.targetTime) return
        finishPinged = true
        // Skip if a recipe step already chimes at this moment (e.g. "remove dripper")
        if (recipe.steps.any { abs(it.time - recipe.targetTime) < 1.5 }) return
        if (elapsed - recipe.targetTime < 2) {
            fire(BrewCue.FINISH)
            speak(StepAnnouncement.FINISHED)
        }
    }

    private fun checkTargetPing() {
        val index = activePourIndex() ?: return
        val target = recipe.steps[index].target ?: return
        if (index in targetPinged) return
        if (weight >= target - pingLead()) {
            targetPinged.add(index)
            // Espresso: without auto stop this is the moment to stop the shot by hand.
            fire(BrewCue.TARGET, sound = isEspresso)
        }
    }

    /** Flashes the card and plays the cue. Espresso stays silent (only the flash) unless [sound] is set:
     *  steps, pings and drawdown cues belong to filter brewing. */
    private fun fire(cue: BrewCue, sound: Boolean = false) {
        if (!isEspresso || sound) onCue(cue)
        flash = cue
        flashUntil = clock() + 800
    }

    private fun appendSample(t: Double, grams: Double, force: Boolean) {
        if (!force && t - lastSampleT < 0.1) return
        if (samples.size >= MAX_SAMPLES) return
        lastSampleT = t
        samples.add(WeightSample(roundHalfAway(t * 100) / 100, roundHalfAway(grams * 10) / 10))
    }

    // MARK: Derived state

    private fun currentStepIndex(): Int? = recipe.steps.indexOfLast { it.time <= elapsed }.takeIf { it >= 0 }

    private fun nextStepIndex(): Int? = recipe.steps.indexOfFirst { it.time > elapsed }.takeIf { it >= 0 }

    private fun timeToNextStep(): Double? {
        if (phase != BrewPhase.BREWING) return null
        val next = nextStepIndex() ?: return null
        return recipe.steps[next].time - elapsed
    }

    private fun countdownProgress(): Double {
        if (phase != BrewPhase.BREWING) return 0.0
        val previous = currentStepIndex()?.let { recipe.steps[it].time } ?: 0.0
        val next = nextStepIndex()?.let { recipe.steps[it].time } ?: recipe.targetTime
        val span = max(next - previous, 1.0)
        return ((elapsed - previous) / span).coerceIn(0.0, 1.0)
    }

    /** The pour the user should be doing right now (allows starting up to 3 s early). */
    private fun activePourIndex(): Int? {
        if (pourIndices.isEmpty()) return null
        val t = if (phase == BrewPhase.BREWING) elapsed else 0.0
        var active = pourIndices.lastOrNull { recipe.steps[it].time <= t }
        val next = pourIndices.firstOrNull { recipe.steps[it].time > t }
        if (next != null && recipe.steps[next].time - t <= 3 && (active?.let { it in targetPinged } ?: true)) {
            active = next
        }
        return active ?: pourIndices.first()
    }

    private fun activePourBase(): Double {
        val active = activePourIndex() ?: return 0.0
        val position = pourIndices.indexOf(active)
        return if (position > 0) recipe.steps[pourIndices[position - 1]].target ?: 0.0 else 0.0
    }

    private fun overpour(): Double? {
        if (!usesScale) return null
        val target = activePourIndex()?.let { recipe.steps[it].target } ?: return null
        val over = weight - target
        return if (over > max(2.0, target * 0.02)) over else null
    }

    /** The current ping buffer in grams. */
    fun pingLead(): Double {
        val s = settings()
        return when (s.pingLeadMode) {
            PingLeadMode.FIXED -> max(s.pingLeadGrams, 0.0)
            // Water in the air + scale latency + human reaction time ≈ flow × reaction time.
            PingLeadMode.AUTO -> (max(flowRate, 0.0) * s.reactionTime + 1.0).coerceIn(1.5, 10.0)
        }
    }

    /** [time]: the recording goes on for the last drops after [elapsed] stopped. */
    private fun refreshChart(time: Double = elapsed) {
        chartSamples = samples.toList()
        chartMachineSamples = machineSamples.toList()
        chartTime = time
    }

    private fun publish() {
        _state.value = BrewSnapshot(
            phase = phase,
            usesScale = usesScale,
            elapsed = elapsed,
            weight = weight,
            flowRate = flowRate,
            samples = chartSamples,
            chartTime = chartTime,
            zeroConfirmed = zeroConfirmed,
            currentStepIndex = currentStepIndex(),
            nextStepIndex = nextStepIndex(),
            timeToNextStep = timeToNextStep(),
            countdownProgress = countdownProgress(),
            activeTarget = activePourIndex()?.let { recipe.steps[it].target },
            activePourIndex = activePourIndex(),
            activePourBase = activePourBase(),
            overpour = overpour(),
            pingLead = pingLead(),
            flash = flash,
            weighedDose = weighedDose,
            doseStatus = BeanDosing.status(weight, plannedDose),
            rinsingDose = rinsingDose(),
            machineSamples = chartMachineSamples,
            liveRatio = liveRatio,
            firstDropsTime = firstDropsTime,
            peakPressure = peakPressure,
            currentPressure = currentPressure,
            currentTemperature = currentTemperature,
            stopRequested = stopRequested,
        )
    }

    companion object {
        /** So long after the start the live screen offers "Back", in case it was started by accident. */
        const val JUST_STARTED_SECONDS = 15.0
        /** Hard limits so a forgotten brew or a misbehaving device can't grow memory without bound. */
        const val MAX_RECENT_READINGS = 120
        /** Seconds between two updates of the live charts. */
        const val CHART_INTERVAL = 0.2
        /** A shot that started before the scale was zeroed: tare again after this long without a zero reading. */
        const val SHOT_TARE_WAIT_MS = 2_000L
        /** The pump stopped: so long the last drops still count for the weight, not for the time. */
        const val LAST_DROPS_MS = 3_000L
        /** A shot whose machine is gone ends after this long without a change in the cup. */
        const val MACHINE_LOST_MS = 30_000L
        /** After "Stop now", a cup that doesn't change for this long is done, even far from the yield. */
        const val STOP_NOW_MS = 5_000L
        val MAX_SAMPLES = (InputLimits.MAX_BREW_SECONDS * 10).toInt() + 10

        /** Least-squares slope (g/s) over the last [window] seconds. */
        fun slope(readings: Collection<Pair<Long, Double>>, window: Double, nowMs: Long): Double {
            val points = readings.filter { (nowMs - it.first) / 1000.0 <= window }
            if (points.size < 3) return 0.0
            val t0 = points.first().first
            val xs = points.map { (it.first - t0) / 1000.0 }
            val ys = points.map { it.second }
            val meanX = xs.average()
            val meanY = ys.average()
            var numerator = 0.0
            var denominator = 0.0
            for (i in xs.indices) {
                numerator += (xs[i] - meanX) * (ys[i] - meanY)
                denominator += (xs[i] - meanX) * (xs[i] - meanX)
            }
            return if (denominator > 0.0001) numerator / denominator else 0.0
        }
    }
}

/** Where learned stop leads are kept (SharedPreferences in the app, a map in tests). */
interface StopLagStore {
    fun get(key: String): StopLagLearner.Learned?
    fun put(key: String, learned: StopLagLearner.Learned)
}
