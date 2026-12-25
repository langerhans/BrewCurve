package com.brewlog.app.ui.screens

import androidx.activity.compose.BackHandler
import kotlinx.coroutines.launch
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Fullscreen
import androidx.compose.material.icons.filled.FullscreenExit
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Scale
import androidx.compose.material.icons.filled.SkipNext
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.filled.VerticalAlignBottom
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.brewlog.app.BrewConfig
import com.brewlog.app.LocalContainer
import com.brewlog.app.brewing.BrewCue
import com.brewlog.app.brewing.BeanDosing
import com.brewlog.app.brewing.BrewPhase
import com.brewlog.app.brewing.BrewSession
import com.brewlog.app.brewing.BrewSnapshot
import com.brewlog.app.machine.MachineConnection
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.RecipeStep
import com.brewlog.app.domain.ValveState
import com.brewlog.app.domain.fmt1
import com.brewlog.app.domain.grams
import com.brewlog.app.domain.grams1
import com.brewlog.app.domain.mmss
import com.brewlog.app.domain.scaleReadout
import com.brewlog.app.ui.Routes
import com.brewlog.app.ui.components.BrewCard
import com.brewlog.app.ui.components.BrewChart
import com.brewlog.app.ui.components.Carafe
import com.brewlog.app.ui.components.PressureChart
import com.brewlog.app.ui.components.WindowShape
import com.brewlog.app.ui.components.rememberTabletopHinge
import com.brewlog.app.ui.components.rememberWindowShape
import com.brewlog.app.ui.components.color
import com.brewlog.app.ui.components.StartLights
import com.brewlog.app.ui.components.PourPattern
import com.brewlog.app.domain.startLights
import com.brewlog.app.domain.pourStyle
import com.brewlog.app.domain.isPourTime
import com.brewlog.app.domain.StartLightState
import com.brewlog.app.brewing.isPreparing
import com.brewlog.app.analysis.PressureFocus
import com.brewlog.app.analysis.PressureZone
import com.brewlog.app.domain.PressureSample
import com.brewlog.app.domain.num1
import com.brewlog.app.domain.tr
import com.brewlog.app.ui.components.icon
import com.brewlog.app.ui.theme.GoodGreen
import com.brewlog.app.ui.theme.WarnOrange
import com.brewlog.app.ui.theme.RoundedFont
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlin.math.ceil

private val tabular = TextStyle(fontFamily = RoundedFont, fontFeatureSettings = "tnum")

