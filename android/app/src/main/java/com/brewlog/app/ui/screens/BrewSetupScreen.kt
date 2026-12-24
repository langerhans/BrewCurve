@file:OptIn(ExperimentalMaterial3Api::class)

package com.brewlog.app.ui.screens

import com.brewlog.app.ui.components.BrewerArt
import com.brewlog.app.ui.components.IconTile
import com.brewlog.app.ui.components.Palette
import com.brewlog.app.ui.components.riseIn
import com.brewlog.app.ui.components.tint
import androidx.compose.material.icons.filled.WbTwilight
import androidx.compose.material.icons.filled.WbSunny
import androidx.compose.material.icons.filled.NightsStay
import androidx.compose.material.icons.filled.Bedtime
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.animation.core.spring
import androidx.compose.ui.graphics.Brush
import com.brewlog.app.ui.JournalSections
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.VerticalAlignBottom
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Build
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Coffee
import androidx.compose.material.icons.filled.Eco
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.Scale
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.Thermostat
import androidx.compose.material.icons.filled.Timer
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.brewlog.app.BrewConfig
import com.brewlog.app.LocalContainer
import com.brewlog.app.ui.components.WindowShape
import com.brewlog.app.ui.components.rememberWindowShape
import com.brewlog.app.ui.components.tourAnchor
import com.brewlog.app.analysis.GrindRecommendation
import com.brewlog.app.analysis.GrindRecommender
import com.brewlog.app.brewing.BrewSession
import com.brewlog.app.brewing.ShotMonitor
import com.brewlog.app.data.BrewSetupState
import com.brewlog.app.domain.BrewMethod
import com.brewlog.app.domain.Equipment
import com.brewlog.app.domain.EquipmentType
import com.brewlog.app.domain.GrinderSpec
import com.brewlog.app.domain.GrindConverter
import com.brewlog.app.domain.grams
import com.brewlog.app.domain.grams1
import com.brewlog.app.domain.mmss
import com.brewlog.app.domain.roundHalfAway
import com.brewlog.app.machine.MachineConnection
import com.brewlog.app.machine.MachineKind
import com.brewlog.app.machine.MachineManager
import com.brewlog.app.ui.Routes
import com.brewlog.app.ui.components.BrewCard
import com.brewlog.app.ui.components.CapsuleOption
import com.brewlog.app.ui.components.CapsuleSwitch
import com.brewlog.app.ui.components.FilterIcon
import com.brewlog.app.analysis.DailyBean
import com.brewlog.app.analysis.analyze
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.num1
import com.brewlog.app.domain.tr
import com.brewlog.app.ui.components.BeanPickerRow
import com.brewlog.app.ui.components.DailyBeanCard
import com.brewlog.app.ui.components.MenuPickerRow
import com.brewlog.app.ui.components.PickerOption
import com.brewlog.app.ui.components.SeasonFalling
import com.brewlog.app.ui.components.SeasonTitle
import com.brewlog.app.ui.components.SnowOnTop
import com.brewlog.app.ui.components.beanWash
import com.brewlog.app.ui.components.rememberBeanColor
import com.brewlog.app.ui.components.rememberSeason
import com.brewlog.app.ui.components.ScaleIcon
import com.brewlog.app.ui.components.SectionHeader
import com.brewlog.app.ui.theme.GoodGreen
import com.brewlog.app.ui.theme.WarnOrange
import com.brewlog.app.ui.theme.RoundedFont
import kotlin.math.max

private val tabular = TextStyle(fontFamily = RoundedFont, fontFeatureSettings = "tnum")

