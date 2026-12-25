package com.brewlog.app.ui.screens

import com.brewlog.app.ui.components.ListDetail
import com.brewlog.app.ui.components.openedFrame
import com.brewlog.app.ui.components.rememberOpened
import com.brewlog.app.ui.components.BrewerArt
import com.brewlog.app.ui.components.BrewerTile
import com.brewlog.app.ui.components.IconTile
import com.brewlog.app.ui.components.Palette
import com.brewlog.app.ui.components.Segment
import com.brewlog.app.ui.components.SegmentBar
import com.brewlog.app.ui.components.riseIn
import com.brewlog.app.ui.components.shortName
import com.brewlog.app.ui.components.tint
import androidx.compose.material.icons.filled.Scale
import androidx.compose.material.icons.filled.Thermostat
import androidx.compose.material.icons.filled.Timer
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.FormatListNumbered
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.ui.graphics.Brush
import androidx.compose.foundation.clickable
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.filled.Coffee
import androidx.compose.material.icons.filled.FilterAlt
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.filled.LocalCafe
import androidx.compose.material.icons.filled.ToggleOn
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Lightbulb
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.SnapshotStateList
import androidx.compose.runtime.toMutableStateList
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavBackStackEntry
import androidx.navigation.NavHostController
import com.brewlog.app.LocalContainer
import com.brewlog.app.domain.BrewMethod
import com.brewlog.app.domain.EquipmentType
import com.brewlog.app.domain.PourStyle
import com.brewlog.app.domain.Recipe
import com.brewlog.app.domain.RecipeFilter
import com.brewlog.app.domain.RecipeLibrary
import com.brewlog.app.domain.RecipeStep
import com.brewlog.app.domain.StepKind
import com.brewlog.app.domain.TasteProfile
import com.brewlog.app.domain.ValveState
import com.brewlog.app.domain.grams
import com.brewlog.app.domain.mmss
import com.brewlog.app.domain.newId
import com.brewlog.app.domain.pourStyleOf
import com.brewlog.app.domain.validated
import com.brewlog.app.domain.tr
import com.brewlog.app.ui.Routes
import com.brewlog.app.ui.components.BrewCard
import com.brewlog.app.ui.components.MethodBadge
import com.brewlog.app.ui.components.PillChip
import com.brewlog.app.ui.components.SectionHeader
import com.brewlog.app.ui.components.StatView
import com.brewlog.app.ui.components.TasteProfileBars
import com.brewlog.app.ui.components.icon
import com.brewlog.app.ui.switchTab

