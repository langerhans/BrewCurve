package com.brewlog.app.ui.screens

import com.brewlog.app.ui.components.ListDetail
import com.brewlog.app.ui.components.OnPageArrived
import com.brewlog.app.ui.components.openedFrame
import com.brewlog.app.ui.components.rememberOpened
import com.brewlog.app.ui.components.rememberShownId
import com.brewlog.app.ui.components.BeanGlyph
import com.brewlog.app.ui.components.BrewSparkline
import com.brewlog.app.ui.components.BrewerTile
import com.brewlog.app.ui.components.Palette
import com.brewlog.app.ui.components.Segment
import com.brewlog.app.ui.components.SegmentBar
import com.brewlog.app.ui.components.SectionHeader
import com.brewlog.app.ui.components.beanWash
import com.brewlog.app.ui.components.rememberBeanColor
import com.brewlog.app.ui.components.rememberBeanPhoto
import com.brewlog.app.ui.components.riseIn
import com.brewlog.app.ui.components.tint
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material.icons.filled.CalendarToday
import androidx.compose.material.icons.filled.Timer
import androidx.compose.material.icons.filled.Tune
import androidx.compose.foundation.Image
import androidx.compose.foundation.border
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.layout.offset
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.style.TextOverflow
import com.brewlog.app.domain.BrewMethod
import com.brewlog.app.ui.JournalSections
import com.brewlog.app.ui.theme.RoundedFont
import androidx.compose.ui.text.withStyle
import androidx.compose.foundation.ExperimentalFoundationApi
import com.brewlog.app.domain.JournalFilter
import androidx.compose.foundation.layout.height
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.filled.Eco
import androidx.compose.material.icons.filled.UnfoldMore
import androidx.compose.material.icons.outlined.StarOutline
import androidx.compose.material.icons.filled.Star
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Coffee
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavBackStackEntry
import androidx.navigation.NavHostController
import com.brewlog.app.LocalContainer
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.appLocale
import com.brewlog.app.domain.formatDate
import com.brewlog.app.domain.mmss
import com.brewlog.app.domain.num1
import com.brewlog.app.domain.tr
import com.brewlog.app.ui.Routes
import com.brewlog.app.ui.components.BrewCard
import com.brewlog.app.ui.components.CapsuleOption
import com.brewlog.app.ui.components.CapsuleSwitch
import com.brewlog.app.ui.components.StarsLabel
import com.brewlog.app.ui.components.icon
import androidx.compose.runtime.rememberCoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Keeps the filter when the phone is folded or unfolded. */
private val journalFilterSaver = androidx.compose.runtime.saveable.listSaver<JournalFilter, Any?>(
    save = { listOf(it.kind.name, it.toReview, it.bean, it.recipe) },
    restore = { JournalFilter(JournalFilter.Kind.valueOf(it[0] as String), it[1] as Boolean, it[2] as String?, it[3] as String?) },
)

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun JournalScreen(nav: NavHostController, tab: NavBackStackEntry) {
    val container = LocalContainer.current
    val data by container.repository.data.collectAsStateWithLifecycle()
    var search by rememberSaveable { mutableStateOf("") }
    var filter by rememberSaveable(stateSaver = journalFilterSaver) { mutableStateOf(JournalFilter()) }
    var journalMode by rememberSaveable { mutableStateOf("journal") }
    var toDelete by remember { mutableStateOf<Brew?>(null) }
    // Worked out only when the data or the filter changed, not each time something else on the screen does.
    val beans = remember(data.beans) { data.beans.associateBy { it.id } }
    val brews = remember(data.brews) { data.brews.sortedByDescending { it.date } }
    val filtered = remember(brews, beans, filter, search) {
        val chosen = if (!filter.isActive) brews else brews.filter { brew ->
            filter.matches(brew.isEspresso, brew.isReviewed, beans[brew.beanId]?.displayName, brew.recipeName)
        }
        if (search.isBlank()) chosen else chosen.filter { brew ->
            val bean = beans[brew.beanId]
            listOfNotNull(brew.recipeName, bean?.name, bean?.roaster, brew.notes).any { it.contains(search, ignoreCase = true) }
        }
    }
    val today = java.time.LocalDate.now()
    val sections = remember(filtered, today) { JournalSections.group(filtered, today) { JournalSections.day(it.date) } }
    val filterBeans = remember(brews, beans) { brews.mapNotNull { beans[it.beanId] }.distinctBy { it.displayName } }
    val filterRecipes = remember(brews) { JournalFilter.options(brews.map { it.recipeName }) }

    val context = androidx.compose.ui.platform.LocalContext.current
    var importResult by remember { mutableStateOf<String?>(null) }
    var showMenu by remember { mutableStateOf(false) }
    var showImportDialog by remember { mutableStateOf(false) }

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

    // Written straight into a file: as shared text, a backup over about 1 MB (photos, curves) made Android end the app.
    val scope = rememberCoroutineScope()
    val backupSaver = androidx.activity.compose.rememberLauncherForActivityResult(
        contract = androidx.activity.result.contract.ActivityResultContracts.CreateDocument("application/json"),
    ) { uri ->
        if (uri != null) scope.launch {
            val message = try {
                withContext(Dispatchers.IO) {
                    val json = com.brewlog.app.data.DataImporter.exportBackup(container.repository)
                    checkNotNull(context.contentResolver.openOutputStream(uri, "wt")).use { it.write(json.toByteArray()) }
                }
                tr("Backup saved")
            } catch (e: Exception) {
                tr("Backup failed: {error}", "error" to (e.localizedMessage ?: tr("Unknown error")))
            }
            android.widget.Toast.makeText(context, message, android.widget.Toast.LENGTH_LONG).show()
        }
    }

    val opened = rememberOpened(nav, tab) { Routes.brewDetail(it) }
    // Nothing opened yet: the latest brew. It stays while you rate it, even when the rating takes it out of the filter:
    // the next tap would otherwise land on another brew.
    val latest = rememberShownId(opened, "${brews.firstOrNull()?.id} $filter $search", (filtered.firstOrNull() ?: brews.firstOrNull())?.id) { id ->
        brews.any { it.id == id }
    }
    // The statistics take the whole width.
    val shownId = latest.takeIf { journalMode == "journal" }
    // The review reminder opens a brew: show it, also when the statistics were open last.
    OnPageArrived(tab) { journalMode = "journal" }
    ListDetail(opened, shownId, detail = { BrewDetailScreen(nav, it, isNew = false, inPane = true) }) {
    BrewScreen(
        title = if (brews.isEmpty()) tr("Journal") else "",
        maxWidth = Dp.Infinity,
        titleContent = if (brews.isNotEmpty()) {
            {
                CapsuleSwitch(
                    options = listOf(
                        CapsuleOption("journal", tr("Journal")),
                        CapsuleOption("stats", tr("Stats")),
                    ),
                    selection = journalMode,
                    onSelectionChanged = { journalMode = it },
                    modifier = Modifier.widthIn(max = 240.dp),
                )
            }
        } else null,
        actions = {
            Box {
                IconButton(onClick = { showMenu = true }) {
                    Icon(
                        Icons.Filled.MoreVert,
                        contentDescription = tr("More"),
                    )
                }
                DropdownMenu(
                    expanded = showMenu,
                    onDismissRequest = { showMenu = false },
                ) {
                    DropdownMenuItem(
                        text = { Text(tr("Import backup / recipes…")) },
                        onClick = {
                            showMenu = false
                            showImportDialog = true
                        },
                    )
                    DropdownMenuItem(
                        text = { Text(tr("Recently deleted")) },
                        onClick = {
                            showMenu = false
                            nav.navigate(Routes.DELETED)
                        },
                    )
                    DropdownMenuItem(
                        text = { Text(tr("Export backup (JSON)")) },
                        onClick = {
                            showMenu = false
                            backupSaver.launch("brewcurve-backup-${java.time.LocalDate.now()}.json")
                        },
                    )
                }
            }
        },
    ) { padding ->
        if (journalMode == "stats") {
            CardList(padding) {
                item {
                    StatsContent(brews = brews, beans = beans, repo = container.repository)
                }
            }
            return@BrewScreen
        }
        if (brews.isEmpty()) {
            Box(Modifier.padding(padding)) {
                EmptyState(
                    title = tr("No coffee here yet"),
                    message = tr("Time for the first one. Every brew you finish is saved here with its pour curve, rating and suggestions."),
                    icon = Icons.Filled.Coffee,
                    action = {
                        Button(onClick = { showImportDialog = true }) {
                            Text(tr("Import recipes or backup"))
                        }
                    },
                )
            }
            return@BrewScreen
        }
        CardList(padding) {
            item {
                OutlinedTextField(search, { search = it.take(80) }, Modifier.fillMaxWidth(), singleLine = true,
                    placeholder = { Text(tr("Recipe, bean, roaster, notes")) }, leadingIcon = { Icon(Icons.Filled.Search, null) })
            }
            item {
                JournalFilterBar(
                    filter = filter,
                    beans = filterBeans,
                    recipes = filterRecipes,
                    onChange = { filter = it },
                )
            }
            if (filtered.isEmpty()) {
                item {
                    BrewCard {
                        Text(tr("No matching brews"), style = MaterialTheme.typography.titleMedium)
                        TextButton(onClick = { filter = JournalFilter(); search = "" }) { Text(tr("Show all")) }
                    }
                }
            }
            if (search.isBlank() && !filter.isActive) item { LastWeekCard(brews) }
            sections.forEach { (title, list) ->
                item(key = "h-$title") { SectionHeader(title, "${list.size}") }
                items(list, key = { it.id }) { brew ->
                    Surface(
                        shape = RoundedCornerShape(20.dp),
                        color = MaterialTheme.colorScheme.surface,
                        modifier = Modifier.animateItem().fillMaxWidth().openedFrame(opened.wide && brew.id == shownId).clip(RoundedCornerShape(20.dp))
                            .combinedClickable(onClick = { opened.open(brew.id) }, onLongClick = { toDelete = brew }),
                    ) {
                        BrewRow(brew, beans[brew.beanId])
                    }
                }
            }
            item {
                Text(tr("Long-press a brew to delete it."), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 4.dp))
            }
        }
    }
    }

    toDelete?.let { brew ->
        AlertDialog(
            onDismissRequest = { toDelete = null },
            title = { Text(tr("Delete this brew?")) },
            text = { Text("${brew.recipeName} · ${formatDate(brew.date, withTime = true)}\n" +
                tr("You can restore it from here for {n} days.", "n" to com.brewlog.app.domain.Trash.DAYS)) },
            confirmButton = {
                TextButton(onClick = { container.repository.deleteBrew(brew.id); toDelete = null }) { Text(tr("Delete"), color = Color(0xFFFF3B30)) }
            },
            dismissButton = { TextButton(onClick = { toDelete = null }) { Text(tr("Cancel")) } },
        )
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
            confirmButton = {
                TextButton(onClick = { importResult = null }) { Text(tr("OK")) }
            },
        )
    }
}