@Composable
fun BrewSetupScreen(nav: NavHostController) {
    val container = LocalContainer.current
    val mode = container.brewMode
    val isEspresso = mode == "espresso"
    val setup = if (isEspresso) container.espressoSetup else container.setup
    val data by container.repository.data.collectAsStateWithLifecycle()
    val settings by container.settings.settings.collectAsStateWithLifecycle()
    val ready by container.scale.ready.collectAsStateWithLifecycle()
    val scaleWeight by container.scale.weight.collectAsStateWithLifecycle()
    val pressureReady by container.pressure.ready.collectAsStateWithLifecycle()
    val pressureBar by container.pressure.pressure.collectAsStateWithLifecycle()
    val pressureState by container.pressure.state.collectAsStateWithLifecycle()
    var showScale by rememberSaveable { mutableStateOf(false) }
    var showPressure by rememberSaveable { mutableStateOf(false) }
    var showProfiles by rememberSaveable { mutableStateOf(false) }

    val beans = data.beans.filter { !it.isArchived }.sortedByDescending { it.createdAt }
    val brewers = data.equipment.filter { it.type == EquipmentType.BREWER && (it.method == BrewMethod.ESPRESSO) == isEspresso }.sortedBy { it.name }
    val grinders = data.equipment.filter { it.type == EquipmentType.GRINDER }.sortedBy { it.name }
    val filters = data.equipment.filter { it.type == EquipmentType.FILTER }.sortedBy { it.name }
    val selectedGrinder = grinders.firstOrNull { it.id == setup.grinderId }
    val waters = data.equipment.filter { it.type == EquipmentType.WATER }.sortedBy { it.name }
    val selectedBean = beans.firstOrNull { it.id == setup.beanId }
    val recommendation = GrindRecommender.recommend(setup.beanId, selectedGrinder, setup.recipe.id, data.brews)

    LaunchedEffect(brewers.map { it.id }) { setup.reconcileGear(EquipmentType.BREWER, brewers.map { it.id }) }
    // A recipe for another brewer (a V60 recipe while the Switch is selected) selects a brewer of that kind, if you
    // have one. Recipes for any pour-over keep the brewer. Only on a change, not when the screen opens.
    var lastRecipeId by remember(setup) { mutableStateOf(setup.recipe.id) }
    LaunchedEffect(setup, setup.recipe.id) {
        val recipe = setup.recipe
        if (recipe.id == lastRecipeId) return@LaunchedEffect
        lastRecipeId = recipe.id
        if (recipe.method == BrewMethod.UNIVERSAL) return@LaunchedEffect
        if (brewers.firstOrNull { it.id == setup.brewerId }?.method == recipe.method) return@LaunchedEffect
        brewers.firstOrNull { it.method == recipe.method }?.let { setup.brewerId = it.id }
    }
    LaunchedEffect(grinders.map { it.id }) { setup.reconcileGear(EquipmentType.GRINDER, grinders.map { it.id }, grinders, data.brews) }
    if (!isEspresso) {
        LaunchedEffect(filters.map { it.id }) { setup.reconcileGear(EquipmentType.FILTER, filters.map { it.id }) }
    }

    // Apply the history-based grind when bean, grinder or recipe change (unless the grind was set explicitly).
    val recommendationKey = "${setup.beanId}|${setup.grinderId}|${setup.recipe.id}"
    LaunchedEffect(recommendationKey, recommendation) {
        if (setup.lastRecommendationContext != recommendationKey || setup.grindValue == null) {
            setup.lastRecommendationContext = recommendationKey
            if (!setup.isGrindPinned) {
                if (recommendation != null) {
                    setup.grindValue = recommendation.value
                } else if (setup.grindValue == null && selectedGrinder != null) {
                    setup.grindValue = setup.lastGrindFor(selectedGrinder.id) ?: selectedGrinder.grinder.defaultStartingValue()
                }
            }
        }
    }

    fun startBrew() {
        val config = BrewConfig(
            recipe = setup.scaledRecipe,
            dose = setup.dose,
            waterTemp = setup.waterTemp,
            beanId = selectedBean?.id,
            brewer = brewers.firstOrNull { it.id == setup.brewerId },
            grinder = selectedGrinder,
            filter = if (isEspresso) null else filters.firstOrNull { it.id == setup.filterId },
            grindValue = if (selectedGrinder == null) null else setup.grindValue,
            grindText = setup.grindText,
            water = waters.firstOrNull { it.id == setup.waterId },
            recipeDose = setup.recipe.dose,
        )
        container.activeBrew = config to BrewSession(
            config.recipe, container.scale, { container.settings.current }, container::cue,
            machine = container.machine,
            monitorReady = { container.pressure.ready.value },
            prepareMonitor = { container.pressure.prepareForBrew(it) },
            onSpeak = { container.voice.say(it) },
            stopLags = container.stopLags,
        )
        nav.navigate(Routes.LIVE)
    }

    // "Brew this" on a recipe: start right away.
    LaunchedEffect(container.startBrewRequested) {
        if (container.startBrewRequested) {
            container.startBrewRequested = false
            startBrew()
        }
    }

    // Unfolded: device, recipe and dose on the left, beans and gear on the right.
    val wide = rememberWindowShape(null) == WindowShape.WIDE
    BrewScreen(
        maxWidth = if (wide) Dp.Infinity else 640.dp,
        titleContent = {
            CapsuleSwitch(
                options = listOf(
                    CapsuleOption("filter", tr("Filter"), Icons.Filled.WaterDrop),
                    CapsuleOption("espresso", tr("Espresso"), Icons.Filled.Coffee),
                ),
                selection = mode,
                onSelectionChanged = { container.brewMode = it },
                modifier = Modifier.widthIn(max = 240.dp).tourAnchor("brew.mode"),
            )
        },
        actions = {
            Box(Modifier.tourAnchor("brew.scale")) { ScaleTopBarButton { nav.navigate(Routes.WEIGH) } }
            IconButton(onClick = { nav.navigate(Routes.SETTINGS) }) { Icon(Icons.Filled.Settings, contentDescription = tr("Settings")) }
        },
        bottomBar = {
            Box(Modifier.background(MaterialTheme.colorScheme.background).padding(horizontal = 16.dp, vertical = 8.dp).tourAnchor("brew.start")) {
                PrimaryButton(if (ready) tr("Start brew") else tr("Start brew (timer only)"), if (ready) Icons.Filled.Scale else Icons.Filled.Timer) {
                    startBrew()
                }
                SnowOnTop()
            }
        },
    ) { padding ->

        // Two cards, as on iOS: the device's live state (machine or scale), then everything set for this brew.
        val beanSection: @Composable () -> Unit = {
            Column {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.weight(1f)) {
                        BeanPickerRow(beans, setup.beanId, suggestEspresso = isEspresso) { setup.beanId = it }
                    }
                    IconButton(onClick = { nav.navigate(Routes.bean(Routes.NEW)) }) {
                        Icon(Icons.Filled.AddCircle, contentDescription = tr("Add beans"), tint = MaterialTheme.colorScheme.primary)
                    }
                }
                if (selectedBean == null) {
                    Text(tr("Optional. You can also add the beans after brewing."), style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                } else {
                    Row(
                        Modifier.padding(top = 6.dp).fillMaxWidth().clip(RoundedCornerShape(18.dp)).beanWash(rememberBeanColor(selectedBean))
                            .padding(start = 14.dp, end = 12.dp, top = 10.dp, bottom = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        com.brewlog.app.ui.components.BeanThumbnail(selectedBean.id, selectedBean.roastLevel, size = 60.dp, zoomable = true)
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(
                                listOfNotNull(selectedBean.roastLevel.displayName, selectedBean.ageText,
                                    tr("{amount} left", "amount" to selectedBean.remaining.grams())).joinToString(" · "),
                                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                            com.brewlog.app.ui.components.RemainingBar(selectedBean.remaining, selectedBean.bagWeight)
                        }
                    }
                    LastTip(selectedBean, data.brews, setup.recipe.id, setup.waterTemp) { setup.waterTemp = it }
                }
            }
        }
        val gearSection: @Composable () -> Unit = {
            Column {
                if (!isEspresso) {
                    GearRow(tr("Brewer"), tr("Add brewer"), Icons.Filled.Coffee,
                        brewers, setup.brewerId, { setup.brewerId = it }) { nav.navigate(Routes.PRESETS) }
                    HorizontalDivider(Modifier.padding(vertical = 10.dp))
                    GearRow(tr("Filter"), tr("Add filter"), FilterIcon,
                        filters, setup.filterId, { setup.filterId = it }) { nav.navigate(Routes.PRESETS) }
                    filters.firstOrNull { it.id == setup.filterId }?.subtitle?.takeIf { it.isNotEmpty() }?.let {
                        Text(it, Modifier.fillMaxWidth(), style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.End)
                    }
                    HorizontalDivider(Modifier.padding(vertical = 10.dp))
                }
                GearRow(tr("Grinder"), tr("Add grinder"), Icons.Filled.Build, grinders, setup.grinderId, onSelect = { id ->
                    val g = grinders.firstOrNull { it.id == id }
                    setup.selectGrinder(id, g, data.brews)
                }, onAdd = { nav.navigate(Routes.PRESETS) })
                Spacer(Modifier.height(10.dp))
                GrindInput(selectedGrinder?.grinder, setup.grindValue, { setup.setGrind(it) }, setup.grindText, { setup.grindText = it }, recommendation)
                val grindHint = selectedGrinder?.let { g -> GrindConverter.hint(setup.recipe.grind, GrindConverter.calibrated(g.grinder, g.name)) }
                Text(
                    if (grindHint != null) tr("Recipe: {grind} on your {grinder}", "grind" to grindHint, "grinder" to selectedGrinder.name)
                    else tr("Recipe: {grind}", "grind" to setup.recipe.shownGrind),
                    Modifier.fillMaxWidth().padding(top = 6.dp),
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.End,
                )
                if (waters.isNotEmpty()) {
                    HorizontalDivider(Modifier.padding(vertical = 10.dp))
                    GearRow(tr("Water"), tr("Add water"), Icons.Filled.WaterDrop,
                        waters, setup.waterId, { setup.waterId = it }) { nav.navigate(Routes.TOOLS_WATER) }
                }
            }
        }

        SeasonFalling()
        // The bag for today: gone once one was taken or dismissed (until the next cup or day), or when the best one is chosen.
        val picks = remember(beans, data.brews, isEspresso, settings.dailyBean) {
            if (settings.dailyBean) DailyBean.picks(beans, data.brews, isEspresso).take(5) else emptyList()
        }
        val moment = DailyBean.moment(data.brews)
        val finishPick = { container.settings.update { it.copy(dailyBeanDone = moment) } }
        val greeting: LazyListScope.() -> Unit = {
            item { GreetingRow(data.brews.count { JournalSections.day(it.date) == java.time.LocalDate.now() }) }
            if (data.equipment.isEmpty() && !settings.setupBannerDismissed) {
                item { SetupBanner(onStart = { nav.navigate(Routes.ONBOARDING) }, onDismiss = { container.settings.update { it.copy(setupBannerDismissed = true) } }) }
            }
        }
        val beanOfTheDay: LazyListScope.() -> Unit = {
            if (picks.isNotEmpty() && settings.dailyBeanDone != moment && picks.first().bean.id != setup.beanId) {
                item(key = "dailyBean") {
                    Box(Modifier.animateItem()) { DailyBeanCard(picks, onPick = { setup.beanId = it.id; finishPick() }, onDismiss = finishPick) }
                }
            }
        }
        val device: LazyListScope.() -> Unit = {
            if (isEspresso) {
                item {
                    Box(Modifier.tourAnchor("brew.machine")) {
                        MachineCard(setup.scaledRecipe, setup.dose, setup.waterTemp) { nav.navigate(Routes.SETTINGS) }
                    }
                }
            } else {
                item { Box(Modifier.tourAnchor("brew.scaleCard")) { ScaleLiveCard { showScale = true } } }
                if (settings.espressoPressureEnabled) {
                    item { PressureStatusCard { showPressure = true } }
                }
            }
        }
        val recipeSection: @Composable () -> Unit = {
            Box(Modifier.tourAnchor("brew.recipe")) {
                RecipeSection(setup, espresso = isEspresso, machine = container.machine,
                    onClick = { nav.navigate(Routes.RECIPE_PICKER) }, onOpenProfiles = { showProfiles = true })
            }
        }
        val doseSection: @Composable () -> Unit = {
            Box(Modifier.tourAnchor("brew.dose")) {
                if (isEspresso) EspressoSetupCard(setup = setup, machine = container.machine) else DoseCard(setup = setup)
            }
        }
        // Espresso: the machine has the card on top, scale and pressure are rows.
        val sensorSection: @Composable () -> Unit = {
            Column {
                DeviceRow(tr("Scale"), ScaleIcon, live = ready,
                    value = if (ready) scaleWeight.grams1() else tr("Connect"),
                    onClick = { showScale = true },
                    onTare = if (ready) ({ container.scale.tare(); container.haptics.tap() }) else null)
                if (!container.machine.readsPressure && settings.espressoPressureEnabled) {
                    HorizontalDivider(Modifier.padding(vertical = 10.dp))
                    DeviceRow(tr("Pressure"), Icons.Filled.Speed, live = pressureReady,
                        value = if (pressureReady) "${num1(pressureBar)} bar" else pressureState.label,
                        onClick = { showPressure = true })
                }
            }
        }
        val beansAndGear = listOfNotNull(beanSection, gearSection, sensorSection.takeIf { isEspresso })
        if (wide) {
            CardColumns(
                padding,
                left = { greeting(); device(); item { SectionedCard(listOf(recipeSection, doseSection)) } },
                right = { beanOfTheDay(); item { SectionedCard(beansAndGear, tintedFirst = false) } },
            )
        } else {
            CardList(padding) {
                greeting()
                beanOfTheDay()
                device()
                item { SectionedCard(listOf(recipeSection, doseSection) + beansAndGear) }
            }
        }
    }
    if (showScale) ScaleSheet { showScale = false }
    if (showPressure) PressureMonitorSheet { showPressure = false }
    if (showProfiles) MachineProfilesSheet { showProfiles = false }
}