@Composable
fun LiveBrewScreen(nav: NavHostController) {
    val container = LocalContainer.current
    val active = container.activeBrew
    if (active == null) {
        // Only from here: after a discard this screen is already closing, and going back again would leave none.
        LaunchedEffect(Unit) { if (nav.currentDestination?.route == Routes.LIVE) nav.popBackStack() }
        return
    }
    val session = active.second
    // Grind and temperature can still be changed until the pour.
    var config by remember(session) { mutableStateOf(active.first) }
    val snapshot by session.state.collectAsStateWithLifecycle()
    val settings by container.settings.settings.collectAsStateWithLifecycle()
    val scaleReady by container.scale.ready.collectAsStateWithLifecycle()
    val pressureReady by container.pressure.ready.collectAsStateWithLifecycle()
    val currentPressure by container.pressure.pressure.collectAsStateWithLifecycle()
    var confirmDiscard by remember { mutableStateOf(false) }
    var showLandscape by remember { mutableStateOf(false) }
    // The best cup so far with this recipe and bean, drawn next to the live curve.
    val bestCurve = remember(session) {
        val recipe = config.recipe
        com.brewlog.app.analysis.BestCup.pick(container.repository.data.value.brews, recipe.id, config.beanId, recipe.water)?.let {
            com.brewlog.app.analysis.BestCup.curve(
                com.brewlog.app.analysis.WeightCleanup.despiked(container.repository.samples(it.id)), it.targetWater, recipe.water)
        } ?: emptyList()
    }
    val appContext = androidx.compose.ui.platform.LocalContext.current.applicationContext

    fun close() {
        if (pressureReady) container.pressure.brewFinished()
        session.discard()
        container.voice.stop()
        container.activeBrew = null
        nav.popBackStack()
    }

    // Started by accident: back to Ready, with the dose, the recipe and the gear as they were.
    fun undoStart() {
        if (pressureReady) container.pressure.brewFinished()
        session.undoStart()
        container.voice.stop()
        container.haptics.tap()
    }

    fun finish() {
        if (session.phase != BrewPhase.BREWING) return
        if (pressureReady) container.pressure.brewFinished()
        session.finish()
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
        com.brewlog.app.brewing.ReviewReminder.schedule(appContext, brew.id, brew.recipeName,
            container.settings.current.reviewReminderMinutes)
        container.activeBrew = null
        // After a shot: switch the machine to steam for the milk, or ask (Settings → After the shot).
        if (session.isEspresso && container.machine.canSwitchToSteam) {
            when (container.settings.current.steamAfterShot) {
                com.brewlog.app.domain.SteamAfterShot.STEAM -> container.machine.setMode(com.brewlog.app.machine.MachineMode.STEAM)
                com.brewlog.app.domain.SteamAfterShot.ASK -> container.steamPrompt.value = true
                com.brewlog.app.domain.SteamAfterShot.OFF -> Unit
            }
        }
        nav.navigate(Routes.brewDetail(brew.id, isNew = true)) { popUpTo(Routes.LIVE) { inclusive = true } }
    }

    LaunchedEffect(session) {
        session.onAutoFinish = { finish() }
        session.prepare()
        container.scale.readings.collect { session.ingest(it.grams, it.timeMillis) }
    }
    // BOOKOO Espresso Monitor: rising pressure starts the shot timer, the readings make the pressure curve.
    LaunchedEffect(session, pressureReady) {
        if (pressureReady) container.pressure.readings.collect { session.monitorReading(it.bar, it.timeMillis) }
    }
    // GaggiMate: the shot follows the machine's pump.
    DisposableEffect(session) {
        val detach = session.attach()
        onDispose { detach() }
    }
    LaunchedEffect(session) {
        while (isActive) {
            session.tick()
            delay(50)
        }
    }
    val view = LocalView.current
    DisposableEffect(settings.keepAwake) {
        view.keepScreenOn = settings.keepAwake
        onDispose { view.keepScreenOn = false }
    }
    val context = androidx.compose.ui.platform.LocalContext.current
    // From "Start brew" on, not only once the timer runs. While weighing it follows the scale about once a second.
    var beansShown by remember { mutableStateOf(0.0) }
    LaunchedEffect(session) {
        while (isActive) {
            beansShown = session.state.value.let { if (it.phase == BrewPhase.DOSING) it.weight else 0.0 }
            delay(1_000)
        }
    }
    LaunchedEffect(snapshot.phase, snapshot.elapsed.toLong(), snapshot.currentStepIndex, scaleReady, fmt1(beansShown)) {
        if (snapshot.phase == BrewPhase.FINISHED) {
            com.brewlog.app.brewing.BrewNotificationManager.dismiss(context)
        } else {
            val title = com.brewlog.app.brewing.prepareTitle(snapshot.phase, session.isEspresso, session.followsMachine,
                if (snapshot.phase.isPreparing) scaleReady else snapshot.usesScale)
            com.brewlog.app.brewing.BrewNotificationManager.show(context, session.recipe,
                com.brewlog.app.brewing.notificationText(session.recipe, snapshot, title, config.brewerLabel, session.plannedDose),
                brewingFor = snapshot.elapsed.takeIf { snapshot.phase == BrewPhase.BREWING })
        }
    }
    DisposableEffect(Unit) {
        onDispose {
            com.brewlog.app.brewing.BrewNotificationManager.dismiss(context)
        }
    }

    // Turning the phone during a brew opens the charts full screen (Settings → Landscape chart).
    // An unfolded phone has the room for the charts anyway.
    val hinge = rememberTabletopHinge()
    val shape = rememberWindowShape(hinge)
    val landscapeChart = settings.landscapeChart && shape == WindowShape.PHONE
    val brewingOrDone = snapshot.phase == BrewPhase.BREWING || snapshot.phase == BrewPhase.FINISHED
    DisposableEffect(landscapeChart, brewingOrDone, showLandscape) {
        val listener = object : android.view.OrientationEventListener(context) {
            override fun onOrientationChanged(angle: Int) {
                if (angle == ORIENTATION_UNKNOWN) return
                if (!showLandscape && landscapeChart && brewingOrDone && (angle in 60..120 || angle in 240..300)) showLandscape = true
            }
        }
        if (landscapeChart && brewingOrDone && !showLandscape) listener.enable()
        onDispose { listener.disable() }
    }
    if (showLandscape && shape == WindowShape.PHONE) {
        LandscapeChart(snapshot, session, container.machine, container.pressure, bestCurve) { showLandscape = false }
    }

    BackHandler {
        if (snapshot.phase == BrewPhase.BREWING) confirmDiscard = true else close()
    }

    // The parts of the screen, arranged below to suit the window.
    val header: @Composable () -> Unit = {
        Header(config, session.recipe, snapshot.weighedDose ?: config.dose, snapshot.usesScale && scaleReady, pressureLive = pressureReady,
            weight = snapshot.weight.takeIf { snapshot.phase.isPreparing && snapshot.phase != BrewPhase.DOSING && scaleReady }) { if (snapshot.phase == BrewPhase.BREWING) confirmDiscard = true else close() }
    }
    // [large]: with room to spare, to read from across the counter.
    val readouts: @Composable (large: Boolean) -> Unit = { large ->
        if (snapshot.phase.isPreparing) {
            // Nothing to time yet: the brewer and what to do with it take the place of the readouts.
            PrepareCard(config, session, snapshot, scaleReady, rinses = settings.rinsePaper, weighsBeans = settings.weighBeansFirst,
                machineSetsTemperature = session.isEspresso && container.machine.isConnected && container.machine.status.targetTemperature != null,
                onConfig = { new ->
                    // Also on the Brew tab, for the next brew.
                    val setup = if (session.isEspresso) container.espressoSetup else container.setup
                    if (new.waterTemp != config.waterTemp) setup.waterTemp = new.waterTemp
                    if (new.grindText != config.grindText) setup.grindText = new.grindText
                    if (new.grindValue != config.grindValue) setup.setGrind(new.grindValue)
                    config = new
                    container.activeBrew = new to session
                })
        } else if (session.isEspresso) {
            ShotReadouts(snapshot, session.recipe, container.machine, container.pressure,
                focus = session.pressureFocus, fromSensor = session.pressureFromSensor)
            if (snapshot.stopRequested) {
                Spacer(Modifier.height(8.dp))
                StopNowBanner()
            }
        } else {
            Readouts(snapshot, config, session.recipe, pressureReady = pressureReady, pressureBar = currentPressure, large = large)
        }
    }
    val step: @Composable () -> Unit = {
        when (snapshot.phase) {
            BrewPhase.RINSING, BrewPhase.DOSING, BrewPhase.PREPARING -> if (session.isEspresso) ShotPreparation()
            BrewPhase.ARMED -> ArmedCard(snapshot, session.recipe.steps.firstOrNull(), session, container.machine)
            else -> ActiveStepCard(snapshot, session, config.recipeDose)
        }
    }
    val controls: @Composable () -> Unit = {
        Controls(
            snapshot,
            onRinseDone = {
                session.rinseDone()
                container.haptics.tap()
            },
            canWeighBeans = session.canWeighBeans && snapshot.weighedDose == null,
            onWeighBeans = { session.weighBeans(); container.haptics.tap() },
            // Tare before the pour: rinsing, weighing the beans, preparing and waiting for the pour (not while brewing).
            canTare = when (snapshot.phase) {
                BrewPhase.RINSING, BrewPhase.PREPARING, BrewPhase.DOSING -> scaleReady
                BrewPhase.ARMED -> snapshot.usesScale
                else -> false
            },
            onTare = { session.tare(); container.haptics.tap() },
            onSkipDosing = { session.skipDosing() },
            onBack = { session.stepBack(); container.haptics.tap() },
            onReady = {
                session.ready()
                container.haptics.tap()
            },
            espresso = session.isEspresso,
            onStart = { if (session.isEspresso) session.startShot() else session.startManually() },
            onUndoStart = { undoStart() },
            onFinish = { finish() },
        )
    }
    val plan: @Composable (Modifier) -> Unit = { modifier ->
        // In the tall column of an unfolded phone two steps shouldn't drift to its ends.
        val maxRow = if (shape == WindowShape.PHONE) androidx.compose.ui.unit.Dp.Infinity else 120.dp
        if (brewingOrDone) PlanRows(session.recipe.steps, modifier, maxRow, current = snapshot.currentStepIndex ?: -1)
        else RecipePlan(session.recipe.steps, session.recipe.dose, config.recipeDose, modifier, maxRow)
    }
    val screen = Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)
    val gap = Arrangement.spacedBy(12.dp)
    when (shape) {
        WindowShape.PHONE -> Column(screen.systemBarsPadding().padding(horizontal = 16.dp), verticalArrangement = gap) {
            header()
            readouts(false)
            step()
            if (brewingOrDone) {
                // The charts take the room that is left, so the screen never runs past its edges.
                BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()) {
                    LiveCharts(snapshot, session, height = maxHeight, bestCup = bestCurve)
                    if (landscapeChart) {
                        IconButton(onClick = { showLandscape = true }, modifier = Modifier.align(Alignment.TopEnd).size(32.dp)) {
                            Icon(Icons.Filled.Fullscreen, contentDescription = tr("Chart full screen"))
                        }
                    }
                }
                StepsStrip(config, session.recipe, snapshot)
            } else {
                plan(Modifier.weight(1f))
            }
            controls()
            Spacer(Modifier.height(4.dp))
        }
        // What to do now on the left, the curve and the whole recipe on the right.
        WindowShape.WIDE -> Column(screen.systemBarsPadding().padding(horizontal = 16.dp), verticalArrangement = gap) {
            header()
            Row(Modifier.weight(1f).fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                Column(Modifier.weight(1f).fillMaxHeight(), verticalArrangement = gap) {
                    BoxWithConstraints(Modifier.weight(1f)) {
                        val large = maxHeight >= 540.dp
                        Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = gap) {
                            readouts(large)
                            step()
                        }
                    }
                    controls()
                }
                Column(Modifier.weight(1f).fillMaxHeight(), verticalArrangement = gap) {
                    if (brewingOrDone) {
                        BoxWithConstraints(Modifier.weight(if (session.pressureFocus) 2f else 1f).fillMaxWidth()) {
                            LiveCharts(snapshot, session, height = maxHeight, bestCup = bestCurve)
                        }
                    }
                    plan(Modifier.weight(1f))
                }
            }
            Spacer(Modifier.height(4.dp))
        }
        // Standing on the table: the numbers and the curve on the upright half, the step and the buttons on the lying one.
        WindowShape.TABLETOP -> Column(screen.padding(horizontal = 16.dp)) {
            Column(Modifier.height(hinge?.top ?: 0.dp).statusBarsPadding(), verticalArrangement = gap) {
                header()
                if (brewingOrDone) NumbersAndCharts(snapshot, session, container.machine, container.pressure, bestCurve, Modifier.weight(1f), large = true)
                else Box(Modifier.weight(1f).verticalScroll(rememberScrollState())) { readouts(false) }
            }
            Spacer(Modifier.height(hinge?.let { it.bottom - it.top } ?: 0.dp))
            Row(Modifier.weight(1f).navigationBarsPadding().padding(vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                Column(Modifier.weight(1f).fillMaxHeight(), verticalArrangement = gap) {
                    Column(Modifier.weight(1f).verticalScroll(rememberScrollState()), verticalArrangement = gap) {
                        if (snapshot.stopRequested) StopNowBanner()
                        step()
                    }
                    controls()
                }
                plan(Modifier.weight(1f).fillMaxHeight())
            }
        }
    }

    if (session.isEspresso) MachineWarningDialog()
    if (confirmDiscard) {
        AlertDialog(
            onDismissRequest = { confirmDiscard = false },
            title = { Text(tr("Discard this brew?")) },
            confirmButton = { TextButton(onClick = { confirmDiscard = false; close() }) { Text(tr("Discard"), color = Color(0xFFFF3B30)) } },
            dismissButton = {
                TextButton(onClick = { confirmDiscard = false; undoStart() }) { Text(tr("Back to preparation")) }
                TextButton(onClick = { confirmDiscard = false }) { Text(tr("Keep brewing")) }
            },
        )
    }
}

