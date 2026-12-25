package com.brewlog.app.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Thermostat
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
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
import kotlin.math.abs
import kotlin.math.roundToInt

private val digits = TextStyle(fontFamily = RoundedFont, fontFeatureSettings = "tnum")

/** The brewer to draw: the chosen one, or the kind the recipe is for. */
val BrewConfig.brewerMethod: BrewMethod get() = brewer?.method ?: recipe.method

/** Its name, null for a recipe for any pour-over without a brewer chosen. */
val BrewConfig.brewerLabel: String?
    get() = brewer?.name?.ifBlank { null } ?: recipe.method.takeIf { it != BrewMethod.UNIVERSAL }?.displayName

/** Before the pour: the brewer to take, what to do with it now, and what goes in. In the brewer's color. */
@Composable
fun PrepareCard(config: BrewConfig, session: BrewSession, snapshot: BrewSnapshot, scaleReady: Boolean, rinses: Boolean, weighsBeans: Boolean,
                machineSetsTemperature: Boolean, onConfig: (BrewConfig) -> Unit) {
    // Grind and temperature can be changed here, with a tap on their tile.
    var adjusting by rememberSaveable { mutableStateOf<PrepareAdjustment?>(null) }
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
            val rinsingDose = snapshot.rinsingDose
            if (rinsingDose != null) WeighingFact(rinsingDose, session.plannedDose, Modifier.weight(1f))
            else Fact(tr("Coffee"), (snapshot.weighedDose ?: config.dose).grams1(), Modifier.weight(1f))
            val grind = config.grindValue?.let { value -> config.grinder?.grinder?.format(value) } ?: config.grindText
            Fact(tr("Grind"), grind.ifEmpty { "–" }, Modifier.weight(1f)) { adjusting = PrepareAdjustment.GRIND }
            Fact(tr("Water"), "${config.waterTemp.toInt()} °C", Modifier.weight(1f),
                onClick = if (machineSetsTemperature) null else ({ adjusting = PrepareAdjustment.TEMPERATURE }))
            if (espresso) Fact(tr("Yield|short"), session.recipe.water.grams(), Modifier.weight(1f))
        }
    }
    adjusting?.let { AdjustSheet(it, config, onConfig) { adjusting = null } }
}

/** What a tap on a tile of the [PrepareCard] changes. */
private enum class PrepareAdjustment { GRIND, TEMPERATURE }

/** Grind or temperature with the same controls as on the Brew tab, over the live screen. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun AdjustSheet(kind: PrepareAdjustment, config: BrewConfig, onConfig: (BrewConfig) -> Unit, onDismiss: () -> Unit) {
    ModalBottomSheet(onDismissRequest = onDismiss) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp).padding(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            when (kind) {
                PrepareAdjustment.GRIND -> {
                    Text(tr("Grind"), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                    GrindInput(config.grinder?.grinder, config.grindValue, { onConfig(config.copy(grindValue = it)) },
                        config.grindText, { onConfig(config.copy(grindText = it)) }, recommendation = null)
                }
                PrepareAdjustment.TEMPERATURE -> StepperRow(tr("Temperature"), "${config.waterTemp.toInt()} °C", Icons.Filled.Thermostat,
                    onMinus = { onConfig(config.copy(waterTemp = maxOf(70.0, config.waterTemp - 1))) },
                    onPlus = { onConfig(config.copy(waterTemp = minOf(100.0, config.waterTemp + 1))) })
            }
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
private fun Fact(label: String, value: String, modifier: Modifier, onClick: (() -> Unit)? = null) = Fact(label, AnnotatedString(value), modifier, onClick)

/** "15.1 /15 g": the beans can be weighed while the water runs through. */
@Composable
private fun WeighingFact(weight: Double, dose: Double, modifier: Modifier) {
    val color = when (BeanDosing.status(weight, dose)) {
        BeanDosing.Status.ON_TARGET -> GoodGreen
        BeanDosing.Status.OVER -> WarnOrange
        else -> MaterialTheme.colorScheme.onSurface
    }
    val planned = if (abs(dose - dose.roundToInt()) < 0.05) dose.grams() else dose.grams1()
    Fact(tr("Coffee"), buildAnnotatedString {
        withStyle(SpanStyle(color = color)) { append(weight.scaleReadout()) }
        withStyle(SpanStyle(color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 12.sp)) { append(" /$planned") }
    }, modifier)
}

@Composable
private fun Fact(label: String, value: AnnotatedString, modifier: Modifier, onClick: (() -> Unit)? = null) {
    Column(modifier.clip(RoundedCornerShape(14.dp)).background(MaterialTheme.colorScheme.surface.copy(alpha = 0.55f))
        .then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier).padding(horizontal = 12.dp, vertical = 8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(label, Modifier.weight(1f), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (onClick != null) Icon(Icons.Filled.Edit, null, Modifier.size(12.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f))
        }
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
