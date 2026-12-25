package com.brewlog.app

import com.brewlog.app.analysis.EspressoAnalyzer
import com.brewlog.app.brewing.BrewCue
import com.brewlog.app.brewing.BrewPhase
import com.brewlog.app.brewing.BrewSession
import com.brewlog.app.brewing.ShotMachine
import com.brewlog.app.domain.AppSettings
import com.brewlog.app.domain.Recipe
import com.brewlog.app.domain.RecipeLibrary
import com.brewlog.app.machine.MachineCapability
import com.brewlog.app.machine.MachineKind
import com.brewlog.app.machine.MachineStatus
import com.brewlog.app.scale.ScaleCommands
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.io.File

/** Espresso with a connected machine: who starts the timer, and what the brew is judged against. */
class MachineShotTest {
    private val recipe: Recipe =
        RecipeLibrary.parse(File("../../Shared/recipes.json").readText()).first { it.id == "espresso-classic" }

    private class FakeScale(override val isReady: Boolean = true) : ScaleCommands {
        override fun tare() = Unit
        override fun prepareForBrew(recipe: Recipe) = Unit
        override fun prepareForDosing(dose: Double) = Unit
        override fun dosingFinished() = Unit
        override fun brewStarted() = Unit
        override fun brewFinished() = Unit
    }

    private class FakeMachine(override val kind: MachineKind, override var status: MachineStatus = MachineStatus()) : ShotMachine {
        val commands = mutableListOf<String>()
        override var isConnected = true
        override val canControl get() = MachineCapability.START_STOP in kind.capabilities && isConnected
        override val readsPressure get() = kind != MachineKind.LA_MARZOCCO
        override fun prepareForShot(recipe: Recipe) = Unit
        override fun cancelShot() { commands += "cancel" }
        override fun startShot(ignoreWarnings: Boolean) { commands += "start" }
        override fun stopShot() { commands += "stop" }
        override fun tareScale() = Unit
        private var shot: (Boolean, Long) -> Unit = { _, _ -> }
        private var lost: (Long) -> Unit = {}
        override fun onShot(listener: (Boolean, Long) -> Unit): () -> Unit { shot = listener; return {} }
        override fun onConnectionLost(listener: (Long) -> Unit): () -> Unit { lost = listener; return {} }

        /** What the machine tells: its pump started or stopped, or the connection is gone. */
        fun pump(on: Boolean, at: Long) {
            isConnected = true
            status = MachineStatus(processActive = on, processKind = "brew")
            shot(on, at)
        }
        fun lose(at: Long) {
            isConnected = false
            status = MachineStatus()
            lost(at)
        }
        var reading: (MachineStatus, Long) -> Unit = { _, _ -> }
        override fun onReading(listener: (MachineStatus, Long) -> Unit): () -> Unit { reading = listener; return {} }
    }

    private var now = 0L
    private val cues = mutableListOf<BrewCue>()

    private fun session(machine: ShotMachine?, settings: AppSettings = AppSettings(weighBeansFirst = false)) =
        BrewSession(recipe, FakeScale(), { settings }, { cues += it }, clock = { now }, machine = machine)

    private fun BrewSession.zeroThenDrip() {
        ready()
        repeat(5) { now += 100; ingest(0.0, now) }
        repeat(5) { now += 100; ingest(2.0, now) }
    }

    /** La Marzocco's cloud neither starts shots nor says when one starts, so the scale has to. */
    @Test fun theScaleStartsTheTimerWhenTheMachineCannotSaySo() {
        val session = session(FakeMachine(MachineKind.LA_MARZOCCO))
        session.zeroThenDrip()
        assertEquals(BrewPhase.BREWING, session.phase)
    }

    @Test fun theScaleLeavesTheTimerToAMachineThatStartsShots() {
        val session = session(FakeMachine(MachineKind.GAGGIMATE))
        session.zeroThenDrip()
        assertEquals(BrewPhase.ARMED, session.phase)
    }

    @Test fun startShotStartsTheTimerWhenTheMachineCannotBeControlled() {
        val laMarzocco = FakeMachine(MachineKind.LA_MARZOCCO)
        val session = session(laMarzocco)
        session.ready()
        session.startShot()
        assertEquals(BrewPhase.BREWING, session.phase)
        assertEquals(emptyList<String>(), laMarzocco.commands)

        val gaggiMate = FakeMachine(MachineKind.GAGGIMATE)
        session(gaggiMate).apply { ready(); startShot() }
        assertEquals(listOf("start"), gaggiMate.commands)
    }