@Composable
fun RecipeListScreen(nav: NavHostController, tab: NavBackStackEntry) {
    val container = LocalContainer.current
    val context = androidx.compose.ui.platform.LocalContext.current
    val data by container.repository.data.collectAsStateWithLifecycle()
    val settings by container.settings.settings.collectAsStateWithLifecycle()
    var showMenu by remember { mutableStateOf(false) }
    var showImportDialog by remember { mutableStateOf(false) }
    var importResult by remember { mutableStateOf<String?>(null) }

    val filePicker = androidx.activity.compose.rememberLauncherForActivityResult(
        contract = androidx.activity.result.contract.ActivityResultContracts.GetContent(),
    ) { uri ->
        if (uri != null) {
            try {
                val bytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() }
                if (bytes != null) {
                    val summary = com.brewlog.app.data.DataImporter.importData(bytes, container.repository, container.presets)
                    importResult = summary.message
                }
            } catch (e: Exception) {
                importResult = tr("Import failed: {error}", "error" to (e.localizedMessage ?: tr("Unknown error")))
            }
        }
    }

    val opened = rememberOpened(nav, tab) { Routes.recipe(it) }
    // Nothing opened yet: the recipe chosen for the next brew.
    val recipes = data.customRecipes + container.presets
    val chosen = container.activeSetup.recipe.id
    val shownId = (recipes.firstOrNull { it.id == opened.id } ?: recipes.firstOrNull { it.id == chosen } ?: recipes.firstOrNull())?.id
    ListDetail(opened, shownId, detail = { RecipeDetailScreen(nav, it, inPane = true) }) {
    BrewScreen(
        title = tr("Recipes"),
        seasonal = true,
        actions = {
            androidx.compose.foundation.layout.Box {
                IconButton(onClick = { showMenu = true }) {
                    Icon(Icons.Filled.Add, contentDescription = tr("Add or import recipe"))
                }
                DropdownMenu(expanded = showMenu, onDismissRequest = { showMenu = false }) {
                    DropdownMenuItem(
                        text = { Text(tr("New recipe")) },
                        onClick = {
                            showMenu = false
                            nav.navigate(Routes.recipeEditor(Routes.NEW))
                        },
                    )
                    DropdownMenuItem(
                        text = { Text(tr("Import from file…")) },
                        onClick = {
                            showMenu = false
                            showImportDialog = true
                        },
                    )
                    if (data.customRecipes.isNotEmpty()) {
                        DropdownMenuItem(
                            text = { Text(tr("Share my recipes")) },
                            onClick = {
                                showMenu = false
                                val jsonStr = com.brewlog.app.domain.RecipeFile.encode(data.customRecipes)
                                val sendIntent = android.content.Intent().apply {
                                    action = android.content.Intent.ACTION_SEND
                                    putExtra(android.content.Intent.EXTRA_TEXT, jsonStr)
                                    type = "application/json"
                                }
                                val shareIntent = android.content.Intent.createChooser(sendIntent, tr("Share recipes"))
                                context.startActivity(shareIntent)
                            },
                        )
                    }
                }
            }
        },
    ) { padding ->
        CardList(padding) {
            val filter = BrewMethod.entries.firstOrNull { it.name == settings.recipeFilter }
            item(key = "filter") {
                MethodFilterBar(data.customRecipes + container.presets, filter, brewerMethod = brewerMethod(container)) { method ->
                    container.settings.update { it.copy(recipeFilter = method?.name ?: "") }
                }
            }
            recipeSections(data.customRecipes, container.presets, filter) { recipe ->
                RecipeRow(recipe, modifier = Modifier.openedFrame(opened.wide && recipe.id == shownId)) { opened.open(recipe.id) }
            }
        }
    }
    }

    if (showImportDialog) {
        com.brewlog.app.ui.dialogs.ImportFormatDialog(
            onDismissRequest = { showImportDialog = false },
            onSelectFileToImport = {
                showImportDialog = false
                filePicker.launch("*/*")
            },
        )
    }

    importResult?.let { message ->
        AlertDialog(
            onDismissRequest = { importResult = null },
            title = { Text(tr("Import")) },
            text = { Text(message) },
            confirmButton = { TextButton(onClick = { importResult = null }) { Text(tr("OK")) } },
        )
    }
}

@Composable
fun RecipePickerScreen(nav: NavHostController) {
    val container = LocalContainer.current
    val data by container.repository.data.collectAsStateWithLifecycle()
    val yours = brewerMethod(container)
    // Start with the recipes for the brewer you've selected.
    var filter by rememberSaveable { mutableStateOf(yours?.takeIf { it != BrewMethod.UNIVERSAL }) }
    BrewScreen(title = tr("Choose recipe"), onBack = { nav.popBackStack() }) { padding ->
        CardList(padding) {
            item(key = "filter") { MethodFilterBar(data.customRecipes + container.presets, filter, brewerMethod = yours) { filter = it } }
            recipeSections(data.customRecipes, container.presets, filter) { recipe ->
                RecipeRow(recipe, selected = container.activeSetup.recipe.id == recipe.id) {
                    if (recipe.isEspresso) {
                        container.brewMode = "espresso"
                        container.espressoSetup.select(recipe)
                    } else {
                        container.brewMode = "filter"
                        container.setup.select(recipe)
                    }
                    container.haptics.tap()
                    nav.popBackStack()
                }
            }
        }
    }
}

