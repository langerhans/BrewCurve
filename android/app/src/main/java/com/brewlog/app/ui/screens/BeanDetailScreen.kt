@file:OptIn(ExperimentalLayoutApi::class)

package com.brewlog.app.ui.screens

import androidx.compose.material.icons.filled.AcUnit
import com.brewlog.app.ui.components.RestLine
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CalendarToday
import androidx.compose.material.icons.filled.EditNote
import androidx.compose.material.icons.filled.EmojiEvents
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.brewlog.app.LocalContainer
import com.brewlog.app.analysis.BeanCost
import com.brewlog.app.analysis.BestGrind
import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.BrewMethod
import com.brewlog.app.domain.formatDate
import com.brewlog.app.domain.grams
import com.brewlog.app.domain.grams1
import com.brewlog.app.domain.mmss
import com.brewlog.app.domain.money
import com.brewlog.app.domain.tr
import com.brewlog.app.ui.Routes
import com.brewlog.app.ui.components.BeanPhotoViewer
import com.brewlog.app.ui.components.BeanPicture
import com.brewlog.app.ui.components.BeanVerdictChips
import com.brewlog.app.ui.components.BestGrindBlock
import com.brewlog.app.ui.components.BrewCard
import com.brewlog.app.ui.components.BrewerTile
import com.brewlog.app.ui.components.Palette
import com.brewlog.app.ui.components.RemainingBar
import com.brewlog.app.ui.components.SectionHeader
import com.brewlog.app.ui.components.StarsLabel
import com.brewlog.app.ui.components.rememberBeanPhoto
import com.brewlog.app.ui.components.riseIn
import com.brewlog.app.ui.components.tint
import com.brewlog.app.ui.switchTab

