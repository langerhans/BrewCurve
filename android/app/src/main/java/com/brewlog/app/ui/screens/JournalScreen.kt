package com.brewlog.app.ui.screens

import androidx.compose.ui.text.withStyle
import androidx.compose.foundation.ExperimentalFoundationApi
import com.brewlog.app.domain.JournalFilter
import androidx.compose.material3.FilterChip
import androidx.compose.material3.SegmentedButton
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
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.brewlog.app.LocalContainer
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.TasteFeedback
import com.brewlog.app.domain.fmt1
import com.brewlog.app.domain.formatDate
import com.brewlog.app.domain.mmss
import com.brewlog.app.ui.Routes
import com.brewlog.app.ui.components.BrewCard
import com.brewlog.app.ui.components.CapsuleOption
import com.brewlog.app.ui.components.CapsuleSwitch
import com.brewlog.app.ui.components.StarsLabel
import com.brewlog.app.ui.components.StatView
import com.brewlog.app.ui.components.icon
import com.brewlog.app.ui.theme.GoodGreen
import com.brewlog.app.ui.theme.WarnOrange

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun JournalScreen(nav: NavHostController) {
    val container = LocalContainer.current
    val data by container.repository.data.collectAsStateWithLifecycle()
    var search by rememberSaveable { mutableStateOf("") }
    var filter by remember { mutableStateOf(JournalFilter()) }
    var journalMode by rememberSaveable { mutableStateOf("journal") }
    var toDelete by remember { mutableStateOf<Brew?>(null) }
    val beans = data.beans.associateBy { it.id }
    val brews = data.brews.sortedByDescending { it.date }
    val chosen = if (!filter.isActive) brews else brews.filter { brew ->
        filter.matches(brew.isEspresso, brew.isReviewed, beans[brew.beanId]?.displayName, brew.recipeName)
    }
    val filtered = if (search.isBlank()) chosen else chosen.filter { brew ->
        val bean = beans[brew.beanId]
        listOfNotNull(brew.recipeName, bean?.name, bean?.roaster, brew.notes).any { it.contains(search, ignoreCase = true) }
    }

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
                importResult = "Import failed: ${e.localizedMessage ?: "Unknown error"}"
            }
        }
    }

    BrewScreen(
        title = if (brews.isEmpty()) "Journal" else "",
        titleContent = if (brews.isNotEmpty()) {
            {
                CapsuleSwitch(
                    options = listOf(
                        CapsuleOption("journal", "Journal"),
                        CapsuleOption("stats", "Stats"),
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
                        contentDescription = "More",
                    )
                }
                DropdownMenu(
                    expanded = showMenu,
                    onDismissRequest = { showMenu = false },
                ) {
                    DropdownMenuItem(
                        text = { Text("Import backup / recipes…") },
                        onClick = {
                            showMenu = false
                            showImportDialog = true
                        },
                    )
                    DropdownMenuItem(
                        text = { Text("Export backup (JSON)") },
                        onClick = {
                            showMenu = false
                            val jsonStr = com.brewlog.app.data.DataImporter.exportBackup(container.repository)
                            val sendIntent = android.content.Intent().apply {
                                action = android.content.Intent.ACTION_SEND
                                putExtra(android.content.Intent.EXTRA_TEXT, jsonStr)
                                type = "application/json"
                            }
                            context.startActivity(android.content.Intent.createChooser(sendIntent, "Export BrewLog Backup"))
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
                    title = "No coffee here yet",
                    message = "Time for the first one. Every brew you finish is saved here with its pour curve, rating and suggestions.",
                    icon = Icons.Filled.Coffee,
                    action = {
                        Button(onClick = { showImportDialog = true }) {
                            Text("Import recipes or backup")
                        }
                    },
                )
            }
            return@BrewScreen
        }
        CardList(padding) {
            item {
                OutlinedTextField(search, { search = it.take(80) }, Modifier.fillMaxWidth(), singleLine = true,
                    placeholder = { Text("Recipe, bean, roaster, notes") }, leadingIcon = { Icon(Icons.Filled.Search, null) })
            }
            item {
                JournalFilterBar(
                    filter = filter,
                    beans = brews.mapNotNull { beans[it.beanId] }.distinctBy { it.displayName },
                    recipes = JournalFilter.options(brews.map { it.recipeName }),
                    onChange = { filter = it },
                )
            }
            if (filtered.isEmpty()) {
                item {
                    BrewCard {
                        Text("No matching brews", style = MaterialTheme.typography.titleMedium)
                        TextButton(onClick = { filter = JournalFilter(); search = "" }) { Text("Show all") }
                    }
                }
            }
            if (search.isBlank() && !filter.isActive) {
                item {
                    val rated = brews.filter { it.rating > 0 }
                    val weekAgo = System.currentTimeMillis() - 7 * 86_400_000L
                    BrewCard {
                        Row {
                            StatView("${brews.size}", "Brews")
                            StatView("${brews.count { it.date > weekAgo }}", "This week")
                            StatView(if (rated.isEmpty()) "–" else fmt1(rated.map { it.score }.average()) + "★", "Avg rating")
                        }
                    }
                }
            }
            items(filtered, key = { it.id }) { brew ->
                Surface(
                    shape = RoundedCornerShape(20.dp),
                    color = MaterialTheme.colorScheme.surface,
                    modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp))
                        .combinedClickable(onClick = { nav.navigate(Routes.brewDetail(brew.id)) }, onLongClick = { toDelete = brew }),
                ) {
                    BrewRow(brew, beans[brew.beanId])
                }
            }
            item {
                Text("Long-press a brew to delete it.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 4.dp))
            }
        }
    }

    toDelete?.let { brew ->
        AlertDialog(
            onDismissRequest = { toDelete = null },
            title = { Text("Delete this brew?") },
            text = { Text("${brew.recipeName} · ${formatDate(brew.date, withTime = true)}") },
            confirmButton = {
                TextButton(onClick = { container.repository.deleteBrew(brew.id); toDelete = null }) { Text("Delete", color = Color(0xFFFF3B30)) }
            },
            dismissButton = { TextButton(onClick = { toDelete = null }) { Text("Cancel") } },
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
            title = { Text("Import") },
            text = { Text(message) },
            confirmButton = {
                TextButton(onClick = { importResult = null }) { Text("OK") }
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
        val kinds = JournalFilter.Kind.entries.toList()
        androidx.compose.material3.SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
            kinds.forEachIndexed { index, kind ->
                SegmentedButton(
                    selected = filter.kind == kind,
                    onClick = { onChange(filter.copy(kind = kind)); haptics.tap() },
                    shape = androidx.compose.material3.SegmentedButtonDefaults.itemShape(index, kinds.size),
                    icon = {},
                ) { Text(kind.title, maxLines = 1) }
            }
        }
        androidx.compose.foundation.layout.Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (beans.isNotEmpty()) BeanChip(beans, filter.bean, Modifier.weight(1f)) { onChange(filter.copy(bean = it)) }
            if (recipes.size > 1) ChoiceChip("Recipe", recipes, filter.recipe, Modifier.weight(1f)) { onChange(filter.copy(recipe = it)) }
            FilterField(
                "To review",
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
    val color = if (active) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface
    androidx.compose.material3.Surface(
        onClick = onClick,
        modifier = modifier.height(38.dp),
        shape = RoundedCornerShape(10.dp),
        color = if (active) MaterialTheme.colorScheme.primary.copy(alpha = 0.16f) else MaterialTheme.colorScheme.surfaceVariant,
        border = if (active) androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.primary) else null,
    ) {
        androidx.compose.foundation.layout.Row(Modifier.padding(horizontal = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(icon, null, tint = color, modifier = Modifier.size(16.dp))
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
        FilterField(chosen?.name ?: "Bean", Icons.Filled.Eco, active = selection != null, modifier = Modifier.fillMaxWidth()) { open = true }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            DropdownMenuItem(text = { Text("Any bean") }, onClick = { onSelect(null); open = false })
            groups.forEach { (roaster, list) ->
                Text(roaster.ifEmpty { "No roaster" }, style = MaterialTheme.typography.labelMedium,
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
private fun ChoiceChip(title: String, options: List<String>, selection: String?, modifier: Modifier = Modifier, onSelect: (String?) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box(modifier) {
        FilterField(selection ?: title, Icons.AutoMirrored.Filled.MenuBook, active = selection != null, modifier = Modifier.fillMaxWidth()) { open = true }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            DropdownMenuItem(text = { Text("Any ${title.lowercase()}") }, onClick = { onSelect(null); open = false })
            options.forEach { option ->
                DropdownMenuItem(
                    text = { Text(if (option == selection) "✓ $option" else option) },
                    onClick = { onSelect(option); open = false },
                )
            }
        }
    }
}

@Composable
private fun BrewRow(brew: Brew, bean: com.brewlog.app.domain.Bean?) {
    val tint = when {
        TasteFeedback.PERFECT in brew.feedback -> GoodGreen
        brew.feedback.isNotEmpty() -> WarnOrange
        else -> MaterialTheme.colorScheme.primary
    }
    val icon = brew.feedback.minByOrNull { it.ordinal }?.icon ?: Icons.Filled.Coffee
    Row(Modifier.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(46.dp).clip(RoundedCornerShape(12.dp)).background(tint.copy(alpha = 0.15f)), contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = tint)
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(brew.recipeName, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            // The bean, then its roaster a shade lighter, so the two don't run together.
            Text(
                androidx.compose.ui.text.buildAnnotatedString {
                    append(bean?.name ?: "No beans")
                    if (bean != null && bean.roaster.isNotEmpty()) {
                        withStyle(androidx.compose.ui.text.SpanStyle(color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f))) {
                            append("  ·  " + bean.roaster)
                        }
                    }
                },
                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1,
            )
            Text(
                listOfNotNull(formatDate(brew.date), brew.totalTime.mmss(), brew.grindDisplay.ifEmpty { null }).joinToString(" · "),
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        Column(horizontalAlignment = Alignment.End) {
            if (brew.rating > 0) StarsLabel(brew.score)
            if (!brew.isReviewed) {
                Text("Review", style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
            }
        }
    }
}
