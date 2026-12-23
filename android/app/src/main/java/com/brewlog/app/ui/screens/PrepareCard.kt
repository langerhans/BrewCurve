package com.brewlog.app.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.brewlog.app.BrewConfig
import com.brewlog.app.brewing.BeanDosing
import com.brewlog.app.brewing.BrewPhase
import com.brewlog.app.brewing.BrewSession
import com.brewlog.app.brewing.BrewSnapshot
import com.brewlog.app.brewing.prepareTitle
import com.brewlog.app.domain.BrewMethod
import com.brewlog.app.domain.grams
import com.brewlog.app.domain.grams1
import com.brewlog.app.domain.num1
import com.brewlog.app.domain.scaleReadout
import com.brewlog.app.domain.tr
import com.brewlog.app.ui.components.BrewerArt
import com.brewlog.app.ui.components.tint
import com.brewlog.app.ui.theme.GoodGreen
import com.brewlog.app.ui.theme.RoundedFont
import com.brewlog.app.ui.theme.WarnOrange

private val digits = TextStyle(fontFamily = RoundedFont, fontFeatureSettings = "tnum")

/** The brewer to draw: the chosen one, or the kind the recipe is for. */
val BrewConfig.brewerMethod: BrewMethod get() = brewer?.method ?: recipe.method

/** Its name, null for a recipe for any pour-over without a brewer chosen. */
val BrewConfig.brewerLabel: String?
    get() = brewer?.name?.ifBlank { null } ?: recipe.method.takeIf { it != BrewMethod.UNIVERSAL }?.displayName

