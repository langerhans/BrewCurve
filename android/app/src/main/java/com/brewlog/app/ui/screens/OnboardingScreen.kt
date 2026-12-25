@file:OptIn(ExperimentalLayoutApi::class)

package com.brewlog.app.ui.screens

import com.brewlog.app.ui.components.IconTile
import androidx.compose.material.icons.filled.Science
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.ShowChart
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Bluetooth
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Cloud
import androidx.compose.material.icons.filled.Coffee
import androidx.compose.material.icons.filled.Eco
import androidx.compose.material.icons.filled.PlayCircle
import androidx.compose.material.icons.filled.RadioButtonUnchecked
import androidx.compose.material.icons.filled.Scale
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material.icons.filled.Wifi
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.SnapshotStateList
import androidx.compose.runtime.toMutableStateList
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import com.brewlog.app.R
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.brewlog.app.LocalContainer
import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.BrewMethod
import com.brewlog.app.domain.Equipment
import com.brewlog.app.domain.EquipmentPreset
import com.brewlog.app.domain.EquipmentType
import com.brewlog.app.domain.FilterFlow
import com.brewlog.app.domain.GrindUnit
import com.brewlog.app.domain.InputLimits
import com.brewlog.app.domain.RoastLevel
import com.brewlog.app.domain.num1
import com.brewlog.app.domain.sanitized
import com.brewlog.app.domain.tr
import com.brewlog.app.machine.MachineKind
import com.brewlog.app.ui.components.BrewCard
import com.brewlog.app.ui.components.FilterIcon
import com.brewlog.app.ui.components.PillChip
import com.brewlog.app.ui.components.SectionHeader
import com.brewlog.app.ui.theme.GoodGreen

private enum class Step { WELCOME, GOALS, BREWER, MACHINE, FILTER, GRINDER, BEANS, SCALE, DONE }

private val allQuestionSteps = listOf(Step.GOALS, Step.BREWER, Step.MACHINE, Step.FILTER, Step.GRINDER, Step.BEANS, Step.SCALE)
private const val CUSTOM_GRINDER = "__custom__"
private val namesSaver = listSaver<SnapshotStateList<String>, String>(save = { it.toList() }, restore = { it.toMutableStateList() })

/** First-launch setup assistant: what you brew → brewer → machine (if espresso) → filter → grinder → beans → scale, then
 *  optionally the guided tour of the Brew tab ([AppTour]). Every step is optional. [onFinish] gets true for the tour. */