private fun androidx.compose.foundation.lazy.LazyListScope.recipeSections(
    custom: List<Recipe>, presets: List<Recipe>, method: BrewMethod?, row: @Composable (Recipe) -> Unit,
) {
    RecipeFilter.sections(custom, presets, method).forEach { section ->
        val prefix = if (section.isMine) "c-" else ""
        item(key = "h-" + section.title) {
            SectionHeader(section.title, "${section.recipes.size}", section.method?.filterIcon ?: Icons.Filled.Favorite, section.method?.tint)
        }
        items(section.recipes, key = { prefix + it.id }) { row(it) }
    }
}

/** The type of the brewer selected on the Brew tab. */
private fun brewerMethod(container: com.brewlog.app.AppContainer): BrewMethod? =
    container.repository.data.value.equipment
        .firstOrNull { it.id == container.activeSetup.brewerId && it.type == EquipmentType.BREWER }?.method

/** "All" plus one segment per brewer type, all visible at once; a dot marks the type of your brewer.
 *  Tapping the selected segment again shows all recipes. */
@Composable
private fun MethodFilterBar(recipes: List<Recipe>, selection: BrewMethod?, brewerMethod: BrewMethod?, onSelect: (BrewMethod?) -> Unit) {
    val options = listOf(Segment<BrewMethod?>(null, tr("All"), Icons.Filled.GridView, MaterialTheme.colorScheme.primary)) +
        RecipeFilter.methods(recipes).map { Segment<BrewMethod?>(it, it.shortName, it.filterIcon, it.tint, marked = it == brewerMethod) }
    SegmentBar(options, selection, stacked = true) { onSelect(if (it == selection) null else it) }
}

private val BrewMethod.filterIcon: ImageVector
    get() = when (this) {
        BrewMethod.V60 -> Icons.Filled.FilterAlt
        BrewMethod.HYBRID -> Icons.Filled.ToggleOn
        BrewMethod.KALITA -> Icons.Filled.LocalCafe
        BrewMethod.UNIVERSAL -> Icons.Filled.WaterDrop
        BrewMethod.ESPRESSO -> Icons.Filled.Coffee
    }

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun RecipeRow(recipe: Recipe, modifier: Modifier = Modifier, selected: Boolean = false, onClick: () -> Unit) {
    BrewCard(modifier, onClick = onClick) {
        Row(verticalAlignment = Alignment.Top) {
            BrewerTile(recipe.method, size = 64.dp)
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(recipe.name, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold,
                        maxLines = 2, overflow = TextOverflow.Ellipsis)
                    if (selected) Icon(Icons.Filled.CheckCircle, tr("Selected"), tint = MaterialTheme.colorScheme.primary)
                }
                if (recipe.author.isNotEmpty()) {
                    Text(recipe.author, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
                }
                if (recipe.tasteNotes.isNotEmpty()) {
                    Text(recipe.shownTasteNotes, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 2, overflow = TextOverflow.Ellipsis)
                }
                Spacer(Modifier.height(6.dp))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    RecipeFact(recipe.dose.grams(), Icons.Filled.Scale)
                    RecipeFact(recipe.water.grams(), Icons.Filled.WaterDrop)
                    RecipeFact("${recipe.temperature.toInt()}°", Icons.Filled.Thermostat)
                    RecipeFact(recipe.targetTime.mmss(), Icons.Filled.Timer)
                }
            }
        }
    }
}

@Composable
private fun RecipeFact(text: String, icon: ImageVector) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, Modifier.size(14.dp), tint = Palette.tint(icon))
        Spacer(Modifier.width(3.dp))
        Text(text, style = MaterialTheme.typography.labelMedium, maxLines = 1, softWrap = false)
    }
}