    /** Without auto stop the yield still pings, so you know when to stop the shot. */
    @Test fun theYieldPingsWithoutAutoStop() {
        val session = session(null, AppSettings(weighBeansFirst = false, autoStopShot = false))
        session.zeroThenDrip()
        cues.clear()
        now += 20_000
        repeat(5) { now += 100; session.ingest(recipe.water, now) }
        assertEquals(listOf(BrewCue.TARGET), cues)
    }

    /** With auto stop the stop itself is the cue: one sound, not two. */
    @Test fun theYieldPingsOnceWithAutoStop() {
        val session = session(null, AppSettings(weighBeansFirst = false, autoStopShot = true))
        session.zeroThenDrip()
        cues.clear()
        now += 20_000
        repeat(5) { now += 100; session.ingest(recipe.water, now) }
        assertEquals(listOf(BrewCue.TARGET), cues)
    }

    /** The machine's settings at the start of the shot count, not what it is set to afterwards (steam). */
    @Test fun remembersTheMachinesTargetsOfTheShot() {
        val machine = FakeMachine(MachineKind.GAGGIMATE, MachineStatus(targetTemperature = 91.0, targetPressure = 6.0))
        val session = session(machine)
        session.ready()
        session.startManually()
        machine.status = MachineStatus(targetTemperature = 145.0)
        assertEquals(91.0, session.machineTargetTemperature!!, 0.0)
        assertEquals(6.0, session.machineTargetPressure!!, 0.0)
        assertEquals(91.0, session.shotTemperature(planned = 93.0), 0.0)
        assertEquals(6.0, session.judgedRecipe.pressure!!, 0.0)
    }

    @Test fun keepsThePlanWithoutAMachine() {
        val session = session(null)
        session.ready()
        session.startManually()
        assertNull(session.machineTargetTemperature)
        assertEquals(93.0, session.shotTemperature(planned = 93.0), 0.0)
        assertEquals(recipe, session.judgedRecipe)
    }

    // MARK: How a shot on the machine ends

    private var finishes = 0

    /** A shot the machine started at 0 s of [now]. */
    private fun runningShot(machine: FakeMachine, withScale: Boolean = true): BrewSession {
        val session = BrewSession(recipe, FakeScale(withScale), { AppSettings(weighBeansFirst = false) }, {}, clock = { now }, machine = machine)
        session.attach()
        session.onAutoFinish = { finishes++; session.finish() }
        session.ready()
        now += 300
        if (withScale) session.ingest(0.0, now)
        machine.pump(true, now)
        assertEquals(BrewPhase.BREWING, session.phase)
        return session
    }

    /** Time passes, with a reading every 100 ms if there is a [weight]. */
    private fun BrewSession.run(seconds: Double, weight: ((Double) -> Double)? = null) {
        repeat((seconds * 10).toInt()) { i ->
            now += 100
            if (weight != null) ingest(weight((i + 1) / 10.0), now)
            tick()
        }
    }

    /** Put on after Ready had already tared: its weight is not the yield. */
    @Test fun aCupPutOnAfterReadyDoesNotStopTheShot() {
        val machine = FakeMachine(MachineKind.GAGGIMATE)
        val session = session(machine)
        session.attach()
        session.ready()
        session.run(1.0) { 0.0 }
        session.run(1.0) { 182.0 }
        machine.pump(true, now)
        session.run(3.0) { 182.0 }
        assertEquals(emptyList<String>(), machine.commands)
        session.run(1.0) { 0.0 }
        session.run(20.0) { it }
        assertEquals(emptyList<String>(), machine.commands)
        session.finish()
        assertEquals(true, session.usesScale)
        assertEquals(20.0, session.finalWeight, 1.0)
    }

    @Test fun theCupIsNotSavedAsTheYieldWhenTheScaleNeverGotToZero() {
        val machine = FakeMachine(MachineKind.GAGGIMATE)
        val session = session(machine)
        session.attach()
        session.ready()
        session.run(0.2) { 182.0 }
        machine.pump(true, now)
        session.run(25.0) { 182 + it }
        session.finish()
        assertEquals(false, session.usesScale)
        assertEquals(recipe.water, session.finalWeight, 0.0)
        assertEquals(emptyList<String>(), machine.commands.filter { it != "stop" })
    }

    @Test fun theShotTimeEndsWithThePumpAndTheWeightSettlesAfterwards() {
        val machine = FakeMachine(MachineKind.GAGGIMATE)
        val session = runningShot(machine)
        session.run(28.0) { it }
        machine.pump(false, now)
        session.run(2.0) { 28 + it }
        assertEquals(BrewPhase.BREWING, session.phase)
        assertEquals(28.0, session.state.value.elapsed, 0.001)
        session.run(2.0) { 30.0 }
        assertEquals(BrewPhase.FINISHED, session.phase)
        assertEquals(1, finishes)
        assertEquals(28.0, session.elapsed, 0.001)
        assertEquals(30.0, session.finalWeight, 0.1)
    }