/** The time of day and today's cups, as on iOS. */
/** What the review of the last cup asked for, when it wasn't the grind (that one is filled in already). */
@Composable
private fun LastTip(bean: com.brewlog.app.domain.Bean, brews: List<Brew>, recipeId: String, temp: Double, onTemp: (Double) -> Unit) {
    val container = LocalContainer.current
    val tip by androidx.compose.runtime.produceState<com.brewlog.app.analysis.Suggestion?>(null, bean, brews, recipeId) {
        value = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) {
            com.brewlog.app.analysis.lastToImprove(bean.id, recipeId, brews)?.let { brew ->
                val repo = container.repository
                brew.analyze(brews, bean, repo.samples(brew.id), container.presets, repo.machineSamples(brew.id))?.suggestions?.firstOrNull()
            }
        }
    }
    val shown = tip?.takeIf { it.grindTarget == null } ?: return
    val target = shown.waterTemp?.takeIf { it != temp }
    Row(
        Modifier.padding(top = 10.dp).fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.12f))
            .clickable(enabled = target != null) { target?.let(onTemp) }.padding(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.Filled.AutoAwesome, null, Modifier.size(20.dp), tint = MaterialTheme.colorScheme.primary)
        Spacer(Modifier.width(10.dp))
        Column {
            Text(shown.title, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold)
            Text(tr("From your last cup of this bean"), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun GreetingRow(cupsToday: Int) {
    val (title, icon, tint) = when (java.time.LocalTime.now().hour) {
        in 5..10 -> Triple(tr("Good morning"), Icons.Filled.WbTwilight, Palette.honey)
        in 11..16 -> Triple(tr("Good afternoon"), Icons.Filled.WbSunny, Palette.honey)
        in 17..21 -> Triple(tr("Good evening"), Icons.Filled.NightsStay, Palette.plum)
        else -> Triple(tr("Still up?"), Icons.Filled.Bedtime, Palette.sky)
    }
    val (season, wish) = rememberSeason()
    // Room for the hat.
    Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp).padding(top = if (season == null) 0.dp else 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            SeasonTitle(wish ?: title, MaterialTheme.typography.headlineMedium, hat = 34.dp)
            Text(
                when (cupsToday) {
                    0 -> tr("Ready for the first cup of the day?")
                    1 -> tr("One cup down today. Another?")
                    else -> tr("{n} cups today. Going strong.", "n" to cupsToday)
                },
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        Box(Modifier.riseIn(2)) { IconTile(icon, tint, size = 48.dp) }
    }
}

/** One card split into sections by thin lines: the shot / brew card of the Brew tab. [tintedFirst]: it starts with the recipe. */
@Composable
private fun SectionedCard(sections: List<@Composable () -> Unit>, tintedFirst: Boolean = true) {
    Surface(Modifier.fillMaxWidth(), shape = RoundedCornerShape(20.dp), color = MaterialTheme.colorScheme.surface) {
        Column {
            sections.forEachIndexed { index, section ->
                if (index > 0) HorizontalDivider(Modifier.padding(start = 16.dp))
                // The recipe has its own tinted background and padding.
                if (index == 0 && tintedFirst) section() else Box(Modifier.padding(16.dp)) { section() }
            }
        }
    }
}

/** A device as a row of the shot card: name, a live dot, its value, and Tare for the scale. */
@Composable
private fun DeviceRow(name: String, icon: ImageVector, live: Boolean, value: String, onClick: () -> Unit, onTare: (() -> Unit)? = null) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick), verticalAlignment = Alignment.CenterVertically) {
        IconTile(icon)
        Spacer(Modifier.width(8.dp))
        Text(name, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
        Box(Modifier.size(6.dp).clip(CircleShape).background(
            if (live) GoodGreen else MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.5f)))
        Spacer(Modifier.width(8.dp))
        Text(value, style = MaterialTheme.typography.bodyMedium.merge(tabular), fontWeight = FontWeight.SemiBold,
            color = if (live) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.primary)
        if (onTare != null) {
            Spacer(Modifier.width(8.dp))
            TareChip(onTare)
        }
    }
}