/**
 * The journal's filters in two tidy rows, as on iOS: All / Filter / Espresso as one segmented control, then three
 * equal fields for one bean, one recipe and the brews still to review.
 */
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
private fun JournalFilterBar(filter: JournalFilter, beans: List<com.brewlog.app.domain.Bean>, recipes: List<String>, onChange: (JournalFilter) -> Unit) {
    val haptics = LocalContainer.current.haptics
    androidx.compose.foundation.layout.Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        SegmentBar(
            listOf(
                Segment(JournalFilter.Kind.ALL, tr("All"), Icons.Filled.GridView, MaterialTheme.colorScheme.primary),
                Segment(JournalFilter.Kind.FILTER, tr("Filter"), Icons.Filled.WaterDrop, Palette.sky),
                Segment(JournalFilter.Kind.ESPRESSO, tr("Espresso"), Icons.Filled.Coffee, Palette.mocha),
            ),
            filter.kind,
        ) { onChange(filter.copy(kind = it)) }
        androidx.compose.foundation.layout.Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (beans.isNotEmpty()) BeanChip(beans, filter.bean, Modifier.weight(1f)) { onChange(filter.copy(bean = it)) }
            if (recipes.size > 1) ChoiceChip(tr("Recipe"), tr("Any recipe"), recipes, filter.recipe, Modifier.weight(1f)) { onChange(filter.copy(recipe = it)) }
            FilterField(
                tr("To review"),
                if (filter.toReview) Icons.Filled.Star else Icons.Outlined.StarOutline,
                active = filter.toReview, chevron = false, modifier = Modifier.weight(1f),
            ) { onChange(filter.copy(toReview = !filter.toReview)); haptics.tap() }
        }
    }
}