    /** 0 bar after the pump stopped isn't part of the shot: it looked like channeling. */
    @Test fun thePressureCurveEndsWithThePump() {
        val machine = FakeMachine(MachineKind.GAGGIMATE)
        val session = runningShot(machine)
        repeat(50) { session.run(0.5) { 0.0 }; machine.reading(MachineStatus(pressure = 9.0), now) }
        machine.reading(MachineStatus(pressure = 0.0), now)
        machine.pump(false, now)
        repeat(7) { session.run(0.5) { 0.0 }; machine.reading(MachineStatus(pressure = 0.0), now) }
        assertEquals(BrewPhase.FINISHED, session.phase)
        assertEquals(25.0, session.recordedMachineSamples().last().t, 0.01)
        assertEquals(0.0, EspressoAnalyzer.pressureSummary(session.recordedMachineSamples())!!.suddenDrop, 0.0)
    }

    @Test fun aLostConnectionKeepsRecordingUntilTheCupHasSettled() {
        val machine = FakeMachine(MachineKind.GAGGIMATE)
        val session = runningShot(machine)
        session.run(10.0) { 0.0 }
        machine.lose(now)
        session.run(45.0) { it * 0.5 }
        assertEquals(BrewPhase.BREWING, session.phase)
        session.run(13.5) { 22.5 + it }
        session.run(3.0) { recipe.water }
        assertEquals(BrewPhase.FINISHED, session.phase)
        assertEquals(recipe.water, session.finalWeight, 0.5)
    }

    /** Switched off half way: the scale keeps sending, but nothing happens in the cup any more. */
    @Test fun aMachineThatStaysAwayEndsTheShotOnceTheCupStopsFilling() {
        val machine = FakeMachine(MachineKind.GAGGIMATE)
        val session = runningShot(machine)
        session.run(20.0) { it }
        machine.lose(now)
        session.run(29.0) { 20.1 }
        assertEquals(BrewPhase.BREWING, session.phase)
        session.run(2.0) { 20.0 }
        assertEquals(BrewPhase.FINISHED, session.phase)
        assertEquals(20.0, session.elapsed, 0.1)
        assertEquals(20.0, session.finalWeight, 0.5)
    }

    @Test fun afterALostConnectionTheCupGivesTheTime() {
        val machine = FakeMachine(MachineKind.GAGGIMATE)
        val settled = runningShot(machine)
        settled.run(20.0) { it }
        machine.lose(now)
        settled.run(16.0) { 20 + it }
        settled.run(8.0) { 36.0 }
        assertEquals(BrewPhase.FINISHED, settled.phase)
        assertEquals(35.5, settled.elapsed, 1.0)

        // The cup taken away, then ended by hand.
        val byHand = runningShot(machine)
        byHand.run(20.0) { it }
        machine.lose(now)
        byHand.run(5.0) { 20 + it }
        byHand.run(2.0) { 25.0 }
        byHand.run(10.0) { -180.0 }
        byHand.finish()
        assertEquals(24.5, byHand.elapsed, 1.0)
        assertEquals(25.0, byHand.finalWeight, 0.5)
    }

    /** Without a machine nobody says when the pump stops, and a cup that is gone never settles. */
    @Test fun aCupTakenAwayAfterStopNowEndsTheShot() {
        fun shot(): BrewSession = session(null).apply {
            onAutoFinish = { finish() }
            ready(); run(0.5) { 0.0 }; startManually()
        }
        val taken = shot()
        taken.run(24.0) { it * 1.5 }
        assertEquals(true, taken.stopRequested)
        taken.run(1.0) { -182.0 }
        assertEquals(BrewPhase.FINISHED, taken.phase)
        assertEquals(23.5, taken.elapsed, 1.0)
        assertEquals(36.0, taken.finalWeight, 2.0)

        val short = shot()
        short.run(20.0) { minOf(it * 6, 31.0) }
        assertEquals(BrewPhase.FINISHED, short.phase)
        assertEquals(5.0, short.elapsed, 1.0)
        assertEquals(31.0, short.finalWeight, 0.5)
    }

    @Test fun discardingARunningShotStopsThePump() {
        val machine = FakeMachine(MachineKind.GAGGIMATE)
        runningShot(machine).apply { run(5.0) { 0.0 }; discard() }
        assertEquals(listOf("stop", "cancel"), machine.commands)

        machine.commands.clear()
        machine.status = MachineStatus()
        session(machine).apply { ready(); discard() }
        assertEquals(listOf("cancel"), machine.commands)
    }

