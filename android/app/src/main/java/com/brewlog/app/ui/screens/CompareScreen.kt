package com.brewlog.app.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.CompareArrows
import androidx.compose.material.icons.automirrored.filled.ShowChart
import androidx.compose.material.icons.filled.EditNote
import androidx.compose.material.icons.filled.UnfoldMore
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.brewlog.app.LocalContainer
import com.brewlog.app.analysis.BestCup
import com.brewlog.app.analysis.BrewComparison
import com.brewlog.app.analysis.WeightCleanup
import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.StarScore
import com.brewlog.app.domain.formatDate
import com.brewlog.app.domain.tr
import com.brewlog.app.ui.components.BrewCard
import com.brewlog.app.ui.components.BrewChart
import com.brewlog.app.ui.components.SectionHeader
import com.brewlog.app.ui.theme.GoodGreen

/** How many brews the menu offers; the same beans come first. */
private const val MENU_SIZE = 30

/** Two brews side by side: both curves in one chart and what was different. Port of Views/History/BrewCompareView.swift. */
@Composable
fun CompareScreen(nav: NavHostController, brewId: String) {
    val repo = LocalContainer.current.repository
    val data by repo.data.collectAsStateWithLifecycle()
    var otherId by rememberSaveable { mutableStateOf<String?>(null) }
    val brew = data.brews.firstOrNull { it.id == brewId }
    val other = brew?.let { data.brews.firstOrNull { b -> b.id == otherId } ?: BrewComparison.partner(it, data.brews) }
    if (brew == null || other == null) {
        LaunchedEffect(Unit) { nav.popBackStack() }
        return
    }
    val beans = remember(data.beans) { data.beans.associateBy { it.id } }
    val choices = remember(brew, data.brews) { BrewComparison.candidates(brew, data.brews).take(MENU_SIZE) }
    val samples = remember(brew.id) { repo.samples(brew.id) }
    val otherCurve = remember(other.id) { BestCup.curve(WeightCleanup.despiked(repo.samples(other.id)), 1.0, 1.0) }
    val rows = BrewComparison.rows(brew, beans[brew.beanId], other, beans[other.beanId])

    BrewScreen(title = tr("Compare brews"), onBack = { nav.popBackStack() }) { padding ->
        CardList(padding) {
            item {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    BrewHead(brew, beans[brew.beanId], tr("This brew"), MaterialTheme.colorScheme.primary, Modifier.weight(1f))
                    OtherBrewPicker(other, choices, beans, Modifier.weight(1f)) { otherId = it }
                }
            }
            if (samples.isNotEmpty() || otherCurve.isNotEmpty()) item {
                SectionHeader(tr("Pour curve"), icon = Icons.AutoMirrored.Filled.ShowChart)
                Spacer(Modifier.height(8.dp))
                BrewCard { BrewChart(samples, recipe = null, height = 230.dp, reference = otherCurve, referenceTitle = tr("Other brew")) }
            }
            item {
                SectionHeader(tr("What was different"), icon = Icons.AutoMirrored.Filled.CompareArrows)
                Spacer(Modifier.height(8.dp))
                BrewCard { rows.forEachIndexed { index, row -> ComparisonRow(row, divider = index > 0) } }
            }
            if (brew.notes.isNotEmpty() || other.notes.isNotEmpty()) item {
                SectionHeader(tr("Notes"), icon = Icons.Filled.EditNote)
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        listOf(brew, other).forEach {
                            Text(it.notes.ifEmpty { "–" }, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
                        }
                    }
                }
            }
        }
    }
}

/** Which color a brew has in the chart, when it was and what it was. */
@Composable
private fun BrewHead(brew: Brew, bean: Bean?, title: String, color: Color, modifier: Modifier = Modifier, onClick: (() -> Unit)? = null) {
    BrewCard(modifier, onClick) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(10.dp).clip(CircleShape).background(color))
            Spacer(Modifier.width(6.dp))
            Text(title, Modifier.weight(1f), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (onClick != null) Icon(Icons.Filled.UnfoldMore, tr("Choose another brew"), Modifier.size(18.dp), tint = MaterialTheme.colorScheme.primary)
        }
        Spacer(Modifier.height(6.dp))
        Text(formatDate(brew.date), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
        Text(bean?.name ?: brew.recipeName, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun OtherBrewPicker(other: Brew, choices: List<Brew>, beans: Map<String, Bean>, modifier: Modifier, onPick: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box(modifier) {
        BrewHead(other, beans[other.beanId], tr("Other brew"), GoodGreen) { open = true }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }, modifier = Modifier.heightIn(max = 420.dp)) {
            choices.forEach { choice ->
                DropdownMenuItem(
                    text = {
                        Column {
                            val stars = if (choice.score > 0) " · ${StarScore.text(choice.score)} ★" else ""
                            Text(formatDate(choice.date) + stars, fontWeight = if (choice.id == other.id) FontWeight.Bold else FontWeight.Medium)
                            Text(listOfNotNull(beans[choice.beanId]?.name, choice.recipeName).joinToString(" · "),
                                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                    },
                    onClick = { open = false; onPick(choice.id) },
                )
            }
        }
    }
}

/** What is the same steps back, so the differences stand out. */
@Composable
private fun ComparisonRow(row: BrewComparison.Row, divider: Boolean) {
    if (divider) HorizontalDivider(Modifier.padding(vertical = 9.dp))
    Text(row.title, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    Spacer(Modifier.height(2.dp))
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        listOf(row.left, row.right).forEach { value ->
            Text(
                value.ifEmpty { "–" }, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium,
                fontWeight = if (row.differs) FontWeight.Bold else FontWeight.Normal,
                color = if (row.differs) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}