@Composable
fun OnboardingScreen(onFinish: (showTour: Boolean) -> Unit, onJustWeigh: () -> Unit) {
    val container = LocalContainer.current
    var step by rememberSaveable { mutableStateOf(Step.WELCOME) }
    var forward by remember { mutableStateOf(true) }
    val brewers = rememberSaveable(saver = namesSaver) { mutableStateListOf() }
    val filters = rememberSaveable(saver = namesSaver) { mutableStateListOf() }
    var grinder by rememberSaveable { mutableStateOf<String?>(null) }
    var customName by rememberSaveable { mutableStateOf("") }
    var customUnit by rememberSaveable { mutableStateOf(GrindUnit.CLICKS) }
    var grindValue by rememberSaveable { mutableStateOf<Double?>(null) }
    var beanName by rememberSaveable { mutableStateOf("") }
    var roaster by rememberSaveable { mutableStateOf("") }
    var roastLevel by rememberSaveable { mutableStateOf(RoastLevel.LIGHT) }
    // What you want to brew: shapes the brewer list, the Brew tab's mode and the tour.
    var brewsPourOver by rememberSaveable { mutableStateOf(false) }
    var brewsEspresso by rememberSaveable { mutableStateOf(false) }
    var showTour by rememberSaveable { mutableStateOf(true) }

    val grinderSpec = if (grinder == CUSTOM_GRINDER) EquipmentPreset.specFor(customUnit)
    else EquipmentPreset.grinders.firstOrNull { it.name == grinder }?.grinder

    val chosenEspressoMachines = remember(brewers.toList()) {
        brewers.mapNotNull { name -> EquipmentPreset.brewers.firstOrNull { it.name == name } }
            .filter { it.method == BrewMethod.ESPRESSO }
    }
    val hasEspresso = chosenEspressoMachines.isNotEmpty()
    val onlyEspresso = brewers.isNotEmpty() && chosenEspressoMachines.size == brewers.size

    val questionSteps = remember(brewers.toList()) {
        allQuestionSteps.filter { candidate ->
            when (candidate) {
                Step.MACHINE -> hasEspresso
                Step.FILTER -> brewers.isEmpty() || !onlyEspresso
                else -> true
            }
        }
    }

    fun finish(tour: Boolean) {
        val repo = container.repository
        val setup = container.setup
        val byName = repo.data.value.equipment.associateBy { it.name }.toMutableMap()
        fun ensure(preset: EquipmentPreset): Equipment = byName[preset.name] ?: preset.makeEquipment().also {
            repo.upsertEquipment(it)
            byName[it.name] = it
        }
        val chosenBrewers = brewers.mapNotNull { n -> EquipmentPreset.brewers.firstOrNull { it.name == n } }.map(::ensure)
        chosenBrewers.firstOrNull { it.method != BrewMethod.ESPRESSO }?.let { setup.brewerId = it.id }
        chosenBrewers.firstOrNull { it.method == BrewMethod.ESPRESSO }?.let { container.espressoSetup.brewerId = it.id }
        filters.mapNotNull { n -> EquipmentPreset.filters.firstOrNull { it.name == n } }.map(::ensure).firstOrNull()?.let { setup.filterId = it.id }
        val grinderItem = if (grinder == CUSTOM_GRINDER) {
            val name = customName.sanitized(InputLimits.MAX_NAME_LENGTH)
            if (name.isEmpty()) null else byName[name] ?: Equipment(name = name, type = EquipmentType.GRINDER, grinder = EquipmentPreset.specFor(customUnit))
                .also { repo.upsertEquipment(it) }
        } else {
            EquipmentPreset.grinders.firstOrNull { it.name == grinder }?.let(::ensure)
        }
        if (grinderItem != null) setup.grinderId = grinderItem.id
        val name = beanName.sanitized(InputLimits.MAX_NAME_LENGTH)
        if (name.isNotEmpty()) {
            val bean = Bean(name = name, roaster = roaster.sanitized(InputLimits.MAX_NAME_LENGTH), roastLevel = roastLevel)
            repo.upsertBean(bean)
            setup.beanId = bean.id
        }
        // Pin after bean + grinder are set, so the typed setting isn't replaced by a history recommendation.
        if (grinderItem != null && grindValue != null) setup.pinGrind(grindValue)
        // The Brew tab opens on what you brew: espresso only when that's all you picked.
        if (brewsEspresso != brewsPourOver) {
            container.brewMode = if (brewsEspresso) "espresso" else "filter"
        } else if (chosenBrewers.firstOrNull()?.method == BrewMethod.ESPRESSO) {
            container.brewMode = "espresso"
        }
        container.settings.update { it.copy(onboardingDone = true) }
        onFinish(tour)
    }

    fun go(next: Step) {
        forward = next.ordinal > step.ordinal
        step = next
        container.haptics.tap()
    }

    fun goBack() {
        val currentIdx = questionSteps.indexOf(step)
        if (currentIdx > 0) go(questionSteps[currentIdx - 1]) else go(Step.WELCOME)
    }

    fun goNext() {
        if (step == Step.DONE) {
            finish(showTour)
        } else {
            val currentIdx = questionSteps.indexOf(step)
            if (currentIdx in 0 until questionSteps.size - 1) {
                go(questionSteps[currentIdx + 1])
            } else {
                go(Step.DONE)
            }
        }
    }

    val hasChoice = when (step) {
        Step.GOALS -> brewsPourOver || brewsEspresso
        Step.BREWER -> brewers.isNotEmpty()
        Step.MACHINE -> true
        Step.FILTER -> filters.isNotEmpty()
        Step.GRINDER -> if (grinder == CUSTOM_GRINDER) customName.isNotBlank() else grinder != null
        Step.BEANS -> beanName.isNotBlank()
        else -> true
    }

    Column(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).systemBarsPadding().imePadding()
        .wrapContentWidth().widthIn(max = 640.dp)) {
        if (step != Step.WELCOME) {
            Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = ::goBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = tr("Back")) }
                Row(Modifier.weight(1f), horizontalArrangement = Arrangement.Center) {
                    questionSteps.forEach { q ->
                        Box(
                            Modifier.padding(horizontal = 3.dp).height(8.dp).width(if (q == step) 22.dp else 8.dp).clip(CircleShape)
                                .background(if (q.ordinal <= step.ordinal) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surfaceVariant),
                        )
                    }
                }
                TextButton(onClick = { finish(false) }, enabled = step != Step.DONE) { Text(if (step == Step.DONE) "" else tr("Skip")) }
            }
        }
        AnimatedContent(
            targetState = step,
            transitionSpec = {
                if (forward) slideInHorizontally { it } togetherWith slideOutHorizontally { -it }
                else slideInHorizontally { -it } togetherWith slideOutHorizontally { it }
            },
            modifier = Modifier.weight(1f),
            label = "onboarding",
        ) { current ->
            when (current) {
                Step.WELCOME -> Welcome(onStart = { go(Step.GOALS) }, onJustWeigh = {
                    container.settings.update { it.copy(onboardingDone = true) }
                    onJustWeigh()
                })
                Step.GOALS -> GoalsStep(brewsPourOver, { brewsPourOver = it }, brewsEspresso, { brewsEspresso = it })
                Step.BREWER -> {
                    // Only what you said you brew (both when you skipped that question).
                    val both = brewsPourOver == brewsEspresso
                    val pourOver = if (both || brewsPourOver) EquipmentPreset.brewers.filter { it.method != BrewMethod.ESPRESSO } else emptyList()
                    val espresso = if (both || brewsEspresso) EquipmentPreset.brewers.filter { it.method == BrewMethod.ESPRESSO } else emptyList()
                    val all = pourOver + espresso
                    TileStep(
                        title = tr("What do you brew with?"),
                        subtitle = tr("Pick one or more. The first one becomes your default."),
                        presets = all,
                        selection = brewers,
                        sectionTitle = { idx ->
                            when {
                                idx == 0 && pourOver.isNotEmpty() -> tr("Pour-over")
                                idx == pourOver.size -> tr("Espresso machines")
                                else -> null
                            }
                        },
                    ) { p -> Triple(p.method?.displayName ?: "", Icons.Filled.Coffee, null) }
                }
                Step.MACHINE -> MachineStep(chosenEspressoMachines)
                Step.FILTER -> FilterStep(brewers, filters)
                Step.GRINDER -> GrinderStep(grinder, { grinder = it; grindValue = null }, customName, { customName = it }, customUnit, { customUnit = it })
                Step.BEANS -> BeansStep(beanName, { beanName = it }, roaster, { roaster = it }, roastLevel) { roastLevel = it }
                Step.SCALE -> ScaleStep()
                Step.DONE -> DoneStep(
                    brewer = brewers.firstOrNull(),
                    filter = if (onlyEspresso) null else filters.firstOrNull(),
                    grinder = (if (grinder == CUSTOM_GRINDER) customName.ifBlank { null } else grinder)?.let { name ->
                        name + (grindValue?.let { v -> grinderSpec?.let { " · ${it.format(v)}" } } ?: "")
                    },
                    bean = beanName.ifBlank { null },
                    hasEspresso = hasEspresso,
                    showTour = showTour,
                    onShowTour = { showTour = it },
                )
            }
        }
        if (step == Step.GRINDER && grinderSpec != null) {
            BrewCard(Modifier.padding(horizontal = 16.dp)) {
                Text(tr("Your usual pour-over setting (optional)"), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                GrindInput(grinderSpec, grindValue, { grindValue = it }, "", {}, null)
            }
        }
        if (step != Step.WELCOME) {
            Button(
                onClick = ::goNext,
                modifier = Modifier.fillMaxWidth().padding(16.dp).height(56.dp),
                shape = RoundedCornerShape(18.dp),
                colors = if (hasChoice) ButtonDefaults.buttonColors() else ButtonDefaults.buttonColors(
                    containerColor = MaterialTheme.colorScheme.surfaceVariant, contentColor = MaterialTheme.colorScheme.onSurface),
            ) {
                Text(
                    when {
                        step == Step.DONE -> tr("Start brewing")
                        step == Step.SCALE -> tr("Continue")
                        step == Step.MACHINE -> tr("Continue")
                        step == Step.BEANS -> if (hasChoice) tr("Continue") else tr("Add beans later")
                        hasChoice -> tr("Continue")
                        else -> tr("Skip this step")
                    },
                    fontWeight = FontWeight.SemiBold,
                )
            }
        }
    }
}