@Composable
private fun Header(config: BrewConfig, recipe: com.brewlog.app.domain.Recipe, dose: Double, scaleLive: Boolean, pressureLive: Boolean = false, weight: Double? = null, onClose: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(top = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        IconButton(onClick = onClose, modifier = Modifier.clip(CircleShape).background(MaterialTheme.colorScheme.surfaceVariant)) {
            Icon(Icons.Filled.Close, contentDescription = tr("Close"))
        }
        Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(recipe.name, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text("${dose.grams1()} : ${recipe.water.grams()} · ${config.waterTemp.toInt()} °C",
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Column(horizontalAlignment = Alignment.End) {
          Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.End) {
            if (pressureLive) {
                Box(Modifier.size(8.dp).clip(CircleShape).background(Color(0xFFFF9800)))
                Spacer(Modifier.width(4.dp))
                Icon(Icons.Filled.Speed, contentDescription = tr("Pressure monitor connected"), modifier = Modifier.size(16.dp), tint = Color(0xFFFF9800))
                Spacer(Modifier.width(8.dp))
            }
            Box(Modifier.size(8.dp).clip(CircleShape).background(if (scaleLive) GoodGreen else MaterialTheme.colorScheme.onSurfaceVariant))
            Spacer(Modifier.width(4.dp))
            Icon(Icons.Filled.Scale, null, Modifier.size(16.dp))
          }
          if (weight != null) {
              Text("${weight.scaleReadout()} g", style = MaterialTheme.typography.labelLarge.merge(tabular), fontWeight = FontWeight.SemiBold, maxLines = 1)
          }
        }
    }
}

@Composable
private fun Readouts(
    snapshot: BrewSnapshot,
    config: BrewConfig,
    recipe: com.brewlog.app.domain.Recipe,
    pressureReady: Boolean = false,
    pressureBar: Double = 0.0,
    large: Boolean = false,
) {
    if (large && !pressureReady) {
        val late = snapshot.phase == BrewPhase.BREWING && snapshot.elapsed >= recipe.targetTime
        val target = snapshot.activeTarget
        HugeNumber(tr("TIME"), snapshot.elapsed.mmss(), tr("target {time}", "time" to recipe.targetTime.mmss()), if (late) WarnOrange else MaterialTheme.colorScheme.onSurfaceVariant)
        if (snapshot.usesScale) HugeNumber(tr("WEIGHT"), maxOf(snapshot.weight, 0.0).scaleReadout(), "${num1(maxOf(snapshot.flowRate, 0.0))} g/s")
        else HugeNumber(tr("WEIGHT"), target?.let { "→${it.toInt()}" } ?: "–", tr("no scale"))
        return
    }
    val fontSize = if (pressureReady) 38.sp else 54.sp
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        Column(Modifier.weight(1f)) {
            Text(tr("TIME"), style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(snapshot.elapsed.mmss(), fontSize = fontSize, fontWeight = FontWeight.SemiBold, style = tabular, maxLines = 1)
            val late = snapshot.phase == BrewPhase.BREWING && snapshot.elapsed >= recipe.targetTime
            Text(tr("target {time}", "time" to recipe.targetTime.mmss()), style = MaterialTheme.typography.bodySmall,
                color = if (late) WarnOrange else MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (pressureReady) {
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                Text(tr("PRESSURE"), style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.SemiBold, color = Color(0xFFFF9800))
                Text(num1(pressureBar), fontSize = fontSize, fontWeight = FontWeight.SemiBold, style = tabular, color = Color(0xFFFF9800), maxLines = 1)
                Text("bar", style = MaterialTheme.typography.bodySmall, color = Color(0xFFFF9800))
            }
        }
        Column(Modifier.weight(1f), horizontalAlignment = Alignment.End) {
            Text(tr("WEIGHT"), style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (snapshot.usesScale) {
                Text(maxOf(snapshot.weight, 0.0).scaleReadout(), fontSize = fontSize, fontWeight = FontWeight.SemiBold, style = tabular, maxLines = 1)
                Text("${num1(maxOf(snapshot.flowRate, 0.0))} g/s", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            } else {
                Text(snapshot.activeTarget?.let { "→${it.toInt()}" } ?: "–", fontSize = fontSize, fontWeight = FontWeight.SemiBold, style = tabular)
                Text(tr("no scale"), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

/** One number across the whole column. */
@Composable
private fun HugeNumber(title: String, value: String, detail: String, detailColor: Color = MaterialTheme.colorScheme.onSurfaceVariant) {
    Column(Modifier.fillMaxWidth()) {
        Row(Modifier.fillMaxWidth()) {
            Text(title, Modifier.weight(1f), style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.SemiBold,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(detail, style = MaterialTheme.typography.titleMedium.merge(tabular), color = detailColor)
        }
        Text(value, fontSize = 92.sp, lineHeight = 100.sp, fontWeight = FontWeight.SemiBold, style = tabular, maxLines = 1)
    }
}

@Composable
private fun ShotReadouts(
    snapshot: BrewSnapshot,
    recipe: com.brewlog.app.domain.Recipe,
    machine: com.brewlog.app.machine.MachineManager,
    monitor: com.brewlog.app.scale.PressureManager,
    modifier: Modifier = Modifier,
    focus: Boolean = false,
    fromSensor: Boolean = false,
) {
    val monitorReady by monitor.ready.collectAsStateWithLifecycle()
    val monitorPressure by monitor.pressure.collectAsStateWithLifecycle()
    val machineState by machine.state.collectAsStateWithLifecycle()
    val isMachineConnected = machineState.connection == MachineConnection.CONNECTED

    val livePressure: Double? = when {
        snapshot.phase == BrewPhase.BREWING && snapshot.currentPressure != null -> snapshot.currentPressure
        machine.readsPressure -> if (isMachineConnected) machineState.status.pressure else null
        else -> if (monitorReady) monitorPressure else null
    }
    val zone = PressureFocus.zone(livePressure, recipe.pressure)

    val liveTemperature: Double? = snapshot.currentTemperature
        ?: (if (isMachineConnected) machineState.status.temperature else null)

    val late = snapshot.phase == BrewPhase.BREWING && snapshot.elapsed >= recipe.targetTime
    val timeColor = if (late) WarnOrange else MaterialTheme.colorScheme.onSurface
    val weightText = if (snapshot.usesScale) maxOf(snapshot.weight, 0.0).scaleReadout() else "–"

    Column(modifier = modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(if (focus) 6.dp else 10.dp)) {
        when {
            focus && fromSensor -> {
                // Pressure set by hand (sensor): the pressure is what matters, big in the middle.
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Bottom) {
                    Compact(tr("TIME"), snapshot.elapsed.mmss(), timeColor, Modifier.weight(1f))
                    Compact(tr("WEIGHT"), if (snapshot.usesScale) "$weightText g" else "–", MaterialTheme.colorScheme.onSurface,
                        Modifier.weight(1f), end = true)
                }
                androidx.compose.material3.Surface(
                    shape = RoundedCornerShape(18.dp),
                    color = zone.color().copy(alpha = 0.1f),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Column(Modifier.padding(vertical = 4.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                        Row(verticalAlignment = Alignment.Bottom) {
                            Text(livePressure?.let { num1(maxOf(it, 0.0)) } ?: "–", fontSize = 76.sp, fontWeight = FontWeight.Bold,
                                style = tabular, color = zone.color(), maxLines = 1)
                            Text(" bar", style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.SemiBold,
                                color = zone.color(), modifier = Modifier.padding(bottom = 12.dp))
                        }
                        Text(pressureCaption(livePressure, recipe.pressure, zone, snapshot.peakPressure),
                            style = MaterialTheme.typography.titleSmall.merge(tabular), fontWeight = FontWeight.SemiBold,
                            color = if (zone == PressureZone.NO_TARGET) MaterialTheme.colorScheme.onSurfaceVariant else zone.color())
                    }
                }
            }
            focus -> {
                // The machine measures (and controls) the pressure: weight and pressure side by side.
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Bottom) {
                    Compact(tr("TIME"), snapshot.elapsed.mmss(), timeColor, Modifier.weight(1f))
                    Text(tr("target {time}", "time" to recipe.targetTime.mmss()), style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    HalfCard(tr("WEIGHT"), weightText, "g", if (snapshot.usesScale) tr("of {amount}", "amount" to recipe.water.grams()) else tr("no scale"),
                        null, Modifier.weight(1f))
                    HalfCard(tr("PRESSURE"), livePressure?.let { num1(maxOf(it, 0.0)) } ?: "–", "bar",
                        pressureCaption(livePressure, recipe.pressure, zone, snapshot.peakPressure, short = true),
                        zone.color(), Modifier.weight(1f))
                }
            }
            else -> {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Bottom) {
                    Column(Modifier.weight(1f)) {
                        Text(tr("TIME"), style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Text(snapshot.elapsed.mmss(), fontSize = 54.sp, fontWeight = FontWeight.SemiBold, style = tabular, maxLines = 1)
                        Text(tr("target {time}", "time" to recipe.targetTime.mmss()), style = MaterialTheme.typography.bodySmall,
                            color = if (late) WarnOrange else MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    Column(Modifier.weight(1f), horizontalAlignment = Alignment.End) {
                        Text(tr("WEIGHT"), style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Text(weightText, fontSize = 54.sp, fontWeight = FontWeight.SemiBold, style = tabular, maxLines = 1)
                        Text(if (snapshot.usesScale) tr("of {amount}", "amount" to recipe.water.grams()) else tr("no scale"), style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                if (snapshot.usesScale) {
                    // The flow big and in the flow colour of the charts, with the recipe's target range.
                    androidx.compose.material3.Surface(shape = RoundedCornerShape(12.dp), color = MaterialTheme.colorScheme.secondary.copy(alpha = 0.1f), modifier = Modifier.fillMaxWidth()) {
                        Row(Modifier.padding(horizontal = 12.dp, vertical = 4.dp), verticalAlignment = Alignment.Bottom) {
                            Text(tr("FLOW") + " ", style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.SemiBold,
                                color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(bottom = 8.dp))
                            Text(num1(maxOf(snapshot.flowRate, 0.0)), fontSize = 34.sp, fontWeight = FontWeight.SemiBold, style = tabular, color = MaterialTheme.colorScheme.secondary)
                            Text(" g/s", style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.secondary, modifier = Modifier.padding(bottom = 6.dp))
                            Spacer(Modifier.weight(1f))
                            if (recipe.flowMax > 0) {
                                Text(tr("target {from}–{to} g/s", "from" to com.brewlog.app.ui.components.flowLabel(recipe.flowMin),
                                    "to" to com.brewlog.app.ui.components.flowLabel(recipe.flowMax)),
                                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.padding(bottom = 8.dp))
                            }
                        }
                    }
                }
            }
        }

        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (focus && fromSensor && snapshot.usesScale) {
                ReadoutTile(title = tr("Flow"), value = "${num1(maxOf(snapshot.flowRate, 0.0))} g/s", color = MaterialTheme.colorScheme.secondary, modifier = Modifier.weight(1f))
            }
            ReadoutTile(
                title = tr("Ratio|short"),
                value = snapshot.liveRatio?.let { "1:${num1(it)}" } ?: "–",
                modifier = Modifier.weight(1f),
            )
            if (!focus && (monitorReady || (isMachineConnected && machineState.status.hasPressure != false))) {
                ReadoutTile(
                    title = tr("Pressure"),
                    value = livePressure?.let { "${num1(it)} bar" } ?: "–",
                    detail = if (snapshot.peakPressure > 0) tr("peak {pressure}", "pressure" to num1(snapshot.peakPressure)) else null,
                    color = zone.color(),
                    modifier = Modifier.weight(1f),
                )
            }
            if (isMachineConnected) {
                ReadoutTile(
                    title = tr("Temp"),
                    value = liveTemperature?.let { "${it.toInt()} °C" } ?: "–",
                    modifier = Modifier.weight(1f),
                )
            }
            ReadoutTile(
                title = tr("First drops|short"),
                value = snapshot.firstDropsTime?.let { "${it.toInt()} s" } ?: "–",
                modifier = Modifier.weight(1f),
            )
        }
    }
}

/** "target 9.0 bar · 0.4 low" / "· on target" / "· 0.6 high", or the peak without a target. */
private fun pressureCaption(pressure: Double?, target: Double?, zone: PressureZone, peak: Double, short: Boolean = false): String {
    val unit = if (short) "" else " bar"
    if (pressure == null || target == null || zone == PressureZone.NO_TARGET) {
        return if (peak > 0) tr("peak {pressure}", "pressure" to num1(peak) + unit) else " "
    }
    val goal = num1(target) + unit
    return when (zone) {
        PressureZone.LOW -> tr("target {pressure} · {difference} low", "pressure" to goal, "difference" to num1(target - pressure))
        PressureZone.HIGH -> tr("target {pressure} · {difference} high", "pressure" to goal, "difference" to num1(pressure - target))
        else -> tr("target {pressure} · on target", "pressure" to goal)
    }
}

@Composable
private fun Compact(title: String, value: String, color: Color, modifier: Modifier = Modifier, end: Boolean = false) {
    Column(modifier, horizontalAlignment = if (end) Alignment.End else Alignment.Start) {
        Text(title, style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value, fontSize = 26.sp, fontWeight = FontWeight.SemiBold, style = tabular, color = color, maxLines = 1)
    }
}

/** One of the two big numbers side by side (weight | pressure), on a tinted card. */
@Composable
private fun HalfCard(title: String, value: String, unit: String, detail: String, tint: Color?, modifier: Modifier = Modifier) {
    androidx.compose.material3.Surface(
        modifier = modifier,
        shape = RoundedCornerShape(16.dp),
        color = tint?.copy(alpha = 0.1f) ?: MaterialTheme.colorScheme.surfaceVariant,
    ) {
        Column(Modifier.padding(horizontal = 12.dp, vertical = 6.dp)) {
            Text(title, style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Row(verticalAlignment = Alignment.Bottom) {
                Text(value, fontSize = 48.sp, fontWeight = FontWeight.Bold, style = tabular, color = tint ?: MaterialTheme.colorScheme.onSurface, maxLines = 1)
                Text(" $unit", style = MaterialTheme.typography.titleMedium, color = tint ?: MaterialTheme.colorScheme.onSurface,
                    modifier = Modifier.padding(bottom = 8.dp))
            }
            Text(detail, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold,
                color = tint ?: MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
        }
    }
}

/** The live charts in the height that is left: the pressure graph first with the pressure view. */
@Composable
private fun LiveCharts(snapshot: BrewSnapshot, session: BrewSession, height: androidx.compose.ui.unit.Dp,
                       bestCup: List<com.brewlog.app.domain.WeightSample>) {
    val pressure = remember(snapshot.machineSamples) { snapshot.machineSamples.map { PressureSample(it.t, it.p) } }
    val chrome = 44.dp
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        when {
            session.pressureFocus && session.pressureFromSensor ->
                PressureChart(pressure, session.recipe.pressure, currentTime = snapshot.chartTime,
                    height = maxOf(height - chrome, 60.dp), emphasis = true)
            session.pressureFocus -> {
                val plots = maxOf(height - chrome * 2, 100.dp)
                PressureChart(pressure, session.recipe.pressure, currentTime = snapshot.chartTime, height = plots * 0.55f, emphasis = true)
                BrewChart(snapshot.samples, session.recipe, currentTime = snapshot.chartTime, height = plots * 0.45f, reference = bestCup)
            }
            else -> BrewChart(snapshot.samples, session.recipe, currentTime = snapshot.chartTime,
                height = minOf(maxOf(height - chrome, 60.dp), 320.dp), pressureSamples = pressure, reference = bestCup)
        }
    }
}

/**
 * The live charts full screen in landscape: opened with the button on the charts or by turning the phone
 * (Settings → Landscape chart). Closes with the button or by turning the phone back.
 */
@Composable
private fun LandscapeChart(
    snapshot: BrewSnapshot,
    session: BrewSession,
    machine: com.brewlog.app.machine.MachineManager,
    monitor: com.brewlog.app.scale.PressureManager,
    bestCup: List<com.brewlog.app.domain.WeightSample>,
    onClose: () -> Unit,
) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val activity = context as? android.app.Activity
    var sawLandscape by remember { mutableStateOf(false) }
    DisposableEffect(Unit) {
        activity?.requestedOrientation = android.content.pm.ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        val listener = object : android.view.OrientationEventListener(context) {
            override fun onOrientationChanged(angle: Int) {
                if (angle == ORIENTATION_UNKNOWN) return
                if (angle in 60..120 || angle in 240..300) sawLandscape = true
                if (sawLandscape && (angle < 25 || angle > 335)) onClose()
            }
        }
        listener.enable()
        onDispose {
            listener.disable()
            activity?.requestedOrientation = android.content.pm.ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        }
    }
    androidx.compose.ui.window.Dialog(
        onDismissRequest = onClose,
        properties = androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false),
    ) {
        Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).padding(12.dp)) {
            NumbersAndCharts(snapshot, session, machine, monitor, bestCup)
            if (!session.isEspresso && snapshot.phase == BrewPhase.BREWING) {
                StartLights(session.recipe.startLights(snapshot.elapsed), Modifier.align(Alignment.TopCenter).fillMaxWidth(0.5f))
            }
            IconButton(onClick = onClose, modifier = Modifier.align(Alignment.TopEnd)) {
                Icon(Icons.Filled.FullscreenExit, contentDescription = tr("Close full screen chart"))
            }
        }
    }
}

/** The numbers large on the left, the charts next to them: full screen in landscape and half folded on the table. */
@Composable
private fun NumbersAndCharts(
    snapshot: BrewSnapshot,
    session: BrewSession,
    machine: com.brewlog.app.machine.MachineManager,
    monitor: com.brewlog.app.scale.PressureManager,
    bestCup: List<com.brewlog.app.domain.WeightSample>,
    modifier: Modifier = Modifier,
    large: Boolean = false,
) {
    val fontSize = if (large && !session.hasPressure) 50.sp else 36.sp
    val monitorReady by monitor.ready.collectAsStateWithLifecycle()
    val monitorPressure by monitor.pressure.collectAsStateWithLifecycle()
    val machineState by machine.state.collectAsStateWithLifecycle()
    val pressure: Double? = snapshot.currentPressure
        ?: if (machine.readsPressure) machineState.status.pressure else if (monitorReady) monitorPressure else null
    val zone = PressureFocus.zone(pressure, session.recipe.pressure)
    BoxWithConstraints(modifier.fillMaxSize()) {
        // Read the constraints here: inside Row/Column they're not in scope.
        val totalWidth = maxWidth
        val h = maxHeight
        Row(Modifier.fillMaxSize(), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            Column(Modifier.width(minOf(totalWidth * 0.28f, 220.dp)), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                BigNumber(tr("TIME"), snapshot.elapsed.mmss(), MaterialTheme.colorScheme.onSurface, fontSize)
                if (snapshot.usesScale) {
                    BigNumber(tr("WEIGHT"), "${maxOf(snapshot.weight, 0.0).scaleReadout()} g", MaterialTheme.colorScheme.onSurface, fontSize)
                    BigNumber(tr("FLOW"), "${num1(maxOf(snapshot.flowRate, 0.0))} g/s", MaterialTheme.colorScheme.secondary, fontSize)
                }
                if (session.hasPressure) BigNumber(tr("PRESSURE"), pressure?.let { "${num1(maxOf(it, 0.0))} bar" } ?: "–", zone.color(), fontSize)
            }
            Box(Modifier.weight(1f).fillMaxSize()) {
                val samples = remember(snapshot.machineSamples) { snapshot.machineSamples.map { PressureSample(it.t, it.p) } }
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (session.hasPressure) {
                        val plots = maxOf(h - 100.dp, 120.dp)
                        PressureChart(samples, session.recipe.pressure, currentTime = snapshot.chartTime,
                            height = plots * (if (session.pressureFocus) 0.6f else 0.4f), emphasis = session.pressureFocus)
                        BrewChart(snapshot.samples, session.recipe, currentTime = snapshot.chartTime,
                            height = plots * (if (session.pressureFocus) 0.4f else 0.6f), reference = bestCup)
                    } else {
                        BrewChart(snapshot.samples, session.recipe, currentTime = snapshot.chartTime, height = maxOf(h - 50.dp, 100.dp), reference = bestCup)
                    }
                }
            }
        }
    }
}

@Composable
private fun BigNumber(title: String, value: String, color: Color, fontSize: androidx.compose.ui.unit.TextUnit = 36.sp) {
    Column {
        Text(title, style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value, fontSize = fontSize, fontWeight = FontWeight.SemiBold, style = tabular, color = color, maxLines = 1)
    }
}

@Composable
private fun ReadoutTile(
    title: String,
    value: String,
    modifier: Modifier = Modifier,
    detail: String? = null,
    color: Color = Color.Unspecified,
) {
    androidx.compose.material3.Surface(
        modifier = modifier,
        shape = RoundedCornerShape(12.dp),
        color = MaterialTheme.colorScheme.surfaceVariant,
    ) {
        Column(Modifier.padding(horizontal = 8.dp, vertical = 6.dp)) {
            Text(title, style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
            Text(value, style = MaterialTheme.typography.titleMedium.merge(tabular), fontWeight = FontWeight.SemiBold, maxLines = 1, color = color)
            Text(detail ?: " ", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
        }
    }
}

@Composable
private fun StopNowBanner(modifier: Modifier = Modifier) {
    androidx.compose.material3.Surface(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(14.dp),
        color = Color(0xFFFF9800),
    ) {
        Row(
            modifier = Modifier.padding(vertical = 12.dp, horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.Center,
        ) {
            Icon(Icons.Filled.Warning, contentDescription = null, tint = Color.White)
            Spacer(Modifier.width(8.dp))
            Text(
                tr("Stop now — target yield reached"),
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.SemiBold,
                color = Color.White,
            )
        }
    }
}

@Composable
private fun ArmedCard(snapshot: BrewSnapshot, first: RecipeStep?, session: BrewSession, machine: com.brewlog.app.machine.MachineManager) {
    val machineState by machine.state.collectAsStateWithLifecycle()
    val transition = rememberInfiniteTransition(label = "pulse")
    val pulse by transition.animateFloat(0.9f, 1.25f, infiniteRepeatable(tween(1100), RepeatMode.Reverse), label = "pulse")
    BrewCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (!session.isEspresso && first != null && first.kind.isPour) PourPattern(first.pourStyle, size = 60.dp)
            else Box(contentAlignment = Alignment.Center) {
                Box(Modifier.size(56.dp).scale(pulse).clip(CircleShape).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.2f)))
                Icon(Icons.Filled.WaterDrop, null, Modifier.size(30.dp), tint = MaterialTheme.colorScheme.primary)
            }
            Spacer(Modifier.width(14.dp))
            Column {
                val title = when {
                    session.isEspresso -> if (session.followsMachine) tr("Start the shot") else tr("Ready for the shot")
                    snapshot.usesScale -> tr("Start pouring")
                    else -> tr("Ready when you are")
                }
                Text(title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                if (first != null) {
                    val how = if (first.kind.isPour && !session.isEspresso) " · ${first.pourStyle.label.inSentence()}" else ""
                    Text(first.headline + how, style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                if (snapshot.usesScale) {
                    val status = when {
                        !snapshot.zeroConfirmed -> tr("Taring…")
                        session.followsMachine -> tr("Timer starts with the pump")
                        else -> tr("Timer starts automatically")
                    }
                    Text(status, style = MaterialTheme.typography.labelMedium,
                        fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.primary)
                }
                // Why the shot doesn't start, e.g. "Start the shot on the machine."
                machineState.notice?.takeIf { session.isEspresso }?.let {
                    Text(it, style = MaterialTheme.typography.bodySmall, color = WarnOrange)
                }
            }
        }
    }
}

@Composable
private fun ActiveStepCard(snapshot: BrewSnapshot, session: BrewSession, recipeDose: Double) {
    val recipe = session.recipe
    // In the seconds before the next pour the scale already tracks its target,
    // so the instruction shows that pour too instead of the finished one.
    val upcomingIndex = snapshot.activePourIndex?.takeIf { it > (snapshot.currentStepIndex ?: -1) }
    val current = (upcomingIndex ?: snapshot.currentStepIndex)?.let { recipe.steps[it] }
    val next = snapshot.nextStepIndex?.let { recipe.steps[it] }
    val flashColor = when (snapshot.flash) {
        BrewCue.TARGET -> GoodGreen
        BrewCue.NEXT_STEP -> MaterialTheme.colorScheme.primary
        BrewCue.FINISH -> MaterialTheme.colorScheme.secondary
        else -> Color.Transparent
    }
    // 3-2-1 before a step. An espresso runs by itself.
    val brewing = snapshot.phase == BrewPhase.BREWING && !session.isEspresso
    val lights = if (brewing) recipe.startLights(snapshot.elapsed) else StartLightState()
    val pourTarget = snapshot.activeTarget
    // Water should be running (or in a moment): then the card shows how to pour.
    val pouring = brewing && current != null && current.kind.isPour &&
        if (snapshot.usesScale && pourTarget != null) snapshot.weight < pourTarget - snapshot.pingLead else recipe.isPourTime(snapshot.elapsed)
    var splashes by remember { mutableStateOf(0) }
    LaunchedEffect(snapshot.flash) { if (snapshot.flash == BrewCue.TARGET) splashes += 1 }
    Box(Modifier.border(if (snapshot.flash != null) 3.dp else 0.dp, flashColor, RoundedCornerShape(20.dp))) {
        BrewCard {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    val upcomingIn = snapshot.timeToNextStep
                    if (upcomingIndex != null && upcomingIn != null) {
                        Text(tr("UP NEXT · IN {seconds} S", "seconds" to maxOf(kotlin.math.ceil(upcomingIn).toInt(), 0)),
                            style = MaterialTheme.typography.labelMedium.merge(tabular), fontWeight = FontWeight.Bold,
                            color = MaterialTheme.colorScheme.primary)
                    }
                    if (current != null) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(current.kind.icon, null, Modifier.size(22.dp))
                            Spacer(Modifier.width(6.dp))
                            Text(current.headline, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                        }
                        current.valve?.let { valve ->
                            val open = valve == ValveState.OPEN
                            Text(if (open) tr("Valve open") else tr("Valve closed"), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold,
                                modifier = Modifier.clip(RoundedCornerShape(50)).background((if (open) GoodGreen else WarnOrange).copy(alpha = 0.18f))
                                    .padding(horizontal = 8.dp, vertical = 3.dp))
                        }
                        if (isAdjusted(session.recipe.dose, recipeDose) && current.kind.isPour) AdjustedBadge(session.recipe.dose)
                        current.note?.let { RecipeNote(current.shownNote ?: it, session.recipe.dose, recipeDose) }
                    }
                    val target = snapshot.activeTarget
                    if (pouring && current != null) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            PourPattern(current.pourStyle)
                            Spacer(Modifier.width(10.dp))
                            Column {
                                Text(current.pourStyle.label, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold)
                                if (snapshot.usesScale && target != null) {
                                    Text(tr("{grams} g to go", "grams" to (target - snapshot.weight).toInt()), color = MaterialTheme.colorScheme.onSurfaceVariant, style = tabular)
                                }
                            }
                        }
                    } else if (snapshot.usesScale && target != null) {
                        val over = snapshot.overpour
                        when {
                            over != null -> Row(verticalAlignment = Alignment.CenterVertically) {
                                Icon(Icons.Filled.Warning, null, Modifier.size(16.dp), tint = WarnOrange)
                                Spacer(Modifier.width(4.dp))
                                Text(tr("Over by {grams} g", "grams" to over.toInt()), color = WarnOrange, fontWeight = FontWeight.SemiBold)
                            }
                            snapshot.weight >= target - snapshot.pingLead -> Row(verticalAlignment = Alignment.CenterVertically) {
                                Icon(Icons.Filled.CheckCircle, null, Modifier.size(16.dp), tint = GoodGreen)
                                Spacer(Modifier.width(4.dp))
                                Text(tr("Target reached, stop pouring"), color = GoodGreen, fontWeight = FontWeight.SemiBold)
                            }
                            else -> Text(tr("{grams} g to go", "grams" to (target - snapshot.weight).toInt()), color = MaterialTheme.colorScheme.onSurfaceVariant, style = tabular)
                        }
                    }
                }
                Spacer(Modifier.width(12.dp))
                val remaining = snapshot.timeToNextStep
                val overtime = if (next == null) snapshot.elapsed - recipe.targetTime else null
                Carafe(
                    level = carafeLevel(snapshot, recipe),
                    flow = if (snapshot.usesScale && snapshot.phase == BrewPhase.BREWING) snapshot.flowRate else 0.0,
                    color = when {
                        !snapshot.usesScale || pourTarget == null -> MaterialTheme.colorScheme.primary
                        snapshot.overpour != null -> WarnOrange
                        snapshot.weight >= pourTarget - snapshot.pingLead -> GoodGreen
                        else -> MaterialTheme.colorScheme.primary
                    },
                    hurry = remaining != null && remaining <= 5,
                    count = lights.count,
                    time = when {
                        remaining != null -> ceil(remaining).mmss()
                        overtime == null -> null
                        overtime >= 0 -> "+${overtime.mmss()}"
                        else -> ceil(-overtime).mmss()
                    },
                    timeIsOver = remaining == null && overtime != null && overtime >= 0,
                    label = next?.let { step -> val t = step.target; if (step.kind.isPour && t != null) "→ ${t.toInt()} g" else step.kind.title } ?: if (session.isEspresso) tr("Yield|short") else tr("Drawdown"),
                    splash = splashes,
                )
            }
        }
        StartLights(lights, Modifier.align(Alignment.TopCenter).padding(horizontal = 20.dp, vertical = 5.dp))
    }
}

/** How full the carafe is: the current pour on the scale. Without a scale, how far the brew is along. */
private fun carafeLevel(snapshot: BrewSnapshot, recipe: com.brewlog.app.domain.Recipe): Float {
    val target = snapshot.activeTarget
    return when {
        !snapshot.usesScale -> snapshot.elapsed / maxOf(recipe.targetTime, 1.0)
        target != null -> (snapshot.weight - snapshot.activePourBase) / maxOf(target - snapshot.activePourBase, 1.0)
        else -> snapshot.weight / maxOf(recipe.water, 1.0)
    }.toFloat()
}

/** What an espresso needs besides the numbers on the card above. */
@Composable
private fun ShotPreparation() {
    BrewCard {
        listOf(tr("Distribute (WDT) and tamp level"), tr("Flush the group head, lock in the portafilter")).forEachIndexed { index, text ->
            Row(Modifier.padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(22.dp).clip(CircleShape).background(MaterialTheme.colorScheme.surfaceVariant), contentAlignment = Alignment.Center) {
                    Text("${index + 1}", style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.Bold)
                }
                Spacer(Modifier.width(10.dp))
                Text(text, style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
}

/**
 * The recipe's steps before the brew, one below the other: time, what to do and the note. The rows share the height that
 * is left on the screen; a long recipe scrolls inside the card.
 */
@Composable
private fun RecipePlan(steps: List<RecipeStep>, dose: Double, recipeDose: Double, modifier: Modifier = Modifier,
                       maxRow: androidx.compose.ui.unit.Dp = androidx.compose.ui.unit.Dp.Infinity) {
    BoxWithConstraints(modifier.fillMaxWidth()) {
        // Only with room for steps below it.
        val explain = isAdjusted(dose, recipeDose) && maxHeight >= 110.dp
        Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (explain) {
                Text(tr("Amounts adjusted to your {dose}. The small text under a step was written for {recipeDose}.",
                    "dose" to dose.grams1(), "recipeDose" to recipeDose.grams1()),
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 4.dp))
            }
            PlanRows(steps, Modifier.weight(1f), maxRow)
        }
    }
}

/** Whether today's amounts differ from the ones the recipe (and its notes) was written with. */
private fun isAdjusted(dose: Double, recipeDose: Double) = recipeDose > 0 && kotlin.math.abs(dose - recipeDose) > 0.05

/** Under the instruction: its amount follows today's dose. */
@Composable
private fun AdjustedBadge(dose: Double) {
    Text(tr("Adjusted to your {dose}", "dose" to dose.grams1()), style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.Bold,
        color = MaterialTheme.colorScheme.primary, maxLines = 1,
        modifier = Modifier.clip(RoundedCornerShape(50)).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.16f))
            .padding(horizontal = 8.dp, vertical = 3.dp))
}

/** The recipe's own words, set apart as a quote so they aren't mistaken for the instruction. */
@Composable
private fun RecipeNote(text: String, dose: Double, recipeDose: Double) {
    val bar = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.35f)
    Column(
        Modifier.drawBehind {
            drawLine(bar, androidx.compose.ui.geometry.Offset(1.dp.toPx(), 0f), androidx.compose.ui.geometry.Offset(1.dp.toPx(), size.height),
                strokeWidth = 2.dp.toPx())
        }.padding(start = 10.dp),
    ) {
        Text(if (isAdjusted(dose, recipeDose)) tr("Recipe text, for {dose}", "dose" to recipeDose.grams1()) else tr("Recipe text"),
            style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.7f))
        Text(text, style = MaterialTheme.typography.bodySmall, fontStyle = androidx.compose.ui.text.font.FontStyle.Italic,
            color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 3)
    }
}

/** [current]: the step that is on while brewing (-1 before the first), null before the brew. */
@Composable
private fun PlanRows(steps: List<RecipeStep>, modifier: Modifier = Modifier,
                     maxRow: androidx.compose.ui.unit.Dp = androidx.compose.ui.unit.Dp.Infinity, current: Int? = null) {
    val list = rememberLazyListState()
    LaunchedEffect(current) { if (current != null) list.animateScrollToItem(maxOf(current - 1, 0)) }
    BoxWithConstraints(modifier.fillMaxWidth()) {
        // Hardly any room (small phone, espresso with its checklist): better nothing than half a row.
        if (maxHeight < 60.dp || steps.isEmpty()) return@BoxWithConstraints
        // While brewing the notes matter more than seeing every step at once.
        val row = maxOf(minOf((maxHeight - 16.dp) / steps.size, maxRow), if (current == null) 46.dp else 64.dp)
        val line = MaterialTheme.colorScheme.primary.copy(alpha = 0.3f)
        val surface = MaterialTheme.colorScheme.surface
        LazyColumn(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(surface),
            state = list,
            contentPadding = androidx.compose.foundation.layout.PaddingValues(vertical = 8.dp),
        ) {
            itemsIndexed(steps) { index, step ->
                val done = current != null && index < current
                val isCurrent = index == current
                val tint = if (done) GoodGreen else MaterialTheme.colorScheme.primary
                Row(Modifier.fillMaxWidth().height(row).padding(horizontal = 8.dp).clip(RoundedCornerShape(14.dp))
                    .background(if (isCurrent) tint.copy(alpha = 0.12f) else Color.Transparent).padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    // The icons sit on one line from the first step to the last.
                    Box(Modifier.width(34.dp).height(row), contentAlignment = Alignment.Center) {
                        Column(Modifier.width(2.dp).height(row)) {
                            Box(Modifier.weight(1f).fillMaxWidth().background(if (index == 0) Color.Transparent else line))
                            Box(Modifier.weight(1f).fillMaxWidth().background(if (index == steps.lastIndex) Color.Transparent else line))
                        }
                        Box(
                            Modifier.size(34.dp).clip(CircleShape).background(surface)
                                .background(tint.copy(alpha = if (isCurrent) 0.35f else 0.18f)),
                            contentAlignment = Alignment.Center,
                        ) { Icon(if (done) Icons.Filled.CheckCircle else step.kind.icon, null, Modifier.size(18.dp), tint = tint) }
                    }
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f)) {
                        Text(step.headline, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold, maxLines = 1)
                        val note = step.shownNote
                        if (note != null && row >= 62.dp) {
                            Text(note, style = MaterialTheme.typography.bodySmall, fontStyle = androidx.compose.ui.text.font.FontStyle.Italic, color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 2, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                        }
                    }
                    Spacer(Modifier.width(8.dp))
                    Text(step.time.mmss(), style = MaterialTheme.typography.titleSmall.merge(tabular),
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
    }
}

@Composable
private fun StepsStrip(config: BrewConfig, recipe: com.brewlog.app.domain.Recipe, snapshot: BrewSnapshot) {
    val listState = rememberLazyListState()
    val current = snapshot.currentStepIndex
    LaunchedEffect(current) { if (current != null) listState.animateScrollToItem(maxOf(current - 1, 0)) }
    LazyRow(state = listState, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        itemsIndexed(recipe.steps) { index, step ->
            val brewing = snapshot.phase == BrewPhase.BREWING || snapshot.phase == BrewPhase.FINISHED
            val done = brewing && current != null && index < current
            val isCurrent = brewing && current == index
            Row(
                Modifier.clip(RoundedCornerShape(12.dp))
                    .background(if (isCurrent) MaterialTheme.colorScheme.primary.copy(alpha = 0.15f) else MaterialTheme.colorScheme.surface)
                    .border(1.5.dp, if (isCurrent) MaterialTheme.colorScheme.primary else Color.Transparent, RoundedCornerShape(12.dp))
                    .padding(horizontal = 10.dp, vertical = 7.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(if (done) Icons.Filled.CheckCircle else step.kind.icon, null, Modifier.size(18.dp),
                    tint = when {
                        done -> GoodGreen
                        isCurrent -> MaterialTheme.colorScheme.primary
                        else -> MaterialTheme.colorScheme.onSurfaceVariant
                    })
                Spacer(Modifier.width(6.dp))
                Column {
                    Text(step.time.mmss(), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text(if (step.kind.isPour) "${(step.target ?: 0.0).toInt()} g" else step.kind.title,
                        style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.SemiBold)
                }
            }
        }
    }
}

@Composable
private fun Controls(
    snapshot: BrewSnapshot,
    onRinseDone: () -> Unit,
    canWeighBeans: Boolean,
    onWeighBeans: () -> Unit,
    canTare: Boolean,
    onTare: () -> Unit,
    onSkipDosing: () -> Unit,
    onBack: () -> Unit,
    onReady: () -> Unit,
    espresso: Boolean,
    onStart: () -> Unit,
    onUndoStart: () -> Unit,
    onFinish: () -> Unit,
) {
    when (snapshot.phase) {
        BrewPhase.RINSING -> {
            TileRow {
                if (canTare) TareTile(onTare)
                ActionTile(tr("Skip rinsing"), Icons.Filled.SkipNext, Modifier.weight(1f), onClick = onRinseDone)
            }
            PrimaryButton(tr("Rinsed"), Icons.Filled.CheckCircle, onClick = onRinseDone)
        }
        BrewPhase.DOSING -> {
            TileRow {
                TareTile(onTare)
                ActionTile(tr("Skip weighing"), Icons.Filled.SkipNext, Modifier.weight(1f), onClick = onSkipDosing)
            }
            PrimaryButton(tr("Ready"), Icons.Filled.CheckCircle, onClick = onReady)
        }
        BrewPhase.PREPARING -> {
            if (canTare || canWeighBeans) {
                TileRow {
                    if (canTare) TareTile(onTare)
                    if (canWeighBeans) ActionTile(tr("Weigh the beans"), Icons.Filled.Scale, Modifier.weight(1f), onClick = onWeighBeans)
                }
            }
            PrimaryButton(tr("Ready"), Icons.Filled.CheckCircle, onClick = onReady)
        }
        BrewPhase.ARMED -> {
            TileRow {
                ActionTile(tr("Back"), Icons.AutoMirrored.Filled.KeyboardArrowLeft, Modifier.weight(1f), onClick = onBack)
                if (canTare) TareTile(onTare)
                if (!espresso && snapshot.usesScale) {
                    ActionTile(tr("Start timer"), Icons.Filled.PlayArrow, Modifier.weight(1f), onClick = onStart)
                }
            }
            if (espresso) PrimaryButton(tr("Start shot"), Icons.Filled.PlayArrow, onClick = onStart)
            else if (!snapshot.usesScale) PrimaryButton(tr("Start timer"), Icons.Filled.PlayArrow, onClick = onStart)
        }
        BrewPhase.BREWING -> Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            // For a brew started by accident. Later the same is behind the X.
            val justStarted = snapshot.elapsed < BrewSession.JUST_STARTED_SECONDS
            val title = if (espresso) tr("Hold to stop · shot done") else tr("Hold to finish · drawdown done")
            if (justStarted) {
                Column(
                    Modifier.clip(RoundedCornerShape(18.dp)).background(MaterialTheme.colorScheme.surfaceVariant)
                        .clickable(onClickLabel = tr("Back to preparation"), onClick = onUndoStart).size(width = 72.dp, height = 58.dp),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
                ) {
                    Icon(Icons.AutoMirrored.Filled.Undo, null, Modifier.size(20.dp))
                    Text(tr("Back"), style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.SemiBold, maxLines = 1)
                }
            }
            Box(Modifier.weight(1f)) {
                // Next to "Back" there is only room for the first half: "Hold to finish".
                StopButton(title = if (justStarted) title.substringBefore(" · ") else title, onFinish = onFinish)
            }
        }
        BrewPhase.FINISHED -> Unit
    }
}

/** The secondary actions above the main button, equally wide. */
@Composable
private fun TileRow(content: @Composable RowScope.() -> Unit) =
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp), content = content)

/** Zeroes the scale before the pour (the cup, the brewer, the portafilter); see `BrewSession.tare()`. */
@Composable
private fun RowScope.TareTile(onClick: () -> Unit) =
    ActionTile(tr("Tare"), Icons.Filled.VerticalAlignBottom, Modifier.weight(1f), tinted = true, onClick = onClick)

/** From 0.5 g off the plan the recipe follows what was weighed. */
internal fun rescaleNote(weight: Double, dose: Double): String =
    if (kotlin.math.abs(weight - dose) >= BeanDosing.RESCALE_THRESHOLD) " " + tr("Ready scales the recipe to {weight}.", "weight" to weight.grams1()) else ""


/** Ends the brew when held for [STOP_HOLD_MS]: a red fill runs across while it is held, letting go early cancels. */
private const val STOP_HOLD_MS = 1500

@Composable
private fun StopButton(title: String, onFinish: () -> Unit) {
    val progress = remember { androidx.compose.animation.core.Animatable(0f) }
    var holding by remember { mutableStateOf(false) }
    var ending by remember { mutableStateOf(false) }
    val finish by androidx.compose.runtime.rememberUpdatedState(onFinish)
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val haptics = androidx.compose.ui.platform.LocalHapticFeedback.current
    val shape = RoundedCornerShape(18.dp)
    val text = when {
        ending -> tr("Ending…")
        holding -> tr("Keep holding…")
        else -> title
    }
    Box(
        Modifier.fillMaxWidth().height(56.dp).clip(shape).background(GoodGreen)
            .pointerInput(Unit) {
                detectTapGestures(onPress = {
                    if (ending) return@detectTapGestures
                    holding = true
                    haptics.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.TextHandleMove)
                    val run = scope.launch {
                        progress.animateTo(1f, tween(STOP_HOLD_MS, easing = androidx.compose.animation.core.LinearEasing))
                        ending = true
                        haptics.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.LongPress)
                        finish()
                    }
                    tryAwaitRelease()
                    holding = false
                    if (!ending) {
                        run.cancel()
                        scope.launch { progress.animateTo(0f, tween(200)) }
                    }
                })
            },
        contentAlignment = Alignment.CenterStart,
    ) {
        Box(Modifier.fillMaxWidth(if (ending) 1f else progress.value).fillMaxSize().background(Color(0xFFD32F2F)))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Filled.Stop, null, tint = Color.White)
            Spacer(Modifier.width(8.dp))
            Text(text, fontWeight = FontWeight.SemiBold, color = Color.White)
        }
    }
}