    /** The one extra tare is used up: another would come with the first pour already in the brewer. */
    @Test fun aFilterBrewIsNotTaredAgainWithWaterInIt() {
        val scale = object : ScaleCommands by FakeScale() { var tares = 0; override fun tare() { tares++ } }
        val filter = RecipeLibrary.parse(File("../../Shared/recipes.json").readText()).first { !it.isEspresso }
        val session = BrewSession(filter, scale, { AppSettings(rinsePaper = false, weighBeansFirst = false) }, {}, clock = { now })
        session.ready()
        session.run(4.0) { 300.0 }
        assertEquals(1, scale.tares)
        session.startManually()
        session.run(5.0) { 300 + it * 5 }
        assertEquals(1, scale.tares)
    }

    @Test fun withoutAScaleALostConnectionEndsTheShotAfter30Seconds() {
        val machine = FakeMachine(MachineKind.GAGGIMATE)
        val session = runningShot(machine, withScale = false)
        session.run(20.0)
        machine.lose(now)
        session.run(29.0)
        assertEquals(BrewPhase.BREWING, session.phase)
        session.run(1.5)
        assertEquals(BrewPhase.FINISHED, session.phase)
        assertEquals(20.0, session.elapsed, 0.001)
    }

    @Test fun theShotGoesOnWhenTheConnectionComesBack() {
        val machine = FakeMachine(MachineKind.GAGGIMATE)
        val session = runningShot(machine, withScale = false)
        session.run(10.0)
        machine.lose(now)
        session.run(7.0)
        machine.pump(true, now)
        session.run(40.0)
        assertEquals(BrewPhase.BREWING, session.phase)
        machine.pump(false, now)
        session.run(3.5)
        assertEquals(BrewPhase.FINISHED, session.phase)
        assertEquals(57.0, session.elapsed, 0.001)
    }

    /** The pump stopped while nobody could tell: the machine is back and idle. */
    @Test fun aMachineThatComesBackIdleEndsTheShot() {
        val machine = FakeMachine(MachineKind.GAGGIMATE)
        val session = runningShot(machine, withScale = false)
        session.run(25.0)
        machine.lose(now)
        session.run(7.0)
        machine.isConnected = true
        session.run(3.5)
        assertEquals(BrewPhase.FINISHED, session.phase)
        assertEquals(25.0, session.elapsed, 0.001)
    }

    /** With a scale the cup says how long coffee still ran. */
    @Test fun aMachineThatComesBackIdleEndsTheShotWhenTheCupStoppedFilling() {
        val machine = FakeMachine(MachineKind.GAGGIMATE)
        val session = runningShot(machine)
        session.run(20.0) { it }
        machine.lose(now)
        session.run(4.0) { 20 + it }
        session.run(4.0) { 24.0 }
        machine.isConnected = true
        session.run(3.5) { 24.0 }
        assertEquals(BrewPhase.FINISHED, session.phase)
        assertEquals(23.0, session.elapsed, 0.3)
    }

    @Test fun aPumpThatStartsAgainKeepsTheShotGoing() {
        val machine = FakeMachine(MachineKind.GAGGIMATE)
        val session = runningShot(machine)
        session.run(8.0) { 0.0 }
        machine.pump(false, now)
        session.run(1.0) { 0.0 }
        machine.pump(true, now)
        session.run(10.0) { it }
        assertEquals(BrewPhase.BREWING, session.phase)
        assertEquals(19.0, session.elapsed, 0.001)
    }

    /** Discarded in the seconds of the last drops: the screen still ticks while it closes. */
    @Test fun aDiscardedShotIsNeverFinished() {
        val machine = FakeMachine(MachineKind.GAGGIMATE)
        val stopped = runningShot(machine)
        stopped.run(5.0) { 0.0 }
        machine.pump(false, now)
        stopped.discard()
        stopped.run(5.0) { 0.0 }
        assertEquals(0, finishes)

        val lost = runningShot(machine, withScale = false)
        lost.run(5.0)
        machine.lose(now)
        lost.discard()
        lost.run(40.0)
        assertEquals(0, finishes)
    }

    @Test fun backToPreparationCancelsThePendingFinish() {
        val machine = FakeMachine(MachineKind.GAGGIMATE)
        val session = runningShot(machine)
        session.run(5.0) { 0.0 }
        machine.pump(false, now)
        session.undoStart()
        session.ready()
        session.startManually()
        session.run(5.0) { 0.0 }
        assertEquals(0, finishes)
        assertEquals(5.0, session.elapsed, 0.001)
    }
}