/** A bean's page: the photo big, what's left, your verdict and every brew with its grind. Edit opens the form. */
@Composable
fun BeanDetailScreen(nav: NavHostController, beanId: String, inPane: Boolean = false) {
    val container = LocalContainer.current
    val repo = container.repository
    val data by repo.data.collectAsStateWithLifecycle()
    val bean = data.beans.firstOrNull { it.id == beanId }
    if (bean == null) {
        LaunchedEffect(Unit) { if (!inPane) nav.popBackStack() }
        return
    }
    val brews = data.brews.filter { it.beanId == beanId }.sortedByDescending { it.date }
    val bestGrinds = remember(brews) { BestGrind.results(brews) }
    val photo = rememberBeanPhoto(beanId)
    var showPhoto by remember { mutableStateOf(false) }
    fun change(transform: (Bean) -> Bean) {
        repo.data.value.beans.firstOrNull { it.id == beanId }?.let { repo.upsertBean(transform(it)) }
        container.haptics.tap()
    }

    BrewScreen(
        title = bean.name,
        onBack = if (inPane) null else ({ nav.popBackStack() }),
        actions = { TextButton(onClick = { nav.navigate(Routes.bean(beanId)) }) { Text(tr("Edit"), fontWeight = FontWeight.SemiBold) } },
        bottomBar = {
            if (!bean.isArchived) Box(Modifier.padding(16.dp)) {
                PrimaryButton(tr("Brew these beans"), Icons.Filled.WaterDrop) {
                    // In the mode they were last brewed in.
                    brews.firstOrNull()?.let { container.brewMode = if (it.isEspresso) "espresso" else "filter" }
                    container.setup.beanId = beanId
                    container.espressoSetup.beanId = beanId
                    container.haptics.tap()
                    nav.switchTab(Routes.BREW)
                }
            }
        },
    ) { padding ->
        CardList(padding) {
            item {
                BeanPicture(beanId, bean.roastLevel, bean.process,
                    Modifier.fillMaxWidth().height(if (photo == null) 190.dp else 320.dp).clip(RoundedCornerShape(26.dp))
                        .then(if (photo == null) Modifier else Modifier.clickable(onClickLabel = tr("Show photo")) { showPhoto = true }))
            }
            item { Box(Modifier.riseIn(1)) { AboutCard(bean, brews.map { it.score }, brews.firstOrNull()?.dose) } }
            item {
                Column(Modifier.riseIn(2)) {
                    SectionHeader(tr("Your verdict"), icon = Icons.Filled.Favorite)
                    Spacer(Modifier.height(8.dp))
                    BrewCard {
                        BeanVerdictChips(bean.verdict, bean.buyAgain,
                            onVerdict = { value -> change { it.copy(verdict = value) } },
                            onBuyAgain = { value -> change { it.copy(buyAgain = value) } })
                    }
                }
            }
            if (bean.tastingNotes.isNotEmpty() || bean.notes.isNotEmpty()) {
                item {
                    SectionHeader(tr("Notes"), icon = Icons.Filled.EditNote)
                    Spacer(Modifier.height(8.dp))
                    BrewCard {
                        if (bean.tastingNotes.isNotEmpty()) Text(bean.tastingNotes, fontWeight = FontWeight.Medium)
                        if (bean.notes.isNotEmpty()) Text(bean.notes, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
            if (bestGrinds.isNotEmpty()) {
                item {
                    SectionHeader(tr("Best grind so far"), icon = Icons.Filled.EmojiEvents)
                    Spacer(Modifier.height(8.dp))
                    BrewCard {
                        bestGrinds.forEachIndexed { index, result ->
                            if (index > 0) HorizontalDivider(Modifier.padding(vertical = 14.dp))
                            BestGrindBlock(result)
                        }
                    }
                }
            }
            if (brews.isNotEmpty()) {
                item {
                    SectionHeader(tr("Grind log"), icon = Icons.Filled.Tune)
                    Spacer(Modifier.height(8.dp))
                    BrewCard {
                        brews.take(20).forEach { brew ->
                            Row(
                                Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable { nav.navigate(Routes.brewDetail(brew.id)) }
                                    .padding(vertical = 6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                BrewerTile(brew.recipe?.method ?: BrewMethod.UNIVERSAL,
                                    level = if (brew.score > 0) (brew.score / 5).toFloat() else 0.5f, size = 44.dp)
                                Spacer(Modifier.width(12.dp))
                                Column(Modifier.weight(1f)) {
                                    Text(brew.recipeName, fontWeight = FontWeight.SemiBold, maxLines = 1)
                                    Text("${formatDate(brew.date)} · ${brew.totalTime.mmss()}", style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                                Column(horizontalAlignment = Alignment.End) {
                                    Text(brew.grindDisplay.ifEmpty { "–" }, fontWeight = FontWeight.SemiBold)
                                    if (brew.score > 0) StarsLabel(brew.score)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    if (showPhoto && photo != null) BeanPhotoViewer(photo) { showPhoto = false }
}

@Composable
private fun AboutCard(bean: Bean, ratings: List<Double>, lastDose: Double?) {
    BrewCard {
        Text(bean.name, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
        val place = listOf(bean.roaster, bean.origin, bean.varietal).filter { it.isNotEmpty() }.joinToString(" · ")
        if (place.isNotEmpty()) Text(place, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Spacer(Modifier.height(12.dp))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Tag(bean.roastLevel.displayName, Icons.Filled.LocalFireDepartment, Palette.coral)
            Tag(bean.process.displayName, Icons.Filled.WaterDrop, bean.process.tint)
            if (bean.isFrozen) Tag(tr("Frozen"), Icons.Filled.AcUnit, Palette.sky)
            else bean.daysOffRoast()?.let { Tag(tr(if (it == 1) "{n} day off roast" else "{n} days off roast", "n" to it), Icons.Filled.CalendarToday, Palette.plum) }
        }
        Spacer(Modifier.height(14.dp))
        if (!bean.isArchived) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(tr("{amount} left", "amount" to bean.remaining.grams()), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                Text(tr("of {amount}", "amount" to bean.bagWeight.grams()), color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Spacer(Modifier.height(6.dp))
            RemainingBar(bean.remaining, bean.bagWeight)
            Spacer(Modifier.height(12.dp))
            bean.roastDate?.takeIf { !bean.isFrozen }?.let { RestLine(it); Spacer(Modifier.height(12.dp)) }
        }
        BeanRatingLine(ratings)
        // What a cup costs, with the dose brewed last.
        val dose = lastDose?.takeIf { it > 0 } ?: BeanCost.USUAL_DOSE
        BeanCost.of(dose, bean)?.let { cost ->
            Spacer(Modifier.height(8.dp))
            Text(tr("About {cost} per cup with {dose}", "cost" to money(cost), "dose" to dose.grams1()),
                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun Tag(text: String, icon: ImageVector, tint: Color) {
    Row(Modifier.clip(CircleShape).background(tint.copy(alpha = 0.17f)).padding(horizontal = 10.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, Modifier.size(14.dp), tint = tint)
        Spacer(Modifier.width(5.dp))
        Text(text, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, color = tint)
    }
}
