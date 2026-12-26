@file:OptIn(ExperimentalLayoutApi::class)

package com.brewlog.app.ui.screens

import androidx.compose.material.icons.filled.Star
import com.brewlog.app.ui.components.tint
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Autorenew
import androidx.compose.material.icons.automirrored.filled.CompareArrows
import androidx.compose.material.icons.automirrored.filled.ShowChart
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Build
import androidx.compose.material.icons.filled.Coffee
import androidx.compose.material.icons.filled.Eco
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Thermostat
import androidx.compose.material.icons.filled.Timer
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material3.HorizontalDivider
import com.brewlog.app.domain.BrewMistake
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.brewlog.app.LocalContainer
import com.brewlog.app.analysis.BrewAnalysis
import com.brewlog.app.analysis.analyze
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.BrewMethod
import com.brewlog.app.domain.PressureSample
import com.brewlog.app.domain.StarScore
import com.brewlog.app.domain.StepKind
import com.brewlog.app.domain.TasteAspect
import com.brewlog.app.domain.TasteFeedback
import com.brewlog.app.domain.formatDate
import com.brewlog.app.domain.grams
import com.brewlog.app.domain.grams1
import com.brewlog.app.domain.mmss
import com.brewlog.app.domain.num1
import com.brewlog.app.domain.roundHalfAway
import com.brewlog.app.domain.sanitized
import com.brewlog.app.domain.tr
import com.brewlog.app.ui.Routes
import com.brewlog.app.ui.components.BeanBurst
import com.brewlog.app.ui.components.AspectRow
import com.brewlog.app.ui.components.BeanVerdictChips
import com.brewlog.app.ui.components.BestOutOfItButton
import com.brewlog.app.ui.components.BrewCard
import com.brewlog.app.ui.components.BrewChart
import com.brewlog.app.ui.components.FilterIcon
import com.brewlog.app.ui.components.IconCircle
import com.brewlog.app.ui.components.MethodBadge
import com.brewlog.app.ui.components.PillChip
import com.brewlog.app.ui.components.SectionHeader
import com.brewlog.app.ui.components.StarRating
import com.brewlog.app.ui.components.StatView
import com.brewlog.app.ui.components.WindowShape
import com.brewlog.app.ui.components.color
import com.brewlog.app.ui.components.icon
import com.brewlog.app.ui.components.rememberWindowShape
import com.brewlog.app.ui.components.suggestionIcon
import com.brewlog.app.ui.switchTab
import com.brewlog.app.ui.theme.GoodGreen
import com.brewlog.app.ui.theme.WarnOrange
import kotlin.math.abs
import kotlin.math.max