/** [inPane]: next to the recipe list, nothing to go back to. */
@Composable
fun RecipeDetailScreen(nav: NavHostController, recipeId: String, inPane: Boolean = false) {
    val container = LocalContainer.current
    val data by container.repository.data.collectAsStateWithLifecycle()
    val recipe = data.customRecipes.firstOrNull { it.id == recipeId } ?: container.presets.firstOrNull { it.id == recipeId }
    var menu by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    if (recipe == null) {
        androidx.compose.runtime.LaunchedEffect(Unit) { if (!inPane) nav.popBackStack() }
        return
    }
    val isCustom = recipe.isCustom == true

    BrewScreen(
        title = recipe.name,
        onBack = if (inPane) null else ({ nav.popBackStack() }),
        actions = {
            IconButton(onClick = { menu = true }) { Icon(Icons.Filled.Edit, contentDescription = tr("Edit")) }
            DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                if (isCustom) {
                    DropdownMenuItem(text = { Text(tr("Edit")) }, leadingIcon = { Icon(Icons.Filled.Edit, null) },
                        onClick = { menu = false; nav.navigate(Routes.recipeEditor(recipe.id)) })
                }
                DropdownMenuItem(text = { Text(tr("Duplicate & edit")) }, leadingIcon = { Icon(Icons.Filled.ContentCopy, null) },
                    onClick = { menu = false; nav.navigate(Routes.recipeEditor(recipe.id, duplicate = true)) })
                if (isCustom) {
                    DropdownMenuItem(text = { Text(tr("Delete")) }, leadingIcon = { Icon(Icons.Filled.Delete, null) },
                        onClick = { menu = false; confirmDelete = true })
                }
            }
        },
        bottomBar = {
            Column(Modifier.padding(16.dp)) {
                PrimaryButton(tr("Brew this"), Icons.Filled.WaterDrop) {
                    if (recipe.isEspresso) {
                        container.brewMode = "espresso"
                        container.espressoSetup.select(recipe)
                    } else {
                        container.brewMode = "filter"
                        container.setup.select(recipe)
                    }
                    // Straight into the brew screen with this recipe.
                    container.startBrewRequested = true
                    nav.switchTab(Routes.BREW)
                }
            }
        },
    ) { padding ->
        CardList(padding) {
            item {
                val tint = recipe.method.tint
                Row(
                    Modifier.fillMaxWidth().riseIn().clip(RoundedCornerShape(24.dp)).background(MaterialTheme.colorScheme.surface)
                        .background(Brush.linearGradient(listOf(tint.copy(alpha = 0.34f), tint.copy(alpha = 0.08f)))).padding(18.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    BrewerArt(recipe.method, level = 0.75f, size = 108.dp)
                    Spacer(Modifier.width(16.dp))
                    Column {
                        MethodBadge(recipe.method)
                        Spacer(Modifier.height(6.dp))
                        Text(recipe.author, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
                        if (recipe.summary.isNotEmpty()) {
                            Spacer(Modifier.height(4.dp))
                            Text(recipe.shownSummary, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
            }
            item {
                SectionHeader(tr("How it should taste"), icon = Icons.Filled.Favorite)
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    if (recipe.tasteNotes.isNotEmpty()) {
                        Text(recipe.shownTasteNotes, style = MaterialTheme.typography.bodyMedium)
                        Spacer(Modifier.height(12.dp))
                    }
                    TasteProfileBars(recipe.taste)
                }
            }
            item {
                SectionHeader(tr("Parameters"), icon = Icons.Filled.Scale)
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    Row {
                        StatView(recipe.dose.grams(), tr("Coffee"))
                        StatView(recipe.water.grams(), tr("Water"))
                        StatView(recipe.ratioText, tr("Ratio"))
                    }
                    Spacer(Modifier.height(10.dp))
                    Row {
                        StatView("${recipe.temperature.toInt()} °C", tr("Temp"))
                        StatView(recipe.targetTime.mmss(), tr("Total time"))
                        StatView("${recipe.flowMin.toInt()}–${recipe.flowMax.toInt()}", tr("Pour g/s"))
                    }
                    HorizontalDivider(Modifier.padding(vertical = 10.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Filled.Tune, null, Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(recipe.shownGrind, style = MaterialTheme.typography.bodyMedium)
                    }
                }
            }
            item {
                SectionHeader(tr("Steps"), icon = Icons.Filled.FormatListNumbered)
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    recipe.steps.forEachIndexed { index, step ->
                        val tint = step.kind.tint
                        val next = recipe.steps.getOrNull(index + 1)?.kind?.tint
                        // The icons on a line running from one step's color into the next.
                        Row(Modifier.height(IntrinsicSize.Min), verticalAlignment = Alignment.Top) {
                            Column(Modifier.fillMaxHeight(), horizontalAlignment = Alignment.CenterHorizontally) {
                                IconTile(step.kind.icon, tint, size = 34.dp)
                                if (next != null) Box(Modifier.width(3.dp).weight(1f).background(Brush.verticalGradient(listOf(tint, next)), alpha = 0.45f))
                            }
                            Spacer(Modifier.width(12.dp))
                            Column(Modifier.weight(1f).padding(top = 6.dp, bottom = 16.dp)) {
                                Text(step.headline, fontWeight = FontWeight.SemiBold)
                                step.shownNote?.takeIf { step.note != null }?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                            }
                            Text(step.time.mmss(), Modifier.padding(start = 8.dp, top = 6.dp), color = tint, fontWeight = FontWeight.Bold)
                        }
                    }
                }
            }
            if (recipe.tips.isNotEmpty()) {
                item {
                    SectionHeader(tr("Tips"), icon = Icons.Filled.Lightbulb)
                    Spacer(Modifier.height(8.dp))
                    BrewCard {
                        recipe.shownTips.forEach { tip ->
                            Row(Modifier.padding(vertical = 4.dp)) {
                                Icon(Icons.Filled.Lightbulb, null, Modifier.size(18.dp), tint = Palette.honey)
                                Spacer(Modifier.width(8.dp))
                                Text(tip, style = MaterialTheme.typography.bodyMedium)
                            }
                        }
                    }
                }
            }
        }
    }

    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text(tr("Delete this recipe?")) },
            confirmButton = {
                TextButton(onClick = { container.repository.deleteRecipe(recipe.id); confirmDelete = false; if (!inPane) nav.popBackStack() }) {
                    Text(tr("Delete"), color = Color(0xFFFF3B30))
                }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text(tr("Cancel")) } },
        )
    }
}

