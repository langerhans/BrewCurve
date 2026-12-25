package com.brewlog.app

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

    private class FakeScale : ScaleCommands {
        override val isReady = true
        override fun tare() = Unit
        override fun prepareForBrew(recipe: Recipe) = Unit
        override fun prepareForDosing(dose: Double) = Unit
        override fun dosingFinished() = Unit
        override fun brewStarted() = Unit
        override fun brewFinished() = Unit
    }

    private class FakeMachine(override val kind: MachineKind, override var status: MachineStatus = MachineStatus()) : ShotMachine {
        val commands = mutableListOf<String>()
        override val isConnected = true
        override val canControl get() = MachineCapability.START_STOP in kind.capabilities
        override val readsPressure get() = kind != MachineKind.LA_MARZOCCO
        override fun prepareForShot(recipe: Recipe) = Unit
        override fun cancelShot() { commands += "cancel" }
        override fun startShot(ignoreWarnings: Boolean) { commands += "start" }
        override fun stopShot() { commands += "stop" }
        override fun tareScale() = Unit
        override fun onShot(listener: (Boolean, Long) -> Unit): () -> Unit = {}
        override fun onReading(listener: (MachineStatus, Long) -> Unit): () -> Unit = {}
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
}