/** Post-brew review (rating, taste, analysis, suggestions). Also the journal detail screen. [inPane]: next to the journal, nothing to go back to. */
@Composable
fun BrewDetailScreen(nav: NavHostController, brewId: String, isNew: Boolean, inPane: Boolean = false) {
    val container = LocalContainer.current
    val repo = container.repository
    val data by repo.data.collectAsStateWithLifecycle()
    val brew = data.brews.firstOrNull { it.id == brewId }
    val context = androidx.compose.ui.platform.LocalContext.current
    // Android 13+: ask once for notifications, right after the first brew, so the review reminder can show.
    val askNotifications = androidx.activity.compose.rememberLauncherForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.RequestPermission(),
    ) {}
    LaunchedEffect(isNew) {
        if (!isNew || android.os.Build.VERSION.SDK_INT < 33 || container.settings.current.reviewReminderMinutes <= 0) return@LaunchedEffect
        val granted = androidx.core.content.ContextCompat.checkSelfPermission(context, android.Manifest.permission.POST_NOTIFICATIONS) ==
            android.content.pm.PackageManager.PERMISSION_GRANTED
        val prefs = container.preferences
        if (!granted && !prefs.getBoolean("askedNotifications", false)) {
            prefs.edit().putBoolean("askedNotifications", true).apply()
            askNotifications.launch(android.Manifest.permission.POST_NOTIFICATIONS)
        }
    }
    // Reviewed or discarded: the reminder isn't needed anymore.
    val reviewed = brew?.isReviewed ?: true
    LaunchedEffect(reviewed) {
        if (reviewed) com.brewlog.app.brewing.ReviewReminder.cancel(context, brewId)
    }
    if (brew == null) {
        // Deleted from the editor, the journal is in front already.
        LaunchedEffect(Unit) { if (nav.currentDestination?.route?.startsWith("brewDetail") == true) nav.popBackStack() }
        return
    }
    val samples = remember(brewId) { repo.samples(brewId) }
    val machineSamples = remember(brewId) { repo.machineSamples(brewId) }
    // The best other cup with this recipe and bean, to compare the curve with.
    val bestCup = remember(brewId, data.brews) {
        com.brewlog.app.analysis.BestCup.pick(data.brews, brew.recipeId, brew.beanId, brew.targetWater, excluding = brewId)
    }
    val bestCurve = remember(bestCup?.id, brew.targetWater) {
        bestCup?.let {
            com.brewlog.app.analysis.BestCup.curve(com.brewlog.app.analysis.WeightCleanup.despiked(repo.samples(it.id)), it.targetWater, brew.targetWater)
        } ?: emptyList()
    }
    val bean = data.beans.firstOrNull { it.id == brew.beanId }
    val presets = container.presets
    val analysis = remember(brew, data.brews, bean, samples, presets, machineSamples) {
        brew.analyze(data.brews, bean, samples, presets, machineSamples)
    }
    val pressure = remember(machineSamples) { machineSamples.map { PressureSample(it.t, it.p) } }

    // Remember the grind the analysis suggests, so the next brew of this bean starts there.
    LaunchedEffect(analysis?.suggestedGrind) {
        if (analysis != null && brew.suggestedGrind != analysis.suggestedGrind) {
            repo.updateBrew(brewId) { it.copy(suggestedGrind = analysis.suggestedGrind) }
        }
    }

    // A shot of 0 s, nothing in the cup: highlight "Discard brew".
    val mistake = if (isNew) {
        BrewMistake.check(brew.recipe?.method?.isEspresso == true, brew.usedScale, brew.totalTime, brew.finalWeight, brew.targetWater)
    } else null
    var confirmDiscard by remember { mutableStateOf(false) }
    if (confirmDiscard) {
        androidx.compose.material3.AlertDialog(
            onDismissRequest = { confirmDiscard = false },
            title = { Text(tr("Discard this brew?")) },
            text = { Text(tr("The beans are put back. You can restore the brew from the journal for {n} days.", "n" to com.brewlog.app.domain.Trash.DAYS)) },
            confirmButton = {
                TextButton(onClick = {
                    confirmDiscard = false
                    // The screen closes by itself: the brew is gone from the data.
                    repo.deleteBrew(brewId, putBack = true)
                }) { Text(tr("Discard brew"), color = Color(0xFFD32F2F)) }
            },
            dismissButton = { TextButton(onClick = { confirmDiscard = false }) { Text(tr("Keep it")) } },
        )
    }

    // Unfolded: how it tasted on the left, the curve and what to try next on the right.
    val wide = !inPane && rememberWindowShape(null) == WindowShape.WIDE
    BrewScreen(
        maxWidth = if (wide) Dp.Infinity else 640.dp,
        title = if (isNew) tr("How was it?") else brew.recipeName,
        onBack = if (isNew || inPane) null else ({ nav.popBackStack() }),
        actions = {
            if (isNew) {
                TextButton(onClick = { nav.popBackStack() }) { Text(tr("Save"), fontWeight = FontWeight.SemiBold) }
            } else {
                TextButton(onClick = { nav.navigate(Routes.brewEditor(brew.id)) }) {
                    Text(tr("Edit"), fontWeight = FontWeight.SemiBold)
                }
            }
        },
    ) { padding ->
        val taste: LazyListScope.() -> Unit = {
            if (isNew && mistake != null) {
                item { MistakeCard(mistake, brew, onDiscard = { confirmDiscard = true }) }
            }
            item { SummaryCard(brew) }
            item { CupRatingCard(brew) }
            if (bean != null) item { CoffeeVerdictCard(bean) }
        }
        val hasCurve = brew.usedScale && brew.recipe != null && samples.isNotEmpty()
        val curveAndTips: LazyListScope.() -> Unit = {
            if (hasCurve && brew.recipe != null) {
                item {
                    SectionHeader(tr("Pour curve"), icon = Icons.AutoMirrored.Filled.ShowChart)
                    Spacer(Modifier.height(8.dp))
                    BrewCard { BrewChart(samples, brew.recipe, height = 230.dp, showFlowRange = true, pressureSamples = pressure, reference = bestCurve) }
                }
            }
            if (brew.recipe?.method == BrewMethod.HYBRID) item { RecirculationCard(brew) }
            if (analysis != null) {
                item { SuggestionsCard(brew, analysis) }
                item { FindingsCard(analysis) }
                if (analysis.pours.isNotEmpty()) item { PoursCard(analysis) }
            }
        }
        val details: LazyListScope.() -> Unit = {
            // Only for those with a refractometer (Settings → Brew assistant), or when this brew has a reading.
            if (container.settings.current.refractometer == true || brew.tds != null) item {
                BrewExtractionCard(brew) { tds, beverage ->
                    repo.updateBrew(brew.id) { it.copy(tds = tds, beverageWeight = beverage) }
                }
            }
            item { DetailsCard(nav, brew) }
            if (isNew && mistake == null) {
                item {
                    TextButton(onClick = { confirmDiscard = true }, modifier = Modifier.fillMaxWidth()) {
                        Icon(Icons.Filled.Delete, null, tint = Color(0xFFD32F2F))
                        Spacer(Modifier.width(6.dp))
                        Text(tr("Discard brew"), fontWeight = FontWeight.SemiBold, color = Color(0xFFD32F2F))
                    }
                }
            }
            if (!isNew && data.brews.any { it.id != brew.id && it.isEspresso == brew.isEspresso }) {
                item {
                    TextButton(onClick = { nav.navigate(Routes.compare(brew.id)) }, modifier = Modifier.fillMaxWidth()) {
                        Icon(Icons.AutoMirrored.Filled.CompareArrows, null)
                        Spacer(Modifier.width(6.dp))
                        Text(tr("Compare with another brew"), fontWeight = FontWeight.SemiBold)
                    }
                }
            }
            if (!isNew) {
                item {
                    // One change at a time: the grind (remembered with the brew) or the water temperature.
                    val hotter = analysis?.suggestions?.firstOrNull { it.grindTarget != null || it.waterTemp != null }?.waterTemp
                    TextButton(onClick = { brewAgain(container, brew, hotter); nav.switchTab(Routes.BREW) }, modifier = Modifier.fillMaxWidth()) {
                        Icon(Icons.Filled.Refresh, null)
                        Spacer(Modifier.width(6.dp))
                        Text(tr(if (brew.suggestedGrind != null && brew.suggestedGrind != brew.grindValue || hotter != null) "Brew again with suggestions" else "Brew again"),
                            fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        }
        if (wide && (hasCurve || analysis != null)) CardColumns(padding, left = { taste(); details() }, right = curveAndTips)
        else CardList(padding) { taste(); curveAndTips(); details() }
    }
}

/** A shot of 0 s or with nothing in the cup: say so and offer to throw it away. */
@Composable
private fun MistakeCard(mistake: BrewMistake, brew: Brew, onDiscard: () -> Unit) {
    val red = Color(0xFFD32F2F)
    BrewCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Filled.Warning, null, tint = red)
            Spacer(Modifier.width(8.dp))
            Text(tr("This looks like a mistake"), fontWeight = FontWeight.SemiBold, color = red)
        }
        Text(
            if (mistake == BrewMistake.TOO_SHORT) tr("The brew ran only {time}.", "time" to brew.totalTime.mmss())
            else tr("Only {weight} in the cup.", "weight" to brew.finalWeight.grams()),
            style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Spacer(Modifier.height(8.dp))
        androidx.compose.material3.Button(
            onClick = onDiscard, modifier = Modifier.fillMaxWidth(),
            colors = androidx.compose.material3.ButtonDefaults.buttonColors(containerColor = red, contentColor = Color.White),
        ) {
            Icon(Icons.Filled.Delete, null)
            Spacer(Modifier.width(8.dp))
            Text(tr("Discard brew"), fontWeight = FontWeight.SemiBold)
        }
    }
}

private fun brewAgain(container: com.brewlog.app.AppContainer, brew: Brew, waterTemp: Double?) {
    val isEspresso = brew.recipe?.method?.isEspresso == true
    container.brewMode = if (isEspresso) "espresso" else "filter"
    val setup = if (isEspresso) container.espressoSetup else container.setup
    val equipment = container.repository.data.value.equipment
    val recipe = brew.recipe
    if (recipe != null) {
        setup.select(container.allRecipes().firstOrNull { it.id == brew.recipeId } ?: recipe)
        setup.dose = brew.dose
        setup.waterTemp = waterTemp ?: brew.waterTemp
    }
    setup.beanId = brew.beanId
    brew.brewerId?.takeIf { id -> equipment.any { it.id == id } }?.let { setup.brewerId = it }
    brew.filterId?.takeIf { id -> equipment.any { it.id == id } }?.let { setup.filterId = it }
    brew.grinderId?.takeIf { id -> equipment.any { it.id == id } }?.let { setup.grinderId = it }
    setup.pinGrind(brew.suggestedGrind ?: brew.grindValue)
    setup.grindText = brew.grindSetting
}

@Composable
private fun SummaryCard(brew: Brew) {
    BrewCard {
        Row(verticalAlignment = Alignment.Top) {
            Column(Modifier.weight(1f)) {
                Text(brew.recipeName, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                Text(formatDate(brew.date, withTime = true), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            brew.recipe?.let { MethodBadge(it.method) }
        }
        Spacer(Modifier.height(12.dp))
        Row {
            StatView(brew.totalTime.mmss(), tr("Time"), Icons.Filled.Timer)
            StatView(brew.finalWeight.grams(), tr("Water"), Icons.Filled.WaterDrop)
            StatView("1:${num1(brew.ratio)}", tr("Ratio"))
            StatView(brew.grindDisplay.ifEmpty { "–" }, tr("Grind"), Icons.Filled.Tune)
        }
    }
}

/** Hario Switch: the coffee was poured back into the brewer and drawn through the bed once more. */
@Composable
private fun RecirculationCard(brew: Brew) {
    val repo = LocalContainer.current.repository
    val haptics = LocalContainer.current.haptics
    BrewCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Filled.Autorenew, null, tint = MaterialTheme.colorScheme.primary)
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f)) {
                Text(tr("Recirculated"), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                Text(tr("Coffee poured back into the Switch and drawn through the bed again"),
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            androidx.compose.material3.Switch(
                checked = brew.recirculated,
                onCheckedChange = { value -> repo.updateBrew(brew.id) { it.copy(recirculated = value) }; haptics.tap() },
            )
        }
    }
}

/** How this cup was. */
@Composable
private fun CupRatingCard(brew: Brew) {
    val repo = LocalContainer.current.repository
    val haptics = LocalContainer.current.haptics
    var details by remember(brew.id) { mutableStateOf(brew.tasteScores.isNotEmpty()) }
    var celebrations by remember { mutableStateOf(0) }
    fun toggle(item: TasteFeedback) {
        repo.updateBrew(brew.id) { current -> toggleFeedback(current, item) }
        haptics.tap()
    }
    SectionHeader(tr("This cup"), icon = Icons.Filled.Star)
    Spacer(Modifier.height(8.dp))
    BrewCard {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            Box(contentAlignment = Alignment.Center) {
                StarRating(brew.score) { value ->
                    repo.updateBrew(brew.id) { it.withScore(value) }
                    haptics.tap()
                    if (value == 5.0) celebrations += 1
                }
                // Bigger than the stars, without taking up room.
                BeanBurst(celebrations, Modifier.matchParentSize().wrapContentSize(unbounded = true).size(250.dp, 170.dp))
            }
        }
        Spacer(Modifier.height(14.dp))
        BestOutOfItButton(TasteFeedback.PERFECT in brew.feedback) { toggle(TasteFeedback.PERFECT) }
        Spacer(Modifier.height(14.dp))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            TasteFeedback.entries.filter { it != TasteFeedback.PERFECT }.forEach { item ->
                PillChip(item.title, item in brew.feedback, item.icon, tint = item.tint, optional = true) { toggle(item) }
            }
        }
        val only = brew.feedback.singleOrNull()
        if (only != null && only != TasteFeedback.PERFECT) {
            Spacer(Modifier.height(10.dp))
            Text(only.subtitle, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        HorizontalDivider(Modifier.padding(top = 14.dp))
        TextButton(onClick = { details = !details }, modifier = Modifier.fillMaxWidth()) {
            Text(tr(if (details) "Hide details" else "Rate in detail"), fontWeight = FontWeight.SemiBold)
        }
        if (details) {
            TasteAspect.entries.forEach { aspect ->
                AspectRow(aspect, brew.tasteScores[aspect.key] ?: 0.0) { value ->
                    repo.updateBrew(brew.id) {
                        it.copy(tasteScores = if (value == 0.0) it.tasteScores - aspect.key else it.tasteScores + (aspect.key to value))
                    }
                    haptics.tap()
                }
            }
            Text(tr("1 = barely there, 5 = very strong. Slide for the values in between. Tap the same value again to clear it."),
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

/** What you think of the coffee itself. Saved with the bean, the same on every brew of it. */
@Composable
private fun CoffeeVerdictCard(bean: com.brewlog.app.domain.Bean) {
    val repo = LocalContainer.current.repository
    val haptics = LocalContainer.current.haptics
    fun update(change: (com.brewlog.app.domain.Bean) -> com.brewlog.app.domain.Bean) {
        repo.data.value.beans.firstOrNull { it.id == bean.id }?.let { repo.upsertBean(change(it)) }
        haptics.tap()
    }
    SectionHeader(tr("The coffee"), icon = Icons.Filled.Eco)
    Spacer(Modifier.height(8.dp))
    BrewCard {
        Text(bean.name, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
        Spacer(Modifier.height(10.dp))
        BeanVerdictChips(bean.verdict, bean.buyAgain,
            onVerdict = { value -> update { it.copy(verdict = value) } },
            onBuyAgain = { value -> update { it.copy(buyAgain = value) } })
    }
}

private fun toggleFeedback(brew: Brew, item: TasteFeedback): Brew {
    var set = brew.feedback.toMutableSet()
    if (item in set) {
        set.remove(item)
    } else if (item == TasteFeedback.PERFECT) {
        set = mutableSetOf(TasteFeedback.PERFECT)
    } else {
        set.remove(TasteFeedback.PERFECT)
        set.add(item)
        // Sour vs bitter can coexist (uneven extraction). Weak vs strong can't.
        if (item == TasteFeedback.WEAK) set.remove(TasteFeedback.STRONG)
        if (item == TasteFeedback.STRONG) set.remove(TasteFeedback.WEAK)
    }
    return brew.copy(feedback = set)
}

@Composable
private fun SuggestionsCard(brew: Brew, analysis: BrewAnalysis) {
    var showAll by remember { mutableStateOf(false) }
    SectionHeader(tr(if (brew.feedback.isEmpty()) "Analysis" else "What to try next"), analysis.lean.title, Icons.Filled.AutoAwesome)
    Spacer(Modifier.height(8.dp))
    BrewCard {
        Text(analysis.headline, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
        if (brew.feedback.isEmpty()) {
            Spacer(Modifier.height(6.dp))
            Text(tr("Choose how it tasted. BrewCurve compares your taste with the pour data and suggests what to change."),
                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        val visible = if (showAll) analysis.suggestions else analysis.suggestions.take(3)
        visible.forEachIndexed { index, suggestion ->
            if (index > 0) HorizontalDivider(Modifier.padding(vertical = 10.dp)) else Spacer(Modifier.height(12.dp))
            Row(verticalAlignment = Alignment.Top) {
                IconCircle(suggestionIcon(suggestion.key), MaterialTheme.colorScheme.primary, size = 36,
                    background = MaterialTheme.colorScheme.primary.copy(alpha = if (index == 0) 0.2f else 0.1f))
                Spacer(Modifier.width(12.dp))
                Column {
                    if (index == 0 && analysis.suggestions.size > 1) {
                        Text(tr("Change this first"), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.primary)
                    }
                    Text(suggestion.title, fontWeight = FontWeight.SemiBold)
                    Text(suggestion.detail, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    suggestion.evidence.forEach { evidence ->
                        Row(Modifier.padding(top = 3.dp), verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.AutoMirrored.Filled.ShowChart, null, Modifier.size(14.dp), tint = MaterialTheme.colorScheme.primary)
                            Spacer(Modifier.width(4.dp))
                            Text(evidence, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.primary)
                        }
                    }
                }
            }
        }
        if (analysis.suggestions.size > 3) {
            TextButton(onClick = { showAll = !showAll }) {
                Text(if (showAll) tr("Show less") else tr("Show {n} more", "n" to analysis.suggestions.size - 3), fontWeight = FontWeight.SemiBold)
            }
        }
        if (analysis.suggestions.size > 1) {
            Text(tr("One change at a time shows you what helped. The others can wait for the next cup."), Modifier.padding(top = 8.dp),
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        val next = analysis.suggestedGrind
        val spec = brew.grinderSpec
        if (next != null && spec != null && brew.feedback.isNotEmpty()) {
            Spacer(Modifier.height(8.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.AutoAwesome, null, Modifier.size(16.dp), tint = MaterialTheme.colorScheme.primary)
                Spacer(Modifier.width(6.dp))
                Text(tr(if (brew.beanId == null) "Next time BrewCurve will pre-fill {grind} for this recipe."
                    else "Next time BrewCurve will pre-fill {grind} for this bean.", "grind" to spec.format(next)),
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.primary)
            }
        }
    }
}

@Composable
private fun FindingsCard(analysis: BrewAnalysis) {
    var showAll by remember { mutableStateOf(false) }
    SectionHeader(tr("Brew data"))
    Spacer(Modifier.height(8.dp))
    BrewCard {
        val visible = if (showAll) analysis.findings else analysis.findings.take(5)
        visible.forEach { finding ->
            Row(Modifier.padding(vertical = 5.dp), verticalAlignment = Alignment.Top) {
                Icon(finding.level.icon, null, tint = finding.level.color, modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(10.dp))
                Column {
                    Text(finding.title, fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.bodyMedium)
                    Text(finding.detail, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
        if (analysis.findings.size > 5) {
            TextButton(onClick = { showAll = !showAll }) {
                Text(if (showAll) tr("Show less") else tr("Show all {n}", "n" to analysis.findings.size), fontWeight = FontWeight.SemiBold)
            }
        }
    }
}

@Composable
private fun PoursCard(analysis: BrewAnalysis) {
    SectionHeader(tr("Pours"))
    Spacer(Modifier.height(8.dp))
    BrewCard {
        Row {
            listOf("#" to 0.4f, tr("Plan") to 1.4f, tr("Actual") to 1.4f, tr("Flow") to 0.6f).forEach { (title, weight) ->
                Text(title, Modifier.weight(weight), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        analysis.pours.forEach { pour ->
            Row(Modifier.padding(top = 8.dp)) {
                Text(if (pour.step.kind == StepKind.BLOOM) "B" else "${pour.number}", Modifier.weight(0.4f), fontWeight = FontWeight.Bold)
                Text("${pour.step.time.mmss()} → ${pour.target.toInt()} g", Modifier.weight(1.4f))
                if (pour.detected) {
                    val off = abs(pour.weightDelta ?: 0.0) > max(3.0, pour.target * 0.04)
                    Text("${(pour.actualStart ?: 0.0).mmss()} → ${roundHalfAway(pour.reached ?: 0.0).toInt()} g", Modifier.weight(1.4f),
                        color = if (off) WarnOrange else MaterialTheme.colorScheme.onSurface)
                } else {
                    Text(tr("not detected"), Modifier.weight(1.4f), color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Text(pour.averageFlow?.let { num1(it) } ?: "–", Modifier.weight(0.6f))
            }
        }
    }
}

@Composable
private fun DetailsCard(nav: NavHostController, brew: Brew) {
    val container = LocalContainer.current
    val repo = container.repository
    val data by repo.data.collectAsStateWithLifecycle()
    val beans = data.beans.filter { !it.isArchived || it.id == brew.beanId }.sortedByDescending { it.createdAt }
    var notes by remember(brew.id) { mutableStateOf(brew.notes) }
    SectionHeader(tr("Details"))
    Spacer(Modifier.height(8.dp))
    BrewCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) {
                com.brewlog.app.ui.components.BeanPickerRow(beans, brew.beanId) { repo.assignBean(brew.id, it) }
            }
            IconButton(onClick = { nav.navigate(Routes.bean(Routes.NEW)) }) {
                Icon(Icons.Filled.AddCircle, contentDescription = tr("Add beans"), tint = MaterialTheme.colorScheme.primary)
            }
        }
        HorizontalDivider(Modifier.padding(vertical = 8.dp))
        val spec = brew.grinderSpec
        if (spec != null) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.Build, null, Modifier.size(18.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                Spacer(Modifier.width(8.dp))
                Text(brew.grinderName, Modifier.weight(1f), color = MaterialTheme.colorScheme.onSurfaceVariant)
                NumberField(tr("Grind"), brew.grindValue, { value -> repo.updateBrew(brew.id) { it.copy(grindValue = value) } },
                    Modifier.width(120.dp), decimals = if (spec.step < 1) 2 else 0)
            }
        } else {
            OutlinedTextField(brew.grindSetting, { value -> repo.updateBrew(brew.id) { it.copy(grindSetting = value.take(80)) } },
                label = { Text(tr("Grind")) }, singleLine = true, modifier = Modifier.fillMaxWidth())
        }
        HorizontalDivider(Modifier.padding(vertical = 8.dp))
        DetailRow(tr("Brewer"), brew.brewerName, Icons.Filled.Coffee)
        DetailRow(tr("Filter"), brew.filterName, FilterIcon)
        DetailRow(tr("Dose"), brew.dose.grams1(), Icons.Filled.WaterDrop)
        DetailRow(tr("Water temp"), "${brew.waterTemp.toInt()} °C", Icons.Filled.Thermostat)
        Spacer(Modifier.height(8.dp))
        OutlinedTextField(
            value = notes,
            onValueChange = { value ->
                notes = value.take(2_000)
                repo.updateBrew(brew.id) { it.copy(notes = notes.sanitized(2_000)) }
            },
            label = { Text(tr("Notes: aroma, flavours, what you changed…")) },
            minLines = 3,
            modifier = Modifier.fillMaxWidth(),
        )
    }
}

@Composable
private fun DetailRow(title: String, value: String, icon: androidx.compose.ui.graphics.vector.ImageVector) {
    Row(Modifier.padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, Modifier.size(18.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Spacer(Modifier.width(8.dp))
        Text(title, Modifier.weight(1f), color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value.ifEmpty { "–" }, color = if (value.isEmpty()) Color.Gray else MaterialTheme.colorScheme.onSurface)
    }
}