@Composable
private fun Welcome(onStart: () -> Unit, onJustWeigh: () -> Unit) {
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(20.dp),
    ) {
        Spacer(Modifier.height(24.dp))
        Box(Modifier.size(112.dp).clip(RoundedCornerShape(26.dp)).background(Brush.verticalGradient(listOf(Color(0xFFA866FF), Color(0xFF4A1FB8))))) {
            // The launcher picture keeps a wide margin for round icons, so it is scaled up here.
            Image(painterResource(R.drawable.ic_launcher_foreground), null, Modifier.fillMaxSize().scale(1.5f))
        }
        Text(tr("Welcome to BrewCurve"), fontSize = 30.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
        Text(tr("Brew better pour-overs with live guidance from your scale and simple tips after every cup."),
            color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Feature(Icons.Filled.WaterDrop, tr("Guided pours"), tr("Soft pings tell you when to stop and when the next pour starts."))
            Feature(Icons.AutoMirrored.Filled.ShowChart, tr("Every brew logged"), tr("Pour curve, grind, beans and how it tasted."))
            Feature(Icons.Filled.AutoAwesome, tr("Tips for your gear"), tr("“Grind 2 clicks finer” instead of guesswork."))
        }
        Spacer(Modifier.height(8.dp))
        Button(onClick = onStart, modifier = Modifier.fillMaxWidth().heightIn(min = 60.dp), shape = RoundedCornerShape(18.dp)) {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Text(tr("Set up my gear"), fontWeight = FontWeight.SemiBold)
                Text(tr("About 1 minute"), style = MaterialTheme.typography.labelSmall)
            }
        }
        TextButton(onClick = onJustWeigh) {
            Icon(Icons.Filled.Scale, null)
            Spacer(Modifier.width(6.dp))
            Text(tr("Skip, just use the scale"), fontWeight = FontWeight.SemiBold)
        }
        Text(tr("You can run the setup any time from the Gear tab."), style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun Feature(icon: ImageVector, title: String, text: String) {
    Row(verticalAlignment = Alignment.Top) {
        IconTile(icon, size = 38.dp)
        Spacer(Modifier.width(14.dp))
        Column {
            Text(title, fontWeight = FontWeight.SemiBold)
            Text(text, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun StepHeader(title: String, subtitle: String) {
    Column(Modifier.padding(bottom = 12.dp)) {
        Text(title, fontSize = 26.sp, fontWeight = FontWeight.Bold)
        Spacer(Modifier.height(4.dp))
        Text(subtitle, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun TileStep(
    title: String,
    subtitle: String,
    presets: List<EquipmentPreset>,
    selection: MutableList<String>,
    sectionTitle: (Int) -> String? = { null },
    describe: (EquipmentPreset) -> Triple<String, ImageVector, String?>,
) {
    LazyVerticalGrid(
        columns = GridCells.Fixed(2),
        contentPadding = PaddingValues(16.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
        modifier = Modifier.fillMaxSize(),
    ) {
        item(span = { GridItemSpan(2) }) { StepHeader(title, subtitle) }
        presets.forEachIndexed { index, preset ->
            sectionTitle(index)?.let { section -> item(span = { GridItemSpan(2) }) { SectionHeader(section) } }
            item(key = preset.name) {
                val (detail, icon, _) = describe(preset)
                val position = selection.indexOf(preset.name)
                Tile(preset.name, detail, icon, position >= 0, if (position == 0 && selection.size > 1) tr("Default") else null) {
                    if (position >= 0) selection.removeAt(position) else selection.add(preset.name)
                }
            }
        }
    }
}

@Composable
private fun Tile(title: String, subtitle: String, icon: ImageVector, selected: Boolean, badge: String?, onClick: () -> Unit) {
    val shape = RoundedCornerShape(18.dp)
    Column(
        Modifier.fillMaxWidth().heightIn(min = 128.dp).clip(shape).background(MaterialTheme.colorScheme.surface)
            .border(2.dp, if (selected) MaterialTheme.colorScheme.primary else Color.Transparent, shape)
            .clickable(onClick = onClick).padding(14.dp),
    ) {
        Row {
            Icon(icon, null, tint = if (selected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.weight(1f))
            Icon(if (selected) Icons.Filled.CheckCircle else Icons.Filled.RadioButtonUnchecked, contentDescription = if (selected) tr("Selected") else null,
                tint = if (selected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.4f))
        }
        Spacer(Modifier.weight(1f, fill = false).height(18.dp))
        Text(title, fontWeight = FontWeight.SemiBold, maxLines = 2)
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (subtitle.isNotEmpty()) {
                Text(subtitle, Modifier.weight(1f, fill = false), style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 2)
            }
            if (badge != null) {
                Spacer(Modifier.width(6.dp))
                Text(badge, style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.clip(RoundedCornerShape(50)).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.18f))
                        .padding(horizontal = 6.dp, vertical = 2.dp))
            }
        }
    }
}

@Composable
private fun FilterStep(brewers: List<String>, filters: MutableList<String>) {
    val shapes = brewers.mapNotNull { n -> EquipmentPreset.brewers.firstOrNull { it.name == n }?.shape }.toSet()
    val matching = if (shapes.isEmpty()) EquipmentPreset.filters else EquipmentPreset.filters.filter { it.shape == null || it.shape in shapes }
    val others = if (shapes.isEmpty()) emptyList() else EquipmentPreset.filters.filter { it !in matching }
    val ordered = matching + others
    TileStep(
        tr("Which filter papers do you use?"),
        tr("Paper flow speed changes drawdown time, so BrewCurve uses it in your tips."),
        ordered, filters,
        sectionTitle = { index ->
            when {
                shapes.isEmpty() -> null
                index == 0 -> tr("Fits your brewer")
                index == matching.size && others.isNotEmpty() -> tr("Other papers")
                else -> null
            }
        },
    ) { preset ->
        val detail = listOfNotNull(preset.flow?.flowText, preset.idealRoast?.roastsText)
            .joinToString(" · ")
        Triple(detail, if (preset.flow == FilterFlow.FAST) Icons.Filled.Speed else FilterIcon, null)
    }
}

private val RoastLevel.roastsText: String
    get() = when (this) {
        RoastLevel.LIGHT -> tr("light roasts")
        RoastLevel.MEDIUM_LIGHT -> tr("medium-light roasts")
        RoastLevel.MEDIUM -> tr("medium roasts")
        RoastLevel.MEDIUM_DARK -> tr("medium-dark roasts")
        RoastLevel.DARK -> tr("dark roasts")
    }

@Composable
private fun GrinderStep(
    selected: String?, onSelect: (String?) -> Unit,
    customName: String, onCustomName: (String) -> Unit,
    customUnit: GrindUnit, onCustomUnit: (GrindUnit) -> Unit,
) {
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp)) {
        item { StepHeader(tr("Which grinder do you use?"), tr("BrewCurve learns your grinder's scale, so tips can say exactly how many clicks to change.")) }
        items(EquipmentPreset.grinders, key = { it.name }) { preset ->
            val spec = preset.grinder
            val detail = spec?.let { if (it.rangeNote.isEmpty()) it.unit.displayName else tr("{unit} · pour-over {range}", "unit" to it.unit.displayName, "range" to it.shownRange) } ?: ""
            GrinderRow(preset.name, detail, selected == preset.name) { onSelect(if (selected == preset.name) null else preset.name) }
        }
        item {
            GrinderRow(tr("Other grinder"), tr("Type its name and how its setting works"), selected == CUSTOM_GRINDER) {
                onSelect(if (selected == CUSTOM_GRINDER) null else CUSTOM_GRINDER)
            }
        }
        if (selected == CUSTOM_GRINDER) {
            item {
                BrewCard(Modifier.padding(top = 8.dp)) {
                    OutlinedTextField(customName, { onCustomName(it.take(80)) }, label = { Text(tr("Grinder name")) }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    Spacer(Modifier.height(8.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        listOf(GrindUnit.CLICKS, GrindUnit.NUMBERS, GrindUnit.DIAL).forEach { u -> PillChip(u.displayName, customUnit == u) { onCustomUnit(u) } }
                    }
                    Text(tr("You can fine-tune step sizes later in Gear."), style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 6.dp))
                }
            }
        }
    }
}

@Composable
private fun GrinderRow(name: String, detail: String, selected: Boolean, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.surface)
            .clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(if (selected) Icons.Filled.CheckCircle else Icons.Filled.RadioButtonUnchecked, contentDescription = null,
            tint = if (selected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.5f))
        Spacer(Modifier.width(14.dp))
        Column {
            Text(name, fontWeight = FontWeight.Medium)
            if (detail.isNotEmpty()) Text(detail, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
    Spacer(Modifier.height(6.dp))
}

@Composable
private fun BeansStep(
    name: String, onName: (String) -> Unit, roaster: String, onRoaster: (String) -> Unit,
    roastLevel: RoastLevel, onRoastLevel: (RoastLevel) -> Unit,
) {
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp)) {
        StepHeader(tr("Got a bag of beans open?"), tr("Optional. Roast level and age help BrewCurve explain sour or flat cups. You can also add beans after a brew."))
        BrewCard {
            OutlinedTextField(name, { onName(it.take(80)) }, label = { Text(tr("Coffee name, e.g. Ethiopia Guji")) }, singleLine = true, modifier = Modifier.fillMaxWidth())
            OutlinedTextField(roaster, { onRoaster(it.take(80)) }, label = { Text(tr("Roaster (optional)")) }, singleLine = true, modifier = Modifier.fillMaxWidth())
            Spacer(Modifier.height(10.dp))
            Text(tr("Roast level"), fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(6.dp))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                RoastLevel.entries.forEach { level -> PillChip(level.displayName, roastLevel == level) { onRoastLevel(level) } }
            }
        }
    }
}

@Composable
private fun ScaleStep() {
    val scale = LocalContainer.current.scale
    val isDemo by scale.isDemo.collectAsStateWithLifecycle()
    var showSheet by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        StepHeader(tr("Connect your scale"),
            tr("BrewCurve works with Bluetooth scales (BOOKOO Themis Mini, Timemore Black Mirror Dot). Switch it on and tap below. No scale? The timer works on its own."))
        ScaleStatusCard { showSheet = true }
        BrewCard {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(tr("Demo scale"), fontWeight = FontWeight.Medium)
                    Text(tr("Simulated pours to try BrewCurve without a scale"), style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Switch(checked = isDemo, onCheckedChange = { scale.setDemo(it) })
            }
        }
        Text(tr("You can connect any time from the Brew tab."), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    if (showSheet) ScaleSheet { showSheet = false }
}

@Composable
private fun MachineStep(
    chosenEspressoMachines: List<EquipmentPreset>,
) {
    val container = LocalContainer.current
    val machine = container.machine
    val state by machine.state.collectAsStateWithLifecycle()
    var machineHost by rememberSaveable { mutableStateOf(state.host) }
    var showDecentSheet by remember { mutableStateOf(false) }
    var showLMSheet by remember { mutableStateOf(false) }
    val names = remember(chosenEspressoMachines) { chosenEspressoMachines.map { it.name } }
    val kinds = remember { MachineKind.connectable + listOf(MachineKind.DEMO, MachineKind.NONE) }

    LaunchedEffect(Unit) {
        if (state.kind == MachineKind.NONE) {
            val suggested = names.firstNotNullOfOrNull { MachineKind.suggested(it) }
            if (suggested != null) {
                machine.configure(suggested, state.host)
            }
        }
    }

    LazyVerticalGrid(
        columns = GridCells.Fixed(2),
        contentPadding = PaddingValues(16.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
        modifier = Modifier.fillMaxSize(),
    ) {
        item(span = { GridItemSpan(2) }) {
            StepHeader(
                tr("Connect your espresso machine"),
                tr("BrewCurve can record pressure, temperature and the shot from these machines. Yours isn't listed? Skip: the scale times the shot."),
            )
        }
        items(kinds, key = { it.raw }) { kind ->
            val isSelected = state.kind == kind
            val isYours = names.any { MachineKind.suggested(it) == kind }
            val icon = when (kind) {
                MachineKind.NONE -> Icons.Filled.Close
                MachineKind.GAGGIMATE -> Icons.Filled.Wifi
                MachineKind.DECENT -> Icons.Filled.Bluetooth
                MachineKind.LA_MARZOCCO -> Icons.Filled.Cloud
                MachineKind.DEMO -> Icons.Filled.PlayCircle
            }
            Tile(
                title = if (kind == MachineKind.NONE) tr("Not connected") else kind.title,
                subtitle = kind.connectionNote,
                icon = icon,
                selected = isSelected,
                badge = if (isYours) tr("Yours") else null,
            ) {
                machine.configure(kind, machineHost)
            }
        }

        item(span = { GridItemSpan(2) }) {
            when (state.kind) {
                MachineKind.GAGGIMATE -> {
                    BrewCard {
                        Text(tr("Address of your GaggiMate"), style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
                        Spacer(Modifier.height(8.dp))
                        OutlinedTextField(
                            value = machineHost,
                            onValueChange = {
                                machineHost = it
                                machine.configure(MachineKind.GAGGIMATE, it)
                            },
                            singleLine = true,
                            placeholder = { Text("gaggimate.local") },
                            modifier = Modifier.fillMaxWidth(),
                        )
                        Spacer(Modifier.height(4.dp))
                        Text(
                            tr("Use the address from GaggiMate's web interface. Phone and machine need the same Wi-Fi."),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Spacer(Modifier.height(8.dp))
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                tr("Status: {status}", "status" to state.connection.label) + (state.status.temperature?.let { " · ${num1(it)} °C" } ?: ""),
                                style = MaterialTheme.typography.bodySmall,
                                color = if (state.isConnected) GoodGreen else MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                }
                MachineKind.DECENT -> {
                    val decent = machine.decent
                    val connectedName by decent.connectedName.collectAsStateWithLifecycle()
                    BrewCard {
                        OutlinedButton(
                            onClick = { showDecentSheet = true },
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Icon(Icons.Filled.Bluetooth, contentDescription = null)
                            Spacer(Modifier.width(8.dp))
                            Text(if (decent.hasSavedMachine) tr("Paired: {name}", "name" to (connectedName ?: "DE1")) else tr("Find my DE1"))
                        }
                        Spacer(Modifier.height(8.dp))
                        Text(
                            tr("Switch the DE1 on and close the Decent tablet app: the DE1 talks to one app at a time."),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Spacer(Modifier.height(8.dp))
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                tr("Status: {status}", "status" to state.connection.label) + (state.status.temperature?.let { " · ${num1(it)} °C" } ?: ""),
                                style = MaterialTheme.typography.bodySmall,
                                color = if (state.isConnected) GoodGreen else MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                }
                MachineKind.LA_MARZOCCO -> {
                    val cloud = machine.laMarzocco
                    val signedInAs by cloud.signedInAs.collectAsStateWithLifecycle()
                    val lmMachine by cloud.machine.collectAsStateWithLifecycle()
                    BrewCard {
                        OutlinedButton(
                            onClick = { showLMSheet = true },
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Icon(Icons.Filled.Cloud, contentDescription = null)
                            Spacer(Modifier.width(8.dp))
                            Text(if (signedInAs == null) tr("Sign in to La Marzocco") else (lmMachine?.name ?: tr("Choose your machine")))
                        }
                        Spacer(Modifier.height(8.dp))
                        Text(
                            tr("Uses your La Marzocco account through their servers. Your login stays in this phone's Keystore."),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Spacer(Modifier.height(8.dp))
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                tr("Status: {status}", "status" to state.connection.label) + (state.status.temperature?.let { " · ${num1(it)} °C" } ?: ""),
                                style = MaterialTheme.typography.bodySmall,
                                color = if (state.isConnected) GoodGreen else MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                }
                MachineKind.DEMO -> {
                    Text(
                        tr("The demo machine simulates shots so you can try everything."),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                MachineKind.NONE -> {
                    Text(
                        tr("You can connect a machine any time in Settings → Espresso machine."),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
    }

    if (showDecentSheet) DecentConnectSheet { showDecentSheet = false }
    if (showLMSheet) LaMarzoccoAccountSheet(machine.laMarzocco, machine) { showLMSheet = false }
}

@Composable
private fun DoneStep(
    brewer: String?,
    filter: String?,
    grinder: String?,
    bean: String?,
    hasEspresso: Boolean = false,
    showTour: Boolean = true,
    onShowTour: (Boolean) -> Unit = {},
) {
    val scale = LocalContainer.current.scale
    val ready by scale.ready.collectAsStateWithLifecycle()
    val machine = LocalContainer.current.machine
    val machineState by machine.state.collectAsStateWithLifecycle()

    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(18.dp)) {
        Spacer(Modifier.height(16.dp))
        Box(Modifier.size(96.dp).clip(CircleShape).background(GoodGreen), contentAlignment = Alignment.Center) {
            Icon(Icons.Filled.Check, null, Modifier.size(48.dp), tint = Color.White)
        }
        Text(tr("You're all set"), fontSize = 30.sp, fontWeight = FontWeight.Bold)
        Text(tr("Change anything later in the Gear and Beans tabs."), color = MaterialTheme.colorScheme.onSurfaceVariant)
        BrewCard {
            SummaryRow(tr("Brewer"), Icons.Filled.Coffee, brewer)
            if (hasEspresso && machineState.kind != MachineKind.NONE) {
                SummaryRow(tr("Machine"), Icons.Filled.Coffee, if (machineState.isConnected) tr("{machine} · connected", "machine" to machine.displayName) else machine.displayName)
            }
            if (filter != null) {
                SummaryRow(tr("Filter"), FilterIcon, filter)
            }
            SummaryRow(tr("Grinder"), Icons.Filled.Tune, grinder)
            SummaryRow(tr("Beans"), Icons.Filled.Eco, bean)
            SummaryRow(tr("Scale"), Icons.Filled.Scale, if (ready) scale.displayName else tr("Timer only for now"))
        }
        BrewCard {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(tr("Show me around"), fontWeight = FontWeight.SemiBold)
                    Text(tr("A short tour of the Brew tab: what each part does, step by step."), style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                androidx.compose.material3.Switch(checked = showTour, onCheckedChange = onShowTour)
            }
        }
    }
}

/** What you want to brew: pour-over, espresso or both. */
@Composable
private fun GoalsStep(pourOver: Boolean, onPourOver: (Boolean) -> Unit, espresso: Boolean, onEspresso: (Boolean) -> Unit) {
    val haptics = LocalContainer.current.haptics
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        StepHeader(tr("What do you want to brew?"), tr("Pick one or both. BrewCurve sets up the Brew tab and the next questions for it."))
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.weight(1f)) {
                Tile(tr("Pour-over"), tr("V60, Switch, flat bottom: guided pours with the scale"), Icons.Filled.WaterDrop, pourOver, null) {
                    onPourOver(!pourOver); haptics.tap()
                }
            }
            Box(Modifier.weight(1f)) {
                Tile(tr("Espresso"), tr("Shots with the scale, live pressure from smart machines"), Icons.Filled.Coffee, espresso, null) {
                    onEspresso(!espresso); haptics.tap()
                }
            }
        }
        val settings by LocalContainer.current.settings.settings.collectAsStateWithLifecycle()
        val store = LocalContainer.current.settings
        BrewCard {
            Row(verticalAlignment = Alignment.CenterVertically) {
                IconTile(Icons.Filled.Science, size = 38.dp)
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Text(tr("I have a refractometer"), fontWeight = FontWeight.SemiBold)
                    Text(tr("Adds the TDS reading and extraction"), style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Switch(checked = settings.refractometer == true, onCheckedChange = { on -> store.update { it.copy(refractometer = on) } })
            }
        }
        Text(tr("Either way you get"), fontWeight = FontWeight.SemiBold)
        Feature(Icons.AutoMirrored.Filled.ShowChart, tr("A journal"), tr("Every brew with its curve, grind, beans and rating."))
        Feature(Icons.Filled.Eco, tr("Your beans"), tr("How much is left, rest days and which brews were best."))
        Feature(Icons.Filled.AutoAwesome, tr("Tips after every cup"), tr("Rate the taste, get the next step for your grinder."))
    }
}

@Composable
private fun SummaryRow(title: String, icon: ImageVector, value: String?) {
    Row(Modifier.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, Modifier.size(18.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Spacer(Modifier.width(8.dp))
        Text(title, Modifier.weight(1f), color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value ?: tr("Skipped"), color = if (value == null) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onSurface, maxLines = 1)
    }
}