/** Before the pour: the brewer to take, what to do with it now, and what goes in. In the brewer's color. */
@Composable
fun PrepareCard(config: BrewConfig, session: BrewSession, snapshot: BrewSnapshot, scaleReady: Boolean, rinses: Boolean, weighsBeans: Boolean) {
    val tint = config.brewerMethod.tint
    val espresso = session.isEspresso
    val beans = snapshot.phase == BrewPhase.DOSING || (snapshot.phase == BrewPhase.RINSING && weighsBeans && scaleReady)
    val stages = listOfNotNull(tr("Rinse").takeIf { rinses && !espresso }, if (beans) tr("Beans") else tr("Set up"), if (espresso) tr("Shot") else tr("Pour"))
    val card = MaterialTheme.colorScheme.surface
    Column(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(24.dp)).background(card)
            .background(Brush.linearGradient(listOf(tint.copy(alpha = 0.3f), tint.copy(alpha = 0.07f)))).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        StageBar(stages, if (snapshot.phase == BrewPhase.RINSING) 0 else stages.size - 2, tint)
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            // Rinse water runs through while rinsing and is gone afterwards.
            BrewerArt(config.brewerMethod, level = if (snapshot.phase == BrewPhase.RINSING) 0.45f else 0f, size = 112.dp, water = true)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                config.brewerLabel?.let {
                    Text(it, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold, color = tint, maxLines = 2, overflow = TextOverflow.Ellipsis)
                }
                Text(prepareTitle(snapshot.phase, espresso, session.followsMachine, scaleReady || (espresso && snapshot.usesScale)),
                    style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                if (snapshot.phase == BrewPhase.DOSING) {
                    DoseReadout(snapshot.weight, session.plannedDose, snapshot.doseStatus, intoBrewer = !espresso)
                } else {
                    Text(hint(config, session, snapshot, scaleReady), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Fact(tr("Coffee"), (snapshot.weighedDose ?: config.dose).grams1(), Modifier.weight(1f))
            val grind = config.grindValue?.let { value -> config.grinder?.grinder?.format(value) } ?: config.grindText
            if (grind.isNotEmpty()) Fact(tr("Grind"), grind, Modifier.weight(1f))
            Fact(tr("Water"), "${config.waterTemp.toInt()} °C", Modifier.weight(1f))
            if (espresso) Fact(tr("Yield|short"), session.recipe.water.grams(), Modifier.weight(1f))
        }
    }
}

private fun hint(config: BrewConfig, session: BrewSession, snapshot: BrewSnapshot, scaleReady: Boolean): String = when {
    snapshot.phase == BrewPhase.RINSING -> config.filter?.let { tr("Pour hot water through the {filter}, then discard it.", "filter" to it.name) }
        ?: tr("Pour hot water through the paper, then discard it.")
    !session.isEspresso -> if (scaleReady) tr("With the coffee in, shaken level. Ready tares, and the timer starts with your pour.")
        else tr("Shake it level. No scale connected: tap Ready, then start the timer when you pour.")
    session.followsMachine -> tr("Ready tares. The timer starts and stops with the pump.")
    session.hasPressure -> tr("Ready tares. The timer starts when the pressure sensor sees the pump.")
    snapshot.usesScale -> tr("Ready tares, then start the shot. The timer starts with the first drops or when you tap Start.")
    else -> tr("No scale connected: tap Ready, then Start when you start the shot.")
}

@Composable
private fun Fact(label: String, value: String, modifier: Modifier) {
    Column(modifier.clip(RoundedCornerShape(14.dp)).background(MaterialTheme.colorScheme.surface.copy(alpha = 0.55f)).padding(horizontal = 12.dp, vertical = 8.dp)) {
        Text(label, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value, style = MaterialTheme.typography.titleMedium.merge(digits), fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** The stations up to the pour as a segmented bar: what is done, what is on, what comes. */
@Composable
private fun StageBar(stages: List<String>, current: Int, tint: Color) {
    Row(
        Modifier.fillMaxWidth().clearAndSetSemantics {
            contentDescription = tr("Step {number} of {count}: {name}", "number" to current + 1, "count" to stages.size, "name" to stages[current])
        },
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        stages.forEachIndexed { index, name ->
            Column(Modifier.weight(1f).alpha(if (index < current) 0.55f else 1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Box(Modifier.fillMaxWidth().height(4.dp).clip(RoundedCornerShape(2.dp))
                    .background(if (index <= current) tint else MaterialTheme.colorScheme.surfaceVariant))
                Text(name, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, maxLines = 1,
                    color = if (index == current) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

/** The beans on the scale while weighing: big number, bar and what is missing. */
@Composable
private fun DoseReadout(weight: Double, dose: Double, status: BeanDosing.Status, intoBrewer: Boolean) {
    val color = when (status) {
        BeanDosing.Status.ON_TARGET -> GoodGreen
        BeanDosing.Status.OVER -> WarnOrange
        else -> MaterialTheme.colorScheme.primary
    }
    val settled = status == BeanDosing.Status.ON_TARGET || status == BeanDosing.Status.OVER
    // From 0.5 g off the plan the recipe follows what was weighed. Not said while the first beans fall in.
    val rescale = if (weight >= dose * 0.8) rescaleNote(weight, dose) else ""
    val hint = when (status) {
        BeanDosing.Status.EMPTY -> if (intoBrewer) tr("The scale is at zero with the brewer on it.") else tr("Cup on the scale, tare, then add the beans.")
        BeanDosing.Status.UNDER -> tr("{grams} g to go.", "grams" to num1(dose - weight)) + rescale
        BeanDosing.Status.ON_TARGET -> tr("On target. Tap Ready.")
        BeanDosing.Status.OVER -> tr("{grams} g more than planned.", "grams" to num1(weight - dose)) + rescale
    }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(weight.scaleReadout(), fontSize = 40.sp, lineHeight = 44.sp, fontWeight = FontWeight.SemiBold, style = digits, maxLines = 1,
                color = if (settled) color else MaterialTheme.colorScheme.onSurface, modifier = Modifier.alignByBaseline())
            Text("/ ${dose.grams1()}", style = MaterialTheme.typography.bodyLarge.merge(digits), color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1, modifier = Modifier.alignByBaseline())
        }
        Box(Modifier.fillMaxWidth().height(8.dp).clip(RoundedCornerShape(50)).background(MaterialTheme.colorScheme.surfaceVariant)) {
            Box(Modifier.fillMaxWidth(BeanDosing.progress(weight, dose).toFloat()).height(8.dp).clip(RoundedCornerShape(50)).background(color))
        }
        Text(hint, style = MaterialTheme.typography.bodyMedium.merge(digits), color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}