/** One filter as an equal-width field: icon, what's chosen (or the filter's name), a chevron for menus. Active ones are tinted. */
@Composable
private fun FilterField(title: String, icon: androidx.compose.ui.graphics.vector.ImageVector, active: Boolean, chevron: Boolean = true,
                        modifier: Modifier = Modifier, onClick: () -> Unit) {
    val accent = Palette.tint(icon)
    val color = if (active) accent else MaterialTheme.colorScheme.onSurface
    androidx.compose.material3.Surface(
        onClick = onClick,
        modifier = modifier.height(38.dp),
        shape = RoundedCornerShape(10.dp),
        color = if (active) accent.copy(alpha = 0.18f) else MaterialTheme.colorScheme.surface,
        border = if (active) androidx.compose.foundation.BorderStroke(1.dp, accent) else null,
    ) {
        androidx.compose.foundation.layout.Row(Modifier.padding(horizontal = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(icon, null, tint = accent, modifier = Modifier.size(16.dp))
            androidx.compose.foundation.layout.Spacer(Modifier.width(5.dp))
            Text(title, Modifier.weight(1f), color = color, style = MaterialTheme.typography.labelLarge, maxLines = 1,
                overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
            if (chevron) Icon(Icons.Filled.UnfoldMore, null, tint = color.copy(alpha = 0.7f), modifier = Modifier.size(14.dp))
        }
    }
}

/** The Bean chip: beans grouped under their roaster; the chip shows just the bean's name. */
@Composable
private fun BeanChip(beans: List<com.brewlog.app.domain.Bean>, selection: String?, modifier: Modifier = Modifier, onSelect: (String?) -> Unit) {
    var open by remember { mutableStateOf(false) }
    val chosen = beans.firstOrNull { it.displayName == selection }
    val groups = beans.groupBy { it.roaster.trim() }.toList()
        .sortedWith(compareBy<Pair<String, List<com.brewlog.app.domain.Bean>>> { it.first.isEmpty() }.thenBy { it.first.lowercase() })
    Box(modifier) {
        FilterField(chosen?.name ?: tr("Bean"), Icons.Filled.Eco, active = selection != null, modifier = Modifier.fillMaxWidth()) { open = true }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            DropdownMenuItem(text = { Text(tr("Any bean")) }, onClick = { onSelect(null); open = false })
            groups.forEach { (roaster, list) ->
                Text(roaster.ifEmpty { tr("No roaster") }, style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.primary, modifier = Modifier.padding(start = 12.dp, top = 8.dp, bottom = 2.dp))
                list.sortedBy { it.name.lowercase() }.forEach { bean ->
                    DropdownMenuItem(
                        text = { Text(if (bean.displayName == selection) "✓ ${bean.name}" else bean.name) },
                        onClick = { onSelect(bean.displayName); open = false },
                    )
                }
            }
        }
    }
}

/** A chip that opens a menu: "Any …" or one of the options. */
@Composable
private fun ChoiceChip(title: String, anyTitle: String, options: List<String>, selection: String?, modifier: Modifier = Modifier, onSelect: (String?) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box(modifier) {
        FilterField(selection ?: title, Icons.AutoMirrored.Filled.MenuBook, active = selection != null, modifier = Modifier.fillMaxWidth()) { open = true }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            DropdownMenuItem(text = { Text(anyTitle) }, onClick = { onSelect(null); open = false })
            options.forEach { option ->
                DropdownMenuItem(
                    text = { Text(if (option == selection) "✓ $option" else option) },
                    onClick = { onSelect(option); open = false },
                )
            }
        }
    }
}

