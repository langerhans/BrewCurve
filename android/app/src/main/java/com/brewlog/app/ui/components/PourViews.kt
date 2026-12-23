package com.brewlog.app.ui.components

import android.animation.ValueAnimator
import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.brewlog.app.domain.PourStyle
import com.brewlog.app.domain.StartLightState
import com.brewlog.app.ui.theme.GoodGreen
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

private val Bed = Color(0xFF6D4527)
private val Stream = Color(0xFFE2F3FF)
private val Trail = Color(0xFF8FD0FB)

/** The bed from above with the stream on it: wandering in circles, or standing in the middle with rings around it. */
@Composable
fun PourPattern(style: PourStyle, modifier: Modifier = Modifier, size: Dp = 46.dp) {
    val rim = MaterialTheme.colorScheme.surfaceVariant
    var seconds by remember { mutableFloatStateOf(3.4f) }
    LaunchedEffect(Unit) {
        if (!ValueAnimator.areAnimatorsEnabled()) return@LaunchedEffect
        val start = withFrameNanos { it }
        while (true) seconds = 3.4f + withFrameNanos { it - start } / 1e9f
    }
    Canvas(modifier.size(size).semantics { contentDescription = style.label }) {
        // Drawn on a 100 × 100 grid.
        scale(this.size.width / 100f, this.size.height / 100f, Offset.Zero) {
            drawCircle(rim, 47f, Middle)
            drawCircle(Bed, 40f, Middle)
            if (style == PourStyle.CIRCULAR) drawCircles(seconds) else drawStraight(seconds)
        }
    }
}

private val Middle = Offset(50f, 50f)

/** A point [radius] away from the middle. */
private fun around(angle: Double, radius: Double) = Offset((50 + cos(angle) * radius).toFloat(), (50 + sin(angle) * radius).toFloat())

/** Where the stream is: one turn in 1.5 s, slowly out to the edge and back. */
private fun position(seconds: Double) = around(seconds / 1.5 * 2 * PI, 17 - 13 * cos(seconds / 4.5 * PI))

private fun DrawScope.drawCircles(seconds: Float) {
    val guide = Path()
    for (step in 0..60) {
        val point = around(step / 60.0 * 5 * PI, 5 + step / 60.0 * 25)
        if (step == 0) guide.moveTo(point.x, point.y) else guide.lineTo(point.x, point.y)
    }
    drawPath(guide, Color.White.copy(alpha = 0.16f), style = Stroke(4f, cap = StrokeCap.Round))
    for (age in 15 downTo 1) {
        drawCircle(Trail.copy(alpha = 0.55f * (1 - age / 16f)), 7 - age * 0.25f, position(seconds - age * 0.05))
    }
    drawCircle(Stream, 8f, position(seconds.toDouble()))
}

private fun DrawScope.drawStraight(seconds: Float) {
    for (ring in 0..2) {
        val part = (seconds / 1.8f + ring / 3f) % 1f
        drawCircle(Trail.copy(alpha = 0.9f * (1 - part)), 9 + 25 * part, Middle, style = Stroke(1 + 3 * part))
    }
    drawCircle(Stream, 9.8f + sin(seconds * 5) * 0.9f, Middle)
}

private val LightColors = listOf(Color(0xFFFFD60A), Color(0xFFFF9500), Color(0xFFFF3B30))

/** 3-2-1 before a step, like start lights along the top of the card: yellow, orange, red, then all green. */
@Composable
fun StartLights(state: StartLightState, modifier: Modifier = Modifier) {
    if (state.on == 0) return
    Row(modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        LightColors.forEachIndexed { index, color ->
            val lit = index < state.on
            val shown by animateColorAsState(
                if (!lit) MaterialTheme.colorScheme.surfaceVariant else if (state.go) GoodGreen else color, label = "light")
            val shape = RoundedCornerShape(4.dp)
            Box(Modifier.weight(1f).height(8.dp)
                .shadow(if (lit) 8.dp else 0.dp, shape, ambientColor = shown, spotColor = shown)
                .background(shown, shape))
        }
    }
}