internal class EditableStep(step: RecipeStep) {
    val key = newId()
    var kind by mutableStateOf(step.kind)
    var time by mutableStateOf(step.time)
    var target by mutableStateOf(step.target)
    var valve by mutableStateOf(step.valve)
    var note by mutableStateOf(step.note ?: "")
    var pour by mutableStateOf(step.pour)
    fun toStep() = RecipeStep(kind, time, if (kind.isPour) target ?: 0.0 else null, valve, note.ifBlank { null },
        pour = pour.takeIf { kind.isPour })
}

/** The steps as they are being edited, half-finished ones included. */
internal val stepsSaver = listSaver<SnapshotStateList<EditableStep>, List<Any?>>(
    // The first element is only a marker: listSaver stores nothing for an empty list, and the original steps would be back.
    save = { steps -> listOf(emptyList<Any?>()) + steps.map { listOf(it.kind, it.time, it.target, it.valve, it.note, it.pour) } },
    restore = { saved ->
        saved.drop(1).map {
            EditableStep(RecipeStep(it[0] as StepKind, it[1] as Double, it[2] as Double?, it[3] as ValveState?, it[4] as String, pour = it[5] as PourStyle?))
        }.toMutableStateList()
    },
)

private val tasteSaver = listSaver<TasteProfile, Int>(
    save = { listOf(it.acidity, it.sweetness, it.body, it.clarity) },
    restore = { (acidity, sweetness, body, clarity) -> TasteProfile(acidity, sweetness, body, clarity) },
)