/** The recipe at the head of the shot / brew card (espresso: with the machine's selected profile). */
@Composable
private fun RecipeSection(setup: BrewSetupState, espresso: Boolean, machine: MachineManager, onClick: () -> Unit, onOpenProfiles: () -> Unit = {}) {
    val recipe = setup.scaledRecipe
    val machineState by machine.state.collectAsStateWithLifecycle()
    val profile = if (espresso && machine.canChooseProfile) machineState.status.profile else null
    val tint by animateColorAsState(recipe.method.tint, label = "recipe")
    Column(Modifier.fillMaxWidth().background(Brush.linearGradient(listOf(tint.copy(alpha = 0.34f), tint.copy(alpha = 0.08f))))) {
        Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
            AnimatedContent(recipe.method, transitionSpec = {
                (scaleIn(spring(0.6f, 300f), 0.6f) + fadeIn()) togetherWith (scaleOut(targetScale = 0.6f) + fadeOut())
            }, label = "brewer") { BrewerArt(it, level = 0.7f, size = 76.dp) }
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                Text(recipe.name, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, maxLines = 2)
                Text(
                    if (espresso) "${setup.dose.grams1()} → ${recipe.water.grams()} · ${recipe.ratioText} · ${recipe.targetTime.mmss()}"
                    else "${setup.dose.grams1()} : ${recipe.water.grams()} · ${recipe.targetTime.mmss()} · ${setup.waterTemp.toInt()} °C",
                    style = MaterialTheme.typography.bodyMedium.merge(tabular),
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (profile != null) {
            Row(
                Modifier.fillMaxWidth().clickable(onClick = onOpenProfiles).padding(start = 16.dp, end = 16.dp, bottom = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Filled.Tune, null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(6.dp))
                Text(profile, Modifier.weight(1f), style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
                Text(tr("Change"), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.primary)
            }
        }
    }
}

/** Espresso: dose and yield, a section of the shot card; without a connected machine also the brew temperature. */
@Composable
fun EspressoSetupCard(setup: BrewSetupState, machine: MachineManager) {
    val recipe = setup.scaledRecipe
    Column {
        ValueStepperRow(tr("Dose"), Icons.Filled.Scale, setup.dose.grams1(),
            onMinus = { setup.dose = maxOf(5.0, setup.dose - 0.5) },
            onPlus = { setup.dose = minOf(30.0, setup.dose + 0.5) },
        )
        Spacer(Modifier.height(6.dp))
        ValueRow(tr("Yield"), Icons.Filled.WaterDrop, "${recipe.water.grams()} · ${recipe.ratioText}")
        if (!machine.isConnected) {
            Spacer(Modifier.height(6.dp))
            ValueStepperRow(tr("Brew temperature"), Icons.Filled.Thermostat, "${setup.waterTemp.toInt()} °C",
                onMinus = { setup.waterTemp = maxOf(70.0, setup.waterTemp - 1.0) },
                onPlus = { setup.waterTemp = minOf(100.0, setup.waterTemp + 1.0) },
            )
        }
    }
}

@Composable
private fun SetupBanner(onStart: () -> Unit, onDismiss: () -> Unit) {
    BrewCard {
        Row(verticalAlignment = Alignment.Top) {
            Icon(Icons.Filled.AutoAwesome, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(28.dp))
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(tr("Set up your gear"), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                Text(tr("Add your brewer, filter and grinder in about a minute so tips can be precise."),
                    style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.height(8.dp))
                Button(onClick = onStart) { Text(tr("Start setup")) }
            }
            IconButton(onClick = onDismiss) { Icon(Icons.Filled.Close, contentDescription = tr("Dismiss"), modifier = Modifier.size(18.dp)) }
        }
    }
}

@Composable
private fun DoseCard(setup: BrewSetupState) {
    val recipe = setup.scaledRecipe
    Column {
        ValueStepperRow(tr("Coffee"), Icons.Filled.Scale, setup.dose.grams1(),
            onMinus = { setup.dose = max(5.0, setup.dose - 0.5) }, onPlus = { setup.dose = minOf(60.0, setup.dose + 0.5) })
        Spacer(Modifier.height(6.dp))
        ValueRow(if (recipe.isEspresso) tr("Yield") else tr("Water"), Icons.Filled.WaterDrop, "${recipe.water.grams()} · ${recipe.ratioText}")
        Spacer(Modifier.height(6.dp))
        ValueStepperRow(if (recipe.isEspresso) tr("Brew temperature") else tr("Temperature"), Icons.Filled.Thermostat, "${setup.waterTemp.toInt()} °C",
            onMinus = { setup.waterTemp = max(70.0, setup.waterTemp - 1) }, onPlus = { setup.waterTemp = minOf(100.0, setup.waterTemp + 1) })
    }
}

/** "Label ... value [−] [+]": the number sits next to the control that changes it. */
@Composable
private fun ValueStepperRow(label: String, icon: ImageVector, value: String, onMinus: () -> Unit, onPlus: () -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        IconTile(icon)
        Spacer(Modifier.width(10.dp))
        Text(label, Modifier.weight(1f))
        Text(value, style = MaterialTheme.typography.titleMedium.merge(tabular), fontWeight = FontWeight.SemiBold)
        Spacer(Modifier.width(8.dp))
        androidx.compose.material3.OutlinedIconButton(onClick = onMinus, modifier = Modifier.size(40.dp)) {
            Icon(Icons.Filled.Remove, contentDescription = tr("Less"))
        }
        Spacer(Modifier.width(4.dp))
        androidx.compose.material3.OutlinedIconButton(onClick = onPlus, modifier = Modifier.size(40.dp)) {
            Icon(Icons.Filled.Add, contentDescription = tr("More"))
        }
    }
}

/** A value that follows from the others (water from dose and ratio): no control. */
@Composable
private fun ValueRow(label: String, icon: ImageVector, value: String) {
    Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        IconTile(icon)
        Spacer(Modifier.width(10.dp))
        Text(label, Modifier.weight(1f))
        Text(value, style = MaterialTheme.typography.titleMedium.merge(tabular), fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun GearRow(title: String, addTitle: String, icon: androidx.compose.ui.graphics.vector.ImageVector, items: List<Equipment>,
                    selectedId: String?, onSelect: (String?) -> Unit, onAdd: () -> Unit) {
    if (items.isEmpty()) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            IconTile(icon)
            Spacer(Modifier.width(8.dp))
            Text(title, Modifier.weight(1f), color = MaterialTheme.colorScheme.onSurfaceVariant)
            TextButton(onClick = onAdd) { Text(addTitle) }
        }
    } else {
        MenuPickerRow(title, icon, items.map { PickerOption(it.id, it.name) }, selectedId, onSelect = onSelect)
    }
}

/** Grind entry on the grinder's own scale, with finer/coarser buttons and a history-based suggestion. */
@Composable
fun GrindInput(
    spec: GrinderSpec?,
    value: Double?,
    onValue: (Double?) -> Unit,
    text: String,
    onText: (String) -> Unit,
    recommendation: GrindRecommendation?,
) {
    if (spec == null) {
        OutlinedTextField(text, onValueChange = { onText(it.take(80)) }, label = { Text(tr("Grind setting (e.g. medium-fine)")) },
            singleLine = true, modifier = Modifier.fillMaxWidth())
        Text(tr("Add your grinder in Gear to track exact settings and get click-by-click suggestions."),
            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        return
    }
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            GrindStepButton(tr("Finer"), Icons.Filled.Remove) { onValue(step(value ?: recommendation?.value ?: 0.0, spec, coarser = false)) }
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                GrindValueField(value, onValue, decimals = if (spec.step < 1) 2 else 0)
                Text(spec.unit.suffix.ifEmpty { spec.unit.displayName.inSentence() }, style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            GrindStepButton(tr("Coarser"), Icons.Filled.Add) { onValue(step(value ?: recommendation?.value ?: 0.0, spec, coarser = true)) }
        }
        if (recommendation != null && recommendation.value != value) {
            Row(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.1f))
                    .clickable { onValue(recommendation.value) }.padding(10.dp),
                verticalAlignment = Alignment.Top,
            ) {
                Icon(Icons.Filled.AutoAwesome, null, tint = MaterialTheme.colorScheme.primary)
                Spacer(Modifier.width(8.dp))
                Column {
                    Text(tr("Use {grind}", "grind" to spec.format(recommendation.value)), fontWeight = FontWeight.SemiBold)
                    Text(recommendation.reason, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        } else if (recommendation != null) {
            Text("✓ ${recommendation.reason}", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (spec.rangeNote.isNotEmpty()) {
            Text(tr("Typical pour-over range: {range}", "range" to spec.shownRange), style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.7f))
        }
    }
}

private fun step(base: Double, spec: GrinderSpec, coarser: Boolean): Double {
    val delta = if (coarser == spec.finerIsLower) spec.step else -spec.step
    return max(0.0, roundHalfAway((base + delta) / spec.step) * spec.step)
}

@Composable
private fun GrindStepButton(label: String, icon: androidx.compose.ui.graphics.vector.ImageVector, onClick: () -> Unit) {
    Column(
        Modifier.clip(RoundedCornerShape(12.dp)).clickable(onClick = onClick).padding(4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(
            Modifier.size(48.dp).clip(CircleShape).background(MaterialTheme.colorScheme.surfaceVariant),
            contentAlignment = Alignment.Center,
        ) { Icon(icon, contentDescription = label) }
        Text(label, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
fun QuickAction(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, onClick: () -> Unit) {
    Column(
        Modifier.clip(RoundedCornerShape(12.dp)).clickable(onClick = onClick).padding(4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(
            Modifier.size(48.dp).clip(CircleShape).background(MaterialTheme.colorScheme.surfaceVariant),
            contentAlignment = Alignment.Center,
        ) { Icon(icon, contentDescription = label) }
        Text(label, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** Large centred number field (accepts "," and "."). */
@Composable
fun GrindValueField(value: Double?, onValue: (Double?) -> Unit, decimals: Int) {
    var text by remember { mutableStateOf(value?.let { formatNumber(it, decimals) } ?: "") }
    LaunchedEffect(value) {
        if (parseNumber(text) != value) text = value?.let { formatNumber(it, decimals) } ?: ""
    }
    BasicTextField(
        value = text,
        onValueChange = { input ->
            text = input.filter { it.isDigit() || it == '.' || it == ',' }.take(7)
            onValue(parseNumber(text)?.coerceIn(0.0, 10_000.0))
        },
        singleLine = true,
        textStyle = TextStyle(fontSize = 40.sp, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center,
            color = MaterialTheme.colorScheme.onSurface),
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
        modifier = Modifier.widthIn(min = 80.dp, max = 160.dp),
        decorationBox = { inner ->
            Box(contentAlignment = Alignment.Center) {
                if (text.isEmpty()) Text("–", fontSize = 40.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                inner()
            }
        },
    )
}

/** The scale in the Brew tab's top bar: its live weight with a status dot when connected, just the icon when not. */
@Composable
private fun ScaleTopBarButton(onClick: () -> Unit) {
    val scale = LocalContainer.current.scale
    val ready by scale.ready.collectAsStateWithLifecycle()
    val weight by scale.weight.collectAsStateWithLifecycle()
    androidx.compose.material3.TextButton(onClick = onClick) {
        Box {
            Icon(Icons.Filled.Scale, contentDescription = if (ready) tr("Scale") else tr("Quick weigh, scale not connected"),
                tint = if (ready) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant)
            Box(
                Modifier.align(Alignment.TopEnd).size(7.dp)
                    .background(if (ready) GoodGreen else MaterialTheme.colorScheme.outline, androidx.compose.foundation.shape.CircleShape),
            )
        }
        if (ready) {
            Spacer(Modifier.width(6.dp))
            Text(weight.grams1(), fontWeight = FontWeight.SemiBold, style = tabular, color = MaterialTheme.colorScheme.onSurface)
        }
    }
}
