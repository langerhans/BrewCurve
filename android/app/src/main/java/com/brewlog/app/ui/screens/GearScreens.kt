@file:OptIn(ExperimentalLayoutApi::class)

package com.brewlog.app.ui.screens

import com.brewlog.app.ui.components.MenuPickerRow
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AddCircleOutline
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Coffee
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.Scale
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.CloudUpload
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.TouchApp
import androidx.compose.material.icons.filled.SwapHoriz
import androidx.compose.material.icons.filled.Science
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.ViewModule
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material3.FilterChip
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import com.brewlog.app.domain.DarkMode
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.brewlog.app.BuildConfig
import com.brewlog.app.Features
import com.brewlog.app.LocalContainer
import com.brewlog.app.brewing.BrewCue
import com.brewlog.app.domain.BrewMethod
import com.brewlog.app.domain.Equipment
import com.brewlog.app.domain.EquipmentPreset
import com.brewlog.app.domain.EquipmentType
import com.brewlog.app.domain.FilterFlow
import com.brewlog.app.domain.GrindUnit
import com.brewlog.app.domain.GrinderSpec
import com.brewlog.app.domain.InputLimits
import com.brewlog.app.domain.Lang
import com.brewlog.app.domain.PingLeadMode
import com.brewlog.app.domain.RoastLevel
import com.brewlog.app.domain.clamped
import com.brewlog.app.domain.num1
import com.brewlog.app.domain.sanitized
import com.brewlog.app.domain.tr
import com.brewlog.app.ui.Routes
import com.brewlog.app.ui.switchTab
import com.brewlog.app.ui.components.BrewCard
import com.brewlog.app.ui.components.FilterIcon
import com.brewlog.app.ui.components.PillChip
import com.brewlog.app.ui.components.SectionHeader
import com.brewlog.app.ui.theme.GoodGreen
import com.brewlog.app.ui.theme.WarnOrange
import kotlinx.coroutines.launch

