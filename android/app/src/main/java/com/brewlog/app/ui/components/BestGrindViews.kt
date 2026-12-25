package com.brewlog.app.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.brewlog.app.analysis.BestGrind
import com.brewlog.app.domain.StarScore
import com.brewlog.app.domain.tr

/** The best setting of one grinder so far and a dot for every setting tried: the higher, the better it tasted. */
@Composable
fun BestGrindBlock(result: BestGrind.Result) {
    val best = result.spec.format(result.best.grind)
    val stars = StarScore.text(StarScore.snapped(result.best.score))
    Column(Modifier.fillMaxWidth()) {
        Text(listOf(result.grinderName, if (result.espresso) tr("Espresso") else "").filter { it.isNotEmpty() }.joinToString(" · "),
            style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(best, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
        Text(tr(if (result.best.cups == 1) "{stars} ★ from {n} cup" else "{stars} ★ on average from {n} cups", "stars" to stars, "n" to result.best.cups),
            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Spacer(Modifier.height(10.dp))
        Dots(result, tr("Rating by grind, best at {grind}", "grind" to best))
        Row(Modifier.fillMaxWidth()) {
            val ends = listOf(tr("Finer"), tr("Coarser")).let { if (result.spec.finerIsLower) it else it.reversed() }
            Text(ends[0], Modifier.weight(1f), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(ends[1], style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun Dots(result: BestGrind.Result, description: String) {
    val measurer = rememberTextMeasurer()
    val label = MaterialTheme.colorScheme.onSurfaceVariant
    val grid = label.copy(alpha = 0.15f)
    val accent = MaterialTheme.colorScheme.primary
    val low = result.settings.first().grind
    val span = result.settings.last().grind - low
    Canvas(Modifier.fillMaxWidth().height(120.dp).semantics { contentDescription = description }) {
        val style = TextStyle(fontSize = 10.sp, color = label)
        val left = 22.dp.toPx()
        val right = size.width - 14.dp.toPx()
        val top = 10.dp.toPx()
        val bottom = size.height - 20.dp.toPx()
        fun x(grind: Double) = left + 14.dp.toPx() + ((grind - low) / span).toFloat() * (right - left - 14.dp.toPx())
        fun y(score: Double) = bottom - (score / 5).toFloat() * (bottom - top)
        listOf(1, 3, 5).forEach { stars ->
            drawLine(grid, Offset(left, y(stars.toDouble())), Offset(size.width, y(stars.toDouble())), 1f)
            val text = measurer.measure("$stars", style)
            drawText(text, topLeft = Offset(left - text.size.width - 6.dp.toPx(), y(stars.toDouble()) - text.size.height / 2f))
        }
        // Labels from the best outwards would crowd: the ends and the best are enough.
        var taken = emptyList<ClosedFloatingPointRange<Float>>()
        listOf(result.best, result.settings.first(), result.settings.last()).forEach { setting ->
            val text = measurer.measure(result.spec.number(setting.grind), style)
            val start = (x(setting.grind) - text.size.width / 2f).coerceIn(0f, size.width - text.size.width)
            val range = start..start + text.size.width
            if (taken.none { it.start < range.endInclusive + 8 && range.start < it.endInclusive + 8 }) {
                taken = taken + listOf(range)
                drawText(text, topLeft = Offset(start, bottom + 5.dp.toPx()))
            }
        }
        result.settings.forEach { setting ->
            val radius = (4 + minOf(setting.cups, 4)).dp.toPx()
            drawCircle(if (setting == result.best) accent else accent.copy(alpha = 0.35f), radius, Offset(x(setting.grind), y(setting.score)))
        }
    }
}