@Composable
fun RecipeEditorScreen(nav: NavHostController, recipeId: String, duplicate: Boolean) {
    val container = LocalContainer.current
    val original = rememberOpened(recipeId) {
        val data = container.repository.data.value
        val base = data.customRecipes.firstOrNull { it.id == recipeId } ?: container.presets.firstOrNull { it.id == recipeId }
        when {
            base == null -> RecipeLibrary.blankRecipe()
            duplicate -> base.copy(id = "custom-" + newId(), name = if (base.isCustom == true) tr("{name} copy", "name" to base.name) else tr("My {name}", "name" to base.name), isCustom = true)
            else -> base
        }
    } ?: return
    var name by rememberSaveable { mutableStateOf(original.name) }
    var author by rememberSaveable { mutableStateOf(original.author) }
    var method by rememberSaveable { mutableStateOf(original.method) }
    var dose by rememberSaveable { mutableStateOf<Double?>(original.dose) }
    var water by rememberSaveable { mutableStateOf<Double?>(original.water) }
    var temperature by rememberSaveable { mutableStateOf<Double?>(original.temperature) }
    var targetTime by rememberSaveable { mutableStateOf(original.targetTime) }
    var flowMin by rememberSaveable { mutableStateOf<Double?>(original.flowMin) }
    var flowMax by rememberSaveable { mutableStateOf<Double?>(original.flowMax) }
    var grind by rememberSaveable { mutableStateOf(original.grind) }
    var tasteNotes by rememberSaveable { mutableStateOf(original.tasteNotes) }
    var summary by rememberSaveable { mutableStateOf(original.summary) }
    var taste by rememberSaveable(stateSaver = tasteSaver) { mutableStateOf(original.taste) }
    val steps = rememberSaveable(saver = stepsSaver) { original.steps.map(::EditableStep).toMutableStateList() }

    fun save() {
        val recipe = original.copy(
            name = name, author = author, method = method,
            dose = dose ?: original.dose, water = water ?: original.water, temperature = temperature ?: original.temperature,
            targetTime = targetTime, flowMin = flowMin ?: original.flowMin, flowMax = flowMax ?: original.flowMax,
            grind = grind, tasteNotes = tasteNotes, summary = summary, taste = taste,
            steps = steps.map { it.toStep() }, isCustom = true,
        ).validated()
        val current = container.repository.data.value.customRecipes.firstOrNull { it.id == recipe.id }
        container.repository.upsertRecipe(mergeEdits(original, recipe, current))
        nav.popBackStack()
    }

    BrewScreen(
        title = if (recipeId == Routes.NEW || duplicate) tr("New recipe") else tr("Edit recipe"),
        onBack = { nav.popBackStack() },
        actions = { TextButton(onClick = ::save) { Text(tr("Save"), fontWeight = FontWeight.SemiBold) } },
    ) { padding ->
        CardList(padding) {
            item {
                SectionHeader(tr("Recipe"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    OutlinedTextField(name, { name = it.take(80) }, label = { Text(tr("Name")) }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(author, { author = it.take(80) }, label = { Text(tr("Author")) }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    Spacer(Modifier.height(8.dp))
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        BrewMethod.entries.forEach { m -> PillChip(m.displayName, method == m) { method = m } }
                    }
                }
            }
            item {
                SectionHeader(tr("Parameters"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        NumberField(tr("Coffee g"), dose, { dose = it }, Modifier.weight(1f), 1.0..150.0)
                        NumberField(tr("Water g"), water, { water = it }, Modifier.weight(1f), 10.0..3000.0, decimals = 0)
                        NumberField(tr("Temp °C"), temperature, { temperature = it }, Modifier.weight(1f), 0.0..100.0, decimals = 0)
                    }
                    Spacer(Modifier.height(8.dp))
                    StepperRow(tr("Total time"), targetTime.mmss(), onMinus = { targetTime = maxOf(30.0, targetTime - 5) },
                        onPlus = { targetTime = minOf(1200.0, targetTime + 5) })
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        NumberField(tr("Min pour g/s"), flowMin, { flowMin = it }, Modifier.weight(1f), 0.5..30.0)
                        NumberField(tr("Max pour g/s"), flowMax, { flowMax = it }, Modifier.weight(1f), 1.0..40.0)
                    }
                    OutlinedTextField(grind, { grind = it.take(200) }, label = { Text(tr("Grind description")) }, modifier = Modifier.fillMaxWidth())
                }
            }
            item {
                SectionHeader(tr("Steps"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    steps.forEachIndexed { index, step ->
                        if (index > 0) HorizontalDivider(Modifier.padding(vertical = 8.dp))
                        StepEditor(step, showValve = method == BrewMethod.HYBRID) { steps.removeAt(index) }
                    }
                    Spacer(Modifier.height(8.dp))
                    OutlinedButton(
                        onClick = {
                            val last = steps.lastOrNull()
                            val lastTarget = steps.lastOrNull { it.kind.isPour }?.target ?: 0.0
                            steps.add(EditableStep(RecipeStep(StepKind.POUR, (last?.time ?: -30.0) + 30, minOf(lastTarget + 50, water ?: 250.0))))
                        },
                        enabled = steps.size < 30,
                    ) { Text(tr("Add step")) }
                    Text(tr("Pour targets are cumulative scale weights. BrewCurve pings a little before each target and chimes when each step starts."),
                        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            item {
                SectionHeader(tr("How it should taste"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    OutlinedTextField(tasteNotes, { tasteNotes = it.take(2000) }, label = { Text(tr("Taste description")) }, minLines = 2, modifier = Modifier.fillMaxWidth())
                    Spacer(Modifier.height(8.dp))
                    TasteStepper(tr("Acidity"), taste.acidity) { taste = taste.copy(acidity = it) }
                    TasteStepper(tr("Sweetness"), taste.sweetness) { taste = taste.copy(sweetness = it) }
                    TasteStepper(tr("Body"), taste.body) { taste = taste.copy(body = it) }
                    TasteStepper(tr("Clarity"), taste.clarity) { taste = taste.copy(clarity = it) }
                    OutlinedTextField(summary, { summary = it.take(2000) }, label = { Text(tr("Summary")) }, minLines = 2, modifier = Modifier.fillMaxWidth())
                }
            }
        }
    }
}

@Composable
private fun TasteStepper(label: String, value: Int, onChange: (Int) -> Unit) {
    StepperRow(label, "$value", onMinus = { onChange((value - 1).coerceIn(1, 5)) }, onPlus = { onChange((value + 1).coerceIn(1, 5)) })
}

@Composable
private fun StepEditor(step: EditableStep, showValve: Boolean, onDelete: () -> Unit) {
    var kindMenu by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Row(Modifier.clickable { kindMenu = true }.padding(4.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(step.kind.icon, null, Modifier.size(18.dp), tint = MaterialTheme.colorScheme.primary)
                Spacer(Modifier.width(6.dp))
                Text(step.kind.title, color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.SemiBold)
                DropdownMenu(expanded = kindMenu, onDismissRequest = { kindMenu = false }) {
                    StepKind.entries.forEach { kind ->
                        DropdownMenuItem(text = { Text(kind.title) }, leadingIcon = { Icon(kind.icon, null) },
                            onClick = { step.kind = kind; kindMenu = false })
                    }
                }
            }
            Spacer(Modifier.weight(1f))
            IconButton(onClick = onDelete) { Icon(Icons.Filled.Delete, contentDescription = tr("Delete step")) }
        }
        StepperRow(tr("Starts at"), step.time.mmss(), onMinus = { step.time = maxOf(0.0, step.time - 5) }, onPlus = { step.time = minOf(1200.0, step.time + 5) })
        if (step.kind.isPour) {
            NumberField(tr("Pour to (g total)"), step.target, { step.target = it }, Modifier.fillMaxWidth(), 0.0..3000.0, decimals = 0)
            if (showValve) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    PillChip(tr("Valve –"), step.valve == null) { step.valve = null }
                    PillChip(tr("Open|valve"), step.valve == ValveState.OPEN) { step.valve = ValveState.OPEN }
                    PillChip(tr("Closed|valve"), step.valve == ValveState.CLOSED) { step.valve = ValveState.CLOSED }
                }
            }
            if (step.kind != StepKind.EXTRACT) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    val auto = tr(if (pourStyleOf(step.note) == PourStyle.CIRCULAR) "Auto (circles)" else "Auto (straight)")
                    PillChip(auto, step.pour == null) { step.pour = null }
                    PillChip(tr("In circles"), step.pour == PourStyle.CIRCULAR) { step.pour = PourStyle.CIRCULAR }
                    PillChip(tr("Straight"), step.pour == PourStyle.STRAIGHT) { step.pour = PourStyle.STRAIGHT }
                }
            }
        }
        OutlinedTextField(step.note, { step.note = it.take(200) }, label = { Text(tr("Note (optional)")) }, singleLine = true, modifier = Modifier.fillMaxWidth())
    }
}