fun EquipmentType.icon(): ImageVector = when (this) {
    EquipmentType.BREWER -> Icons.Filled.Coffee
    EquipmentType.GRINDER -> Icons.Filled.Tune
    EquipmentType.KETTLE -> Icons.Filled.LocalFireDepartment
    EquipmentType.FILTER -> FilterIcon
    EquipmentType.SCALE -> Icons.Filled.Scale
    EquipmentType.WATER -> Icons.Filled.WaterDrop
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun GearScreen(nav: NavHostController) {
    val container = LocalContainer.current
    val data by container.repository.data.collectAsStateWithLifecycle()
    var toDelete by remember { mutableStateOf<Equipment?>(null) }

    BrewScreen(title = tr("Gear"), seasonal = true) { padding ->
        CardList(padding) {
            item {
                BrewCard {
                    LinkRow(tr("Setup assistant"), Icons.Filled.AutoAwesome) { nav.navigate(Routes.ONBOARDING) }
                    HorizontalDivider(Modifier.padding(vertical = 6.dp))
                    LinkRow(tr("Tour of the Brew tab"), Icons.Filled.TouchApp) {
                        nav.switchTab(Routes.BREW)
                        com.brewlog.app.ui.components.AppTour.start(espresso = container.brewMode == "espresso")
                    }
                    HorizontalDivider(Modifier.padding(vertical = 6.dp))
                    LinkRow(tr("Settings"), Icons.Filled.Settings) { nav.navigate(Routes.SETTINGS) }
                }
            }
            item {
                SectionHeader(tr("Tools"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    if (container.settings.current.refractometer == true) {
                        LinkRow(tr("Extraction (TDS)"), Icons.Filled.Science) { nav.navigate(Routes.TOOLS_EXTRACTION) }
                        HorizontalDivider(Modifier.padding(vertical = 6.dp))
                    }
                    LinkRow(tr("Water recipes"), Icons.Filled.WaterDrop) { nav.navigate(Routes.TOOLS_WATER) }
                    HorizontalDivider(Modifier.padding(vertical = 6.dp))
                    LinkRow(tr("Grind converter"), Icons.Filled.SwapHoriz) { nav.navigate(Routes.TOOLS_GRIND) }
                }
            }
            data class GearSection(
                val title: String,
                val icon: ImageVector,
                val filter: (Equipment) -> Boolean,
            )
            val sections = listOf(
                GearSection(tr("Brewers"), Icons.Filled.Coffee) { it.type == EquipmentType.BREWER && it.method != BrewMethod.ESPRESSO },
                GearSection(tr("Espresso machines"), Icons.Filled.Coffee) { it.type == EquipmentType.BREWER && it.method == BrewMethod.ESPRESSO },
                GearSection(tr("Filters"), FilterIcon) { it.type == EquipmentType.FILTER },
                GearSection(tr("Grinders"), Icons.Filled.Tune) { it.type == EquipmentType.GRINDER },
                GearSection(tr("Kettles"), Icons.Filled.LocalFireDepartment) { it.type == EquipmentType.KETTLE },
                GearSection(tr("Scales"), Icons.Filled.Scale) { it.type == EquipmentType.SCALE },
                GearSection(tr("Water"), Icons.Filled.WaterDrop) { it.type == EquipmentType.WATER },
            )
            sections.forEach { section ->
                val items = data.equipment.filter(section.filter).sortedBy { it.name }
                if (items.isNotEmpty()) {
                    item { SectionHeader(section.title, "${items.size}", section.icon) }
                    items(items, key = { it.id }) { item ->
                        BrewCard {
                            Row(
                                Modifier.fillMaxWidth().combinedClickable(
                                    onClick = { nav.navigate(Routes.equipment(item.id)) },
                                    onLongClick = { toDelete = item },
                                ),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Icon(section.icon, null, tint = MaterialTheme.colorScheme.primary)
                                Spacer(Modifier.width(12.dp))
                                Column(Modifier.weight(1f)) {
                                    Text(item.name, fontWeight = FontWeight.Medium)
                                    if (item.subtitle.isNotEmpty()) {
                                        Text(item.subtitle, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            item {
                BrewCard {
                    LinkRow(tr("Add from presets"), Icons.Filled.ViewModule) { nav.navigate(Routes.PRESETS) }
                    HorizontalDivider(Modifier.padding(vertical = 6.dp))
                    LinkRow(tr("Add custom gear"), Icons.Filled.AddCircleOutline) { nav.navigate(Routes.equipment(Routes.NEW)) }
                }
                Text(tr("Your grinder's scale (clicks, numbers, dial) lets BrewCurve suggest exact grind changes. Filter flow speed and roast suitability are used in the analysis. Long-press an item to delete it."),
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(4.dp))
            }
        }
    }

    toDelete?.let { item ->
        AlertDialog(
            onDismissRequest = { toDelete = null },
            title = { Text(tr("Delete {name}?", "name" to item.name)) },
            confirmButton = {
                TextButton(onClick = { container.repository.deleteEquipment(item.id); toDelete = null }) { Text(tr("Delete"), color = Color(0xFFFF3B30)) }
            },
            dismissButton = { TextButton(onClick = { toDelete = null }) { Text(tr("Cancel")) } },
        )
    }
}

@Composable
private fun LinkRow(title: String, icon: ImageVector, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        com.brewlog.app.ui.components.IconTile(icon, size = 34.dp)
        Spacer(Modifier.width(12.dp))
        Text(title, fontWeight = FontWeight.Medium)
    }
}

@Composable
fun PresetPickerScreen(nav: NavHostController) {
    val container = LocalContainer.current
    val data by container.repository.data.collectAsStateWithLifecycle()
    var search by rememberSaveable { mutableStateOf("") }
    val presetSections = listOf(
        Pair(tr("Brewers")) { p: EquipmentPreset -> p.type == EquipmentType.BREWER && p.method != BrewMethod.ESPRESSO },
        Pair(tr("Espresso machines")) { p: EquipmentPreset -> p.type == EquipmentType.BREWER && p.method == BrewMethod.ESPRESSO },
        Pair(tr("Filters")) { p: EquipmentPreset -> p.type == EquipmentType.FILTER },
        Pair(tr("Grinders")) { p: EquipmentPreset -> p.type == EquipmentType.GRINDER },
        Pair(tr("Kettles")) { p: EquipmentPreset -> p.type == EquipmentType.KETTLE },
        Pair(tr("Scales")) { p: EquipmentPreset -> p.type == EquipmentType.SCALE },
        Pair(tr("Water")) { p: EquipmentPreset -> p.type == EquipmentType.WATER },
    )

    BrewScreen(title = tr("Add gear"), onBack = { nav.popBackStack() }, actions = { TextButton(onClick = { nav.popBackStack() }) { Text(tr("Done")) } }) { padding ->
        CardList(padding) {
            item {
                OutlinedTextField(search, { search = it.take(60) }, Modifier.fillMaxWidth(), singleLine = true,
                    placeholder = { Text(tr("Search")) }, leadingIcon = { Icon(Icons.Filled.Search, null) })
            }
            presetSections.forEach { (sectionTitle, filter) ->
                val presets = EquipmentPreset.all.filter { filter(it) && (search.isBlank() || it.name.contains(search, ignoreCase = true)) }
                if (presets.isNotEmpty()) {
                    item { SectionHeader(sectionTitle) }
                    items(presets, key = { it.name }) { preset ->
                        val added = data.equipment.any { it.name == preset.name }
                        BrewCard(onClick = {
                            if (!added) {
                                container.repository.upsertEquipment(preset.makeEquipment())
                                container.haptics.tap()
                            }
                        }) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Column(Modifier.weight(1f)) {
                                    Text(preset.name, fontWeight = FontWeight.Medium)
                                    val detail = preset.shownNotes.ifEmpty {
                                        preset.grinder?.let { g -> tr("Steps of {step}", "step" to g.formatDelta(g.adjustStep)) + if (g.rangeNote.isEmpty()) "" else " · ${g.shownRange}" } ?: ""
                                    }
                                    if (detail.isNotEmpty()) {
                                        Text(detail, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 2)
                                    }
                                }
                                Icon(if (added) Icons.Filled.CheckCircle else Icons.Filled.AddCircleOutline, contentDescription = tr(if (added) "Added" else "Add"),
                                    tint = if (added) GoodGreen else MaterialTheme.colorScheme.primary)
                            }
                        }
                    }
                }
            }
        }
    }
}

/** Create or edit gear, including grinder scales and filter properties. */
@Composable
fun EquipmentEditorScreen(nav: NavHostController, itemId: String) {
    val container = LocalContainer.current
    val existing = rememberOpened(itemId) { container.repository.data.value.equipment.firstOrNull { it.id == itemId } }
    var name by rememberSaveable { mutableStateOf(existing?.name ?: "") }
    var type by rememberSaveable { mutableStateOf(existing?.type ?: EquipmentType.GRINDER) }
    var method by rememberSaveable { mutableStateOf(existing?.method ?: BrewMethod.V60) }
    var flow by rememberSaveable { mutableStateOf(existing?.filterFlow ?: FilterFlow.MEDIUM) }
    var idealRoast by rememberSaveable { mutableStateOf(existing?.idealRoast) }
    var unit by rememberSaveable { mutableStateOf(existing?.grinder?.unit ?: GrindUnit.CLICKS) }
    var step by rememberSaveable { mutableStateOf<Double?>(existing?.grinder?.step ?: 1.0) }
    var adjust by rememberSaveable { mutableStateOf<Double?>(existing?.grinder?.adjustStep ?: 2.0) }
    var finerIsLower by rememberSaveable { mutableStateOf(existing?.grinder?.finerIsLower ?: true) }
    var rangeNote by rememberSaveable { mutableStateOf(existing?.grinder?.rangeNote ?: "") }
    var defaultGrind by rememberSaveable { mutableStateOf(existing?.grinder?.defaultGrind) }
    var micronsPerStep by rememberSaveable { mutableStateOf(existing?.grinder?.micronsPerStep) }
    var hardness by rememberSaveable { mutableStateOf(existing?.waterHardness) }
    var alkalinity by rememberSaveable { mutableStateOf(existing?.waterAlkalinity) }
    var notes by rememberSaveable { mutableStateOf(existing?.notes ?: "") }

    fun save() {
        val cleanStep = (step ?: 1.0).clamped(0.01, 100.0)
        val item = (existing ?: Equipment(name = "", type = type)).copy(
            name = name.sanitized(InputLimits.MAX_NAME_LENGTH),
            type = type,
            notes = notes.sanitized(InputLimits.MAX_LONG_TEXT),
            method = if (type == EquipmentType.BREWER) method else existing?.method,
            filterFlow = if (type == EquipmentType.FILTER) flow else existing?.filterFlow,
            idealRoast = if (type == EquipmentType.FILTER) idealRoast else existing?.idealRoast,
            grinder = if (type == EquipmentType.GRINDER) {
                GrinderSpec(unit, cleanStep, maxOf((adjust ?: 2.0).clamped(0.01, 100.0), cleanStep), finerIsLower, rangeNote.sanitized(InputLimits.MAX_SHORT_TEXT),
                    defaultGrind = defaultGrind, micronsPerStep = micronsPerStep?.takeIf { it > 0 })
            } else existing?.grinder ?: GrinderSpec(),
            waterHardness = if (type == EquipmentType.WATER) hardness?.clamped(0.0, 500.0) else existing?.waterHardness,
            waterAlkalinity = if (type == EquipmentType.WATER) alkalinity?.clamped(0.0, 500.0) else existing?.waterAlkalinity,
        )
        val current = container.repository.data.value.equipment.firstOrNull { it.id == item.id }
        container.repository.upsertEquipment(mergeEdits(existing, item, current))
        nav.popBackStack()
    }

    BrewScreen(
        title = tr(if (existing == null) "New gear" else "Edit gear"),
        onBack = { nav.popBackStack() },
        actions = {
            TextButton(onClick = ::save, enabled = name.sanitized(InputLimits.MAX_NAME_LENGTH).isNotEmpty()) { Text(tr("Save"), fontWeight = FontWeight.SemiBold) }
        },
    ) { padding ->
        CardList(padding) {
            item {
                BrewCard {
                    OutlinedTextField(name, { name = it.take(80) }, label = { Text(tr("Name")) }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    if (existing == null) {
                        Spacer(Modifier.height(10.dp))
                        Text(tr("Type"), style = MaterialTheme.typography.labelLarge)
                        Spacer(Modifier.height(6.dp))
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            EquipmentType.entries.forEach { t -> PillChip(t.displayName, type == t, t.icon()) { type = t } }
                        }
                    }
                }
            }
            when (type) {
                EquipmentType.BREWER -> item {
                    if (existing?.method == BrewMethod.ESPRESSO) {
                        // An espresso machine has no pour-over method to pick; what matters is how BrewCurve reaches it.
                        EspressoMachineSettingsCard()
                    } else {
                        SectionHeader(tr("Brewer"))
                        Spacer(Modifier.height(8.dp))
                        BrewCard {
                            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                BrewMethod.entries.forEach { m -> PillChip(m.displayName, method == m) { method = m } }
                            }
                        }
                    }
                }
                EquipmentType.FILTER -> item {
                    SectionHeader(tr("Filter paper"))
                    Spacer(Modifier.height(8.dp))
                    BrewCard {
                        Text(tr("Flow speed"), style = MaterialTheme.typography.labelLarge)
                        Spacer(Modifier.height(6.dp))
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            FilterFlow.entries.forEach { f -> PillChip(f.displayName, flow == f) { flow = f } }
                        }
                        Spacer(Modifier.height(10.dp))
                        Text(tr("Designed for"), style = MaterialTheme.typography.labelLarge)
                        Spacer(Modifier.height(6.dp))
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            PillChip(tr("Any roast"), idealRoast == null) { idealRoast = null }
                            RoastLevel.entries.forEach { r -> PillChip(r.displayName, idealRoast == r) { idealRoast = r } }
                        }
                        Text(tr("Faster papers shorten drawdown (less extraction). Slower papers lengthen it. Used in the brew analysis."),
                            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 8.dp))
                    }
                }
                EquipmentType.GRINDER -> item {
                    SectionHeader(tr("Grind scale"))
                    Spacer(Modifier.height(8.dp))
                    BrewCard {
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            GrindUnit.entries.forEach { u -> PillChip(u.displayName, unit == u) { unit = u } }
                        }
                        Spacer(Modifier.height(8.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            NumberField(tr("Smallest step"), step, { step = it }, Modifier.weight(1f), 0.01..100.0, decimals = 2)
                            NumberField(tr("Typical adjustment"), adjust, { adjust = it }, Modifier.weight(1f), 0.01..100.0, decimals = 2)
                        }
                        SwitchRow(tr("Lower number = finer"), finerIsLower) { finerIsLower = it }
                        OutlinedTextField(rangeNote, { rangeNote = it.take(200) }, label = { Text(tr("Pour-over range (e.g. 20–30 clicks)")) },
                            singleLine = true, modifier = Modifier.fillMaxWidth())
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            NumberField(tr("Filter starting point"), defaultGrind, { defaultGrind = it }, Modifier.weight(1f), 0.0..10_000.0, decimals = 2)
                            NumberField(tr("µm per step"), micronsPerStep, { micronsPerStep = it }, Modifier.weight(1f), 0.0..500.0, decimals = 1)
                        }
                        Text(tr("Starting point and µm per step calibrate the grind converter and show recipe grind sizes on this grinder."),
                            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Text(tr("Example: with a typical adjustment of 2, BrewCurve suggests going from 24 to 22 clicks when your brew tastes sour and ran fast."),
                            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 8.dp))
                    }
                }
                EquipmentType.WATER -> item {
                    SectionHeader(tr("Water"))
                    Spacer(Modifier.height(8.dp))
                    BrewCard {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            NumberField(tr("Hardness GH (ppm)"), hardness, { hardness = it }, Modifier.weight(1f), 0.0..500.0, decimals = 0)
                            NumberField(tr("Alkalinity KH (ppm)"), alkalinity, { alkalinity = it }, Modifier.weight(1f), 0.0..500.0, decimals = 0)
                        }
                        if (hardness != null || alkalinity != null) {
                            Text(com.brewlog.app.domain.WaterChemistry.character(hardness ?: 0.0, alkalinity ?: 0.0),
                                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
                else -> Unit
            }
            item {
                SectionHeader(tr("Notes"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    OutlinedTextField(notes, { notes = it.take(2000) }, label = { Text(tr("Notes")) }, minLines = 2, modifier = Modifier.fillMaxWidth())
                }
            }
        }
    }
}

@Composable
fun SettingsScreen(nav: NavHostController) {
    val container = LocalContainer.current
    val settings by container.settings.settings.collectAsStateWithLifecycle()
    val isDemo by container.scale.isDemo.collectAsStateWithLifecycle()
    val state by container.scale.state.collectAsStateWithLifecycle()
    var showScale by remember { mutableStateOf(false) }
    var showPressure by remember { mutableStateOf(false) }
    fun update(transform: (com.brewlog.app.domain.AppSettings) -> com.brewlog.app.domain.AppSettings) = container.settings.update(transform)

    BrewScreen(title = tr("Settings"), onBack = { nav.popBackStack() }) { padding ->
        CardList(padding) {
            item {
                SectionHeader(tr("Language"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    // Changing it builds the screens anew, which would leave a running brew: only when none is running.
                    val language by container.language.collectAsStateWithLifecycle()
                    val brewing = container.activeBrew != null
                    Row(Modifier.alpha(if (brewing) 0.5f else 1f), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Lang.supported.forEach { choice ->
                            PillChip(Lang.name(choice), language == choice) { if (!brewing && language != choice) container.setLanguage(choice) }
                        }
                    }
                }
            }
            item {
                SectionHeader(tr("Scale"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    Row(Modifier.fillMaxWidth().clickable { showScale = true }.padding(vertical = 6.dp)) {
                        Text(container.scale.model.defaultName, Modifier.weight(1f))
                        Text(if (isDemo) tr("Demo") else state.label, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    SwitchRow(tr("Demo scale (simulated pours)"), isDemo) { container.scale.setDemo(it) }
                }
            }
            item { EspressoMachineSettingsCard() }
            item {
                // Settings → Pressure view and the landscape chart (same as iOS).
                SectionHeader(tr("Live shot"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    Text(tr("Pressure view"), style = MaterialTheme.typography.titleSmall)
                    FlowRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        com.brewlog.app.analysis.PressureFocusMode.entries.forEach { option ->
                            FilterChip(
                                selected = settings.pressureFocus == option,
                                onClick = { update { it.copy(pressureFocus = option) } },
                                label = { Text(option.title) },
                            )
                        }
                    }
                    SwitchRow(tr("Landscape chart"), settings.landscapeChart) { v -> update { it.copy(landscapeChart = v) } }
                    Text(
                        tr("Pressure view: Automatic shows a big pressure number and graph while a pressure sensor is connected, for setting the pressure by hand; Always also with the machine's own pressure. Landscape chart: a button on the live chart, and turning the phone, show the charts full screen."),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(top = 4.dp),
                    )
                }
                Spacer(Modifier.height(16.dp))
                // After the shot → steam (GaggiMate): Ask, Switch to steam or Off.
                SectionHeader(tr("After the shot"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    FlowRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        com.brewlog.app.domain.SteamAfterShot.entries.forEach { option ->
                            FilterChip(
                                selected = settings.steamAfterShot == option,
                                onClick = { update { it.copy(steamAfterShot = option) } },
                                label = { Text(option.title) },
                            )
                        }
                    }
                    Text(
                        tr("GaggiMate: switch the machine to steam for the milk when the shot is done, or ask each time. Not on the Decent DE1, whose steam state opens the wand straight away."),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(top = 4.dp),
                    )
                }
            }
            item {
                SectionHeader(tr("Espresso pressure monitor"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    SwitchRow(tr("Enable pressure monitoring"), settings.espressoPressureEnabled) { v ->
                        update { it.copy(espressoPressureEnabled = v) }
                        container.pressure.setEnabled(v)
                    }
                    if (settings.espressoPressureEnabled) {
                        val pressureState by container.pressure.state.collectAsStateWithLifecycle()
                        val isPressureDemo by container.pressure.isDemo.collectAsStateWithLifecycle()
                        val pressureName by container.pressure.connectedName.collectAsStateWithLifecycle()
                        HorizontalDivider(Modifier.padding(vertical = 4.dp))
                        Row(Modifier.fillMaxWidth().clickable { showPressure = true }.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text(tr("BOOKOO espresso monitor"), Modifier.weight(1f))
                            Text(if (isPressureDemo) tr("Demo") else (pressureName ?: pressureState.label), color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        SwitchRow(tr("Demo pressure (simulated shot)"), isPressureDemo) { container.pressure.setDemo(it) }
                    }
                    Text(
                        tr("Connect a BOOKOO Espresso Monitor via Bluetooth to log and graph real-time extraction pressure (up to 12 bar) alongside weight and flow."),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(top = 4.dp),
                    )
                }
            }
            item {
                SectionHeader(tr("Appearance"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        DarkMode.entries.forEach { mode ->
                            PillChip(mode.title, settings.darkMode == mode) {
                                update { it.copy(darkMode = mode) }
                            }
                        }
                    }
                    Spacer(Modifier.height(12.dp))
                    Text(tr("Accent color"), fontWeight = FontWeight.SemiBold)
                    Spacer(Modifier.height(8.dp))
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        com.brewlog.app.domain.AccentChoice.entries.forEach { choice ->
                            PillChip(choice.title, settings.accent == choice, tint = androidx.compose.ui.graphics.Color(choice.light)) {
                                update { it.copy(accent = choice) }
                            }
                        }
                    }
                    HorizontalDivider(Modifier.padding(vertical = 10.dp))
                    SwitchRow(tr("Seasonal look"), settings.seasonal) { v -> update { it.copy(seasonal = v) } }
                    if (settings.seasonal) {
                        SwitchRow(tr("Hats on the titles"), settings.seasonHats) { v -> update { it.copy(seasonHats = v) } }
                        SwitchRow(tr("Snow, leaves and petals"), settings.seasonFalling) { v -> update { it.copy(seasonFalling = v) } }
                        SwitchRow(tr("Surprise when you tap a title"), settings.seasonTaps) { v -> update { it.copy(seasonTaps = v) } }
                        MenuPickerRow(tr("Show"), Icons.Filled.AutoAwesome,
                            com.brewlog.app.domain.Season.entries.map { com.brewlog.app.ui.components.PickerOption(it.raw, it.title) },
                            settings.seasonTheme.ifEmpty { null }, noneLabel = tr("By date")) { v -> update { it.copy(seasonTheme = v.orEmpty()) } }
                    }
                    val chosen = com.brewlog.app.domain.Season.fromRaw(settings.seasonTheme)
                    Text(
                        if (chosen != null) tr("Stays on {season} until you choose By date. It normally shows {dates}.", "season" to chosen.title, "dates" to chosen.shows)
                        else tr("Dresses the app up for the time of year and its feasts, Easter and carnival included. Never while you brew."),
                        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
            item {
                SectionHeader(tr(if (Features.askAi) "Backup & AI" else "Backup"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    LinkRow(tr("Git backup"), Icons.Filled.CloudUpload) { nav.navigate(Routes.GIT_BACKUP) }
                    if (Features.askAi) {
                        HorizontalDivider(Modifier.padding(vertical = 6.dp))
                        LinkRow(tr("Ask Claude (AI)"), Icons.Filled.AutoAwesome) { nav.navigate(Routes.AI) }
                    }
                }
            }
            item {
                SectionHeader(tr("Brew assistant"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    SwitchRow(tr("Suggest beans for today"), settings.dailyBean) { v -> update { it.copy(dailyBean = v) } }
                    Text(tr("On the Brew tab and when you choose beans: what is ready to drink, a change from the last cups, almost empty, decaf in the evening."),
                        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    HorizontalDivider(Modifier.padding(vertical = 10.dp))
                    Text(tr("Auto-start at {weight} g", "weight" to num1(settings.autoStartThreshold)))
                    Slider(settings.autoStartThreshold.toFloat(), { v -> update { it.copy(autoStartThreshold = (v * 2).toInt() / 2.0) } },
                        valueRange = 0.5f..5f, steps = 8)
                    Text(tr("Ping buffer"), style = MaterialTheme.typography.labelLarge)
                    Spacer(Modifier.height(6.dp))
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        PingLeadMode.entries.forEach { mode -> PillChip(mode.title, settings.pingLeadMode == mode) { update { it.copy(pingLeadMode = mode) } } }
                    }
                    Spacer(Modifier.height(8.dp))
                    if (settings.pingLeadMode == PingLeadMode.FIXED) {
                        StepperRow(tr("Ping before target"), "${settings.pingLeadGrams.toInt()} g",
                            onMinus = { update { it.copy(pingLeadGrams = maxOf(0.0, it.pingLeadGrams - 1)) } },
                            onPlus = { update { it.copy(pingLeadGrams = minOf(15.0, it.pingLeadGrams + 1)) } })
                    } else {
                        Text(tr("Reaction time {time} s", "time" to num1(settings.reactionTime)))
                        Slider(settings.reactionTime.toFloat(), { v -> update { it.copy(reactionTime = Math.round(v * 10) / 10.0) } },
                            valueRange = 0.2f..1.5f, steps = 12)
                    }
                    SwitchRow(tr("3-2-1 ticks before each step"), settings.countdownTicks) { v -> update { it.copy(countdownTicks = v) } }
                    if (!settings.countdownTicks) {
                        SwitchRow(tr("3-2-1 ticks before opening or closing the valve"), settings.valveCountdown) { v -> update { it.copy(valveCountdown = v) } }
                    }
                    SwitchRow(tr("Rinse the paper"), settings.rinsePaper) { v -> update { it.copy(rinsePaper = v) } }
                    SwitchRow(tr("Weigh the beans first"), settings.weighBeansFirst) { v -> update { it.copy(weighBeansFirst = v) } }
                    SwitchRow(tr("Chime at target brew time"), settings.finishPing) { v -> update { it.copy(finishPing = v) } }
                    SwitchRow(tr("Keep screen on while brewing"), settings.keepAwake) { v -> update { it.copy(keepAwake = v) } }
                    SwitchRow(tr("I have a refractometer"), settings.refractometer == true) { v -> update { it.copy(refractometer = v) } }
                    Text(tr("Adds the TDS reading to each brew, the extraction to the stats and a calculator to the tools."),
                        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    ReminderRow(settings.reviewReminderMinutes) { v -> update { it.copy(reviewReminderMinutes = v) } }
                    Text(tr("Automatic buffer = your pour rate × reaction time + 1 g, so you hear the ping early enough to stop right on target. Increase the reaction time if you often overpour. Valve ticks (Hario Switch) count down to the moment you open or close the valve. With a scale connected, a brew starts by weighing the beans (you can skip it)."),
                        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            item {
                SectionHeader(tr("Voice"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    SwitchRow(tr("Spoken step prompts"), settings.voicePrompts) { v -> update { it.copy(voicePrompts = v) } }
                    if (settings.voicePrompts) {
                        SwitchRow(tr("Announce the next step ahead"), settings.voicePreview) { v -> update { it.copy(voicePreview = v) } }
                        val voice = LocalContainer.current.voice
                        var speaks by remember { mutableStateOf(true) }
                        TextButton(onClick = {
                            voice.test({
                                com.brewlog.app.domain.StepAnnouncement.text(
                                    com.brewlog.app.domain.RecipeStep(com.brewlog.app.domain.StepKind.BLOOM, 0.0, 45.0))
                            }) { speaks = it }
                        }) { Text(tr("Test voice")) }
                        if (!speaks) {
                            Text(tr("No speech engine available. Install one or turn it on in the Android settings, then test again."),
                                Modifier.padding(bottom = 8.dp), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error)
                        }
                    }
                    Text(tr("Reads each step out loud (\"Pour to 150 grams.\"), so you can keep your eyes on the kettle. Uses the phone's text-to-speech, nothing leaves the device."),
                        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            item {
                SectionHeader(tr("Sound & haptics"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    SwitchRow(tr("Sounds"), settings.soundEnabled) { v -> update { it.copy(soundEnabled = v) } }
                    if (settings.soundEnabled) {
                        Text(tr("Sound"))
                        androidx.compose.foundation.layout.FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            com.brewlog.app.domain.SoundTheme.entries.forEach { theme ->
                                com.brewlog.app.ui.components.PillChip(theme.title, settings.soundTheme == theme) {
                                    update { it.copy(soundTheme = theme) }
                                    container.cue(BrewCue.NEXT_STEP)
                                }
                            }
                        }
                        Text(tr("Volume"))
                        Slider(settings.soundVolume.toFloat(), { v -> update { it.copy(soundVolume = v.toDouble()) } }, valueRange = 0.1f..1f)
                        SwitchRow(tr("Play when the ringer is silent"), settings.silentModeSound) { v -> update { it.copy(silentModeSound = v) } }
                    }
                    SwitchRow(tr("Haptics"), settings.hapticsEnabled) { v -> update { it.copy(hapticsEnabled = v) } }
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onClick = { container.cue(BrewCue.TARGET) }) { Text(tr("Target")) }
                        OutlinedButton(onClick = { container.cue(BrewCue.NEXT_STEP) }) { Text(tr("Next step")) }
                        OutlinedButton(onClick = { container.cue(BrewCue.FINISH) }) { Text(tr("Finish")) }
                    }
                }
            }
            item {
                SectionHeader(tr("Recipes & Feed"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    SwitchRow(tr("Online recipe updates"), settings.onlineRecipes) { v ->
                        update { it.copy(onlineRecipes = v) }
                        if (v) container.recipeFeed.syncIfNeeded(force = true)
                    }
                    Text(
                        tr("Automatically checks for and downloads new and updated recipes from the repository feed."),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    if (settings.onlineRecipes) {
                        val syncing by container.recipeFeed.isSyncing.collectAsStateWithLifecycle()
                        val result by container.recipeFeed.lastResult.collectAsStateWithLifecycle()
                        val error by container.recipeFeed.lastError.collectAsStateWithLifecycle()
                        TextButton(onClick = { container.recipeFeed.syncIfNeeded(force = true) }, enabled = !syncing) {
                            Text(tr(if (syncing) "Checking…" else "Check now"))
                        }
                        (error ?: result.takeIf { !syncing })?.let {
                            Text(it, style = MaterialTheme.typography.bodySmall,
                                color = if (error == null && !it.startsWith(tr("No new recipes"))) MaterialTheme.colorScheme.primary
                                else MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
            }
            item {
                SectionHeader(tr("About & Updates"))
                Spacer(Modifier.height(8.dp))
                val updateState by com.brewlog.app.data.AppUpdater.updateState.collectAsStateWithLifecycle()
                val context = androidx.compose.ui.platform.LocalContext.current
                val scope = androidx.compose.runtime.rememberCoroutineScope()

                BrewCard {
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(tr("Version"), fontWeight = FontWeight.SemiBold)
                            Text("v${BuildConfig.VERSION_NAME}", color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
                        }
                        OutlinedButton(
                            onClick = {
                                scope.launch {
                                    com.brewlog.app.data.AppUpdater.checkForUpdates(BuildConfig.VERSION_NAME)
                                }
                            },
                            enabled = updateState !is com.brewlog.app.data.AppUpdater.UpdateState.Checking &&
                                updateState !is com.brewlog.app.data.AppUpdater.UpdateState.Downloading,
                        ) {
                            Text(tr("Check for updates"))
                        }
                    }

                    when (val state = updateState) {
                        is com.brewlog.app.data.AppUpdater.UpdateState.Checking -> {
                            Spacer(Modifier.height(8.dp))
                            Text(tr("Checking GitHub for updates…"), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.primary)
                        }
                        is com.brewlog.app.data.AppUpdater.UpdateState.UpToDate -> {
                            Spacer(Modifier.height(8.dp))
                            Text(tr("BrewCurve is up to date."), style = MaterialTheme.typography.bodySmall, color = GoodGreen)
                        }
                        is com.brewlog.app.data.AppUpdater.UpdateState.Available -> {
                            Spacer(Modifier.height(10.dp))
                            HorizontalDivider()
                            Spacer(Modifier.height(10.dp))
                            Text(tr("New version available: {version}", "version" to state.info.tagName), fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
                            if (state.info.notes.isNotBlank()) {
                                Text(state.info.notes.take(300), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                            Spacer(Modifier.height(8.dp))
                            PrimaryButton(text = tr("Download and update APK"), onClick = {
                                scope.launch {
                                    com.brewlog.app.data.AppUpdater.downloadAndInstall(context, state.info)
                                }
                            })
                        }
                        is com.brewlog.app.data.AppUpdater.UpdateState.Downloading -> {
                            Spacer(Modifier.height(8.dp))
                            Text(tr("Downloading update: {percent}%…", "percent" to (state.progress * 100).toInt()), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.primary)
                            androidx.compose.material3.LinearProgressIndicator(
                                progress = { state.progress },
                                modifier = Modifier.fillMaxWidth().padding(top = 4.dp),
                            )
                        }
                        is com.brewlog.app.data.AppUpdater.UpdateState.ReadyToInstall -> {
                            Spacer(Modifier.height(8.dp))
                            Text(tr("Download complete. If the installer didn't appear automatically, tap below:"), style = MaterialTheme.typography.bodySmall, color = GoodGreen)
                            Spacer(Modifier.height(8.dp))
                            PrimaryButton(text = tr("Install update now"), onClick = {
                                com.brewlog.app.data.AppUpdater.installApk(context, state.apkFile)
                            })
                        }
                        is com.brewlog.app.data.AppUpdater.UpdateState.Error -> {
                            Spacer(Modifier.height(8.dp))
                            Text(tr("Update check: {message}", "message" to state.message), style = MaterialTheme.typography.bodySmall, color = WarnOrange)
                        }
                        is com.brewlog.app.data.AppUpdater.UpdateState.Idle -> {}
                    }

                    Spacer(Modifier.height(10.dp))
                    Text(
                        tr("BrewCurve has no accounts or ads. Network access is used exclusively for online recipes and app update checks. All brew data stays on this device."),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
    }
    if (showScale) ScaleSheet { showScale = false }
    if (showPressure) PressureMonitorSheet { showPressure = false }
}

/** "Remind me to review": a notification some minutes after a brew that isn't rated yet. */
@Composable
private fun ReminderRow(minutes: Int, onChange: (Int) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(tr("Remind me to review"), Modifier.weight(1f))
        androidx.compose.foundation.layout.Box {
            TextButton(onClick = { open = true }) { Text(com.brewlog.app.brewing.ReviewReminder.title(minutes)) }
            androidx.compose.material3.DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
                com.brewlog.app.brewing.ReviewReminder.choices.forEach { choice ->
                    androidx.compose.material3.DropdownMenuItem(
                        text = { Text(com.brewlog.app.brewing.ReviewReminder.title(choice)) },
                        onClick = { open = false; onChange(choice) },
                    )
                }
            }
        }
    }
}

/** The whole row is the switch, so TalkBack reads it together with its title. */
@Composable
private fun SwitchRow(title: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().toggleable(checked, role = Role.Switch, onValueChange = onChange).heightIn(min = 56.dp).padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f))
        Switch(checked = checked, onCheckedChange = null)
    }
}
