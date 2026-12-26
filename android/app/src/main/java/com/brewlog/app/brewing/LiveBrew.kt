package com.brewlog.app.brewing

import android.content.Context
import android.os.PowerManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.brewlog.app.AppContainer
import com.brewlog.app.BrewConfig
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.InputLimits
import com.brewlog.app.domain.SteamAfterShot
import com.brewlog.app.machine.MachineMode
import com.brewlog.app.scale.monotonicMillis
import com.brewlog.app.ui.screens.brewerLabel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/**
 * The brew from "Start brew" until it is saved or discarded. It feeds the [session] (scale, pressure, machine, clock)
 * and saves the result without needing the screen: [BrewService] keeps the app running while you look elsewhere.
 */
class LiveBrew(config: BrewConfig, val session: BrewSession, private val container: AppContainer, private val context: Context) {
    /** Grind and temperature can still be changed until the pour. */
    var config by mutableStateOf(config)

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var detach: () -> Unit = {}
    /** Without it the processor sleeps with the screen off, and the step cues with it. */
    private val wakeLock = context.getSystemService(PowerManager::class.java)
        .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "brewcurve:brew").apply { setReferenceCounted(false) }

    private val forgotten = ForgottenStart()

    /** Discards a brew nobody came back to start. Also asked before each reading: a cup put on much later must not start it. */
    private fun endIfForgotten(): Boolean {
        val over = forgotten.isOver(monotonicMillis(), container.inFront, session.phase, session.state.value.weight)
        if (over) discard()
        return over
    }

    fun start() {
        session.onAutoFinish = { finish() }
        detach = session.attach()
        scope.launch { container.scale.readings.collect { if (!endIfForgotten()) session.ingest(it.grams, it.timeMillis) } }
        // BOOKOO Espresso Monitor: rising pressure starts the shot timer, the readings make the pressure curve.
        scope.launch {
            container.pressure.ready.collectLatest { ready ->
                if (ready) container.pressure.readings.collect { session.monitorReading(it.bar, it.timeMillis) }
            }
        }
        session.prepare()
        scope.launch {
            while (isActive && !endIfForgotten()) {
                session.tick()
                keepAwake(session.phase == BrewPhase.BREWING)
                delay(50)
            }
        }
        // While weighing, the notification follows the scale about once a second.
        scope.launch {
            var shown: NotificationContent? = null
            while (isActive) {
                val content = notificationContent()
                if (content != shown) BrewNotificationManager.show(context, content, brewingFor)
                shown = content
                delay(1_000)
            }
        }
        BrewService.start(context)
    }

    val brewingFor: Double? get() = session.elapsed.takeIf { session.phase == BrewPhase.BREWING }

    fun notificationContent(): NotificationContent {
        val snapshot = session.state.value
        val scaleReady = if (snapshot.phase.isPreparing) container.scale.isReady else snapshot.usesScale
        val title = prepareTitle(snapshot.phase, session.isEspresso, session.followsMachine, scaleReady)
        return NotificationContent(session.recipe.name,
            notificationText(session.recipe, snapshot, title, config.brewerLabel, session.plannedDose), snapshot.phase == BrewPhase.BREWING)
    }

    /** Started by accident: back to Ready, with the dose, the recipe and the gear as they were. */
    fun undoStart() {
        if (container.pressure.isReady) container.pressure.brewFinished()
        session.undoStart()
        container.voice.stop()
    }

    fun discard() {
        if (container.pressure.isReady) container.pressure.brewFinished()
        session.discard()
        container.voice.stop()
        end(savedAs = null)
    }

    fun finish() {
        if (session.phase != BrewPhase.BREWING) return
        if (container.pressure.isReady) container.pressure.brewFinished()
        session.finish()
        val config = config
        val brew = Brew(
            recipeId = session.recipe.id,
            recipeName = session.recipe.name,
            recipe = session.judgedRecipe,
            dose = session.dose,
            targetWater = session.recipe.water,
            finalWeight = session.finalWeight,
            totalTime = session.elapsed,
            waterTemp = if (session.isEspresso) session.shotTemperature(planned = config.waterTemp) else config.waterTemp,
            grindSetting = config.grindText,
            grindValue = config.grindValue,
            brewerId = config.brewer?.id,
            brewerName = config.brewer?.name ?: "",
            grinderId = config.grinder?.id,
            grinderName = config.grinder?.name ?: "",
            grinderSpec = config.grinder?.grinder,
            filterId = config.filter?.id,
            filterName = config.filter?.name ?: "",
            filterFlow = config.filter?.filterFlow,
            filterIdealRoast = config.filter?.idealRoast,
            beanId = config.beanId,
            usedScale = session.usesScale,
            waterId = config.water?.id,
            waterName = config.water?.name ?: "",
        )
        container.repository.saveNewBrew(brew, if (session.usesScale) session.recordedSamples() else emptyList(), session.recordedMachineSamples())
        container.syncAfterBrew()
        ReviewReminder.schedule(context, brew.id, brew.recipeName, container.settings.current.reviewReminderMinutes)
        // After a shot: switch the machine to steam for the milk, or ask (Settings → After the shot).
        if (session.isEspresso && container.machine.canSwitchToSteam) {
            when (container.settings.current.steamAfterShot) {
                SteamAfterShot.STEAM -> container.machine.setMode(MachineMode.STEAM)
                SteamAfterShot.ASK -> container.steamPrompt.value = true
                SteamAfterShot.OFF -> Unit
            }
        }
        end(savedAs = brew.id)
    }

    private fun end(savedAs: String?) {
        scope.cancel()
        detach()
        keepAwake(false)
        BrewService.stop(context)
        container.brewEnded(savedAs)
    }

    private fun keepAwake(on: Boolean) {
        if (on == wakeLock.isHeld) return
        if (on) wakeLock.acquire((InputLimits.MAX_BREW_SECONDS * 1000).toLong() + 60_000) else wakeLock.release()
    }
}