/** The last seven days as beans, one per day with coffee, next to the week's cups and average rating. */
@Composable
private fun LastWeekCard(brews: List<Brew>) {
    val week = JournalSections.lastWeek(brews.map { JournalSections.day(it.date) })
    val cups = week.sumOf { it.second }
    val rated = brews.filter { it.rating > 0 && JournalSections.day(it.date) >= week.first().first }
    BrewCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("$cups", style = MaterialTheme.typography.headlineLarge, fontWeight = FontWeight.Bold, fontFamily = RoundedFont)
            Spacer(Modifier.width(6.dp))
            Text(tr(if (cups == 1) "cup in 7 days" else "cups in 7 days"), Modifier.weight(1f), color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (rated.isNotEmpty()) {
                Icon(Icons.Filled.Star, tr("Average rating"), tint = Palette.honey, modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(3.dp))
                Text(num1(rated.map { it.score }.average()), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            }
        }
        Spacer(Modifier.height(12.dp))
        Row {
            week.forEachIndexed { index, (day, count) ->
                Column(Modifier.weight(1f).riseIn(index), horizontalAlignment = Alignment.CenterHorizontally) {
                    Box {
                        BeanGlyph(Modifier.size(26.dp, 32.dp), filled = count > 0)
                        if (count > 1) Text("$count", Modifier.align(Alignment.TopEnd).offset(8.dp, (-4).dp).clip(RoundedCornerShape(50))
                            .background(MaterialTheme.colorScheme.primary).padding(horizontal = 5.dp),
                            style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.onPrimary)
                    }
                    Spacer(Modifier.height(4.dp))
                    Text(day.dayOfWeek.getDisplayName(java.time.format.TextStyle.NARROW, appLocale()), style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.SemiBold,
                        color = if (index == 6) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
    }
}

/** A brew with the bean's photo (or its brewer drawn, as full as it was good), its numbers and a small pour curve. */
@Composable
private fun BrewRow(brew: Brew, bean: com.brewlog.app.domain.Bean?) {
    val method = brew.recipe?.method ?: BrewMethod.UNIVERSAL
    val photo = rememberBeanPhoto(bean?.id, 60.dp)
    Row(Modifier.beanWash(bean?.let { rememberBeanColor(it) }).padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
        Box {
            if (photo != null) {
                Image(photo, null, Modifier.size(60.dp).clip(RoundedCornerShape(16.dp)), contentScale = ContentScale.Crop)
            } else {
                BrewerTile(method, level = if (brew.score > 0) (brew.score / 5).toFloat() else 0.5f, size = 60.dp)
            }
            // What stood out in the taste.
            brew.feedback.minByOrNull { it.ordinal }?.let { taste ->
                Box(Modifier.align(Alignment.BottomEnd).offset(5.dp, 5.dp).size(22.dp).clip(CircleShape)
                    .background(MaterialTheme.colorScheme.surface).border(1.dp, taste.tint.copy(alpha = 0.5f), CircleShape),
                    contentAlignment = Alignment.Center) { Icon(taste.icon, taste.title, Modifier.size(13.dp), tint = taste.tint) }
            }
        }
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Text(brew.recipeName, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, maxLines = 1,
                overflow = TextOverflow.Ellipsis)
            // The bean, then its roaster a shade lighter, so the two don't run together.
            Text(
                androidx.compose.ui.text.buildAnnotatedString {
                    append(bean?.name ?: tr("No beans"))
                    if (bean != null && bean.roaster.isNotEmpty()) {
                        withStyle(androidx.compose.ui.text.SpanStyle(color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f))) {
                            append("  ·  " + bean.roaster)
                        }
                    }
                },
                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Row(verticalAlignment = Alignment.CenterVertically) {
                BrewFact(formatDate(brew.date), Icons.Filled.CalendarToday)
                BrewFact(brew.totalTime.mmss(), Icons.Filled.Timer)
                if (brew.grindDisplay.isNotEmpty()) BrewFact(brew.grindDisplay, Icons.Filled.Tune)
            }
        }
        Spacer(Modifier.width(8.dp))
        Column(horizontalAlignment = Alignment.End) {
            if (brew.rating > 0) {
                StarsLabel(brew.score)
            } else if (!brew.isReviewed) {
                Text(tr("Review"), Modifier.clip(RoundedCornerShape(50)).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.16f))
                    .padding(horizontal = 8.dp, vertical = 3.dp),
                    style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
            }
            Spacer(Modifier.height(6.dp))
            BrewSparkline(brew.id, method.tint, Modifier.size(52.dp, 24.dp))
        }
    }
}

@Composable
private fun BrewFact(text: String, icon: androidx.compose.ui.graphics.vector.ImageVector) {
    Icon(icon, null, Modifier.size(12.dp), tint = Palette.tint(icon))
    Spacer(Modifier.width(3.dp))
    Text(text, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1,
        overflow = TextOverflow.Ellipsis)
    Spacer(Modifier.width(8.dp))
}
