package com.brewlog.app.ui.components

import android.animation.ValueAnimator
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.brewlog.app.ui.theme.RoundedFont
import com.brewlog.app.ui.theme.WarnOrange
import com.brewlog.app.domain.tr
import kotlin.math.sin
import kotlin.random.Random

// The playful bits, as on iOS (Playful.swift): the carafe that fills while pouring, a splash at the target, coffee
// beans for a five-star cup, buttons that spring back. All stand still when the system's animations are off.

/** Gives way while pressed and springs back. */
fun Modifier.springy(source: InteractionSource): Modifier = composed {
    val pressed by source.collectIsPressedAsState()
    val factor by animateFloatAsState(
        if (pressed) 0.94f else 1f,
        spring(dampingRatio = Spring.DampingRatioMediumBouncy, stiffness = Spring.StiffnessMedium), label = "press",
    )
    scale(factor)
}

private fun carafePath(size: Size) = Path().apply {
    val sx = size.width / 112f
    val sy = size.height / 126f
    fun curve(a: Float, b: Float, c: Float, d: Float, e: Float, f: Float) = cubicTo(a * sx, b * sy, c * sx, d * sy, e * sx, f * sy)
    moveTo(30 * sx, 10 * sy)
    lineTo(82 * sx, 10 * sy)
    lineTo(78 * sx, 34 * sy)
    curve(92f, 44f, 100f, 60f, 100f, 78f)
    curve(100f, 102f, 88f, 116f, 78f, 116f)
    lineTo(34 * sx, 116 * sy)
    curve(24f, 116f, 12f, 102f, 12f, 78f)
    curve(12f, 60f, 20f, 44f, 34f, 34f)
    close()
}

/** Where the coffee stands, from the top (0..1): from the bottom of the carafe up to its rim, full at the target. */
private fun surface(level: Float) = 0.92f - 0.83f * level.coerceIn(0f, 1f)

private fun DrawScope.wave(level: Float, height: Float, phase: Float, up: Float, color: Color) {
    if (level <= 0.005f) return
    val y = size.height * surface(level) - up
    val path = Path().apply {
        moveTo(0f, size.height)
        var x = 0f
        while (x <= size.width + 4.dp.toPx()) {
            lineTo(x, y + sin(x / 14.dp.toPx() + phase) * height)
            x += 4.dp.toPx()
        }
        lineTo(x, size.height)
        close()
    }
    drawPath(path, color)
}

/**
 * Fills with the current pour ([level] 0..1), with small waves while water runs. The countdown to the next step stands
 * inside; the rim turns orange when it is close ([hurry]), and the last seconds are counted in big ([count]). Drops jump out whenever [splash] counts up.
 */
@Composable
fun Carafe(level: Float, flow: Double, color: Color, hurry: Boolean, time: String?, timeIsOver: Boolean, label: String, splash: Int, count: Int? = null) {
    val glass = MaterialTheme.colorScheme.surfaceVariant
    val rim = if (hurry) WarnOrange else MaterialTheme.colorScheme.onSurfaceVariant
    val moving = flow >= 0.3
    var seconds by remember { mutableFloatStateOf(0f) }
    LaunchedEffect(moving) {
        if (!moving || !ValueAnimator.areAnimatorsEnabled()) return@LaunchedEffect
        val from = seconds
        val start = withFrameNanos { it }
        while (true) seconds = from + withFrameNanos { it - start } / 1e9f
    }
    Box(
        Modifier.size(104.dp, 118.dp).clearAndSetSemantics { contentDescription = if (time == null) tr("Next: {step}", "step" to label) else tr("Next: {step}, {time}", "step" to label, "time" to time) },
        contentAlignment = Alignment.TopCenter,
    ) {
        Canvas(Modifier.fillMaxSize()) {
            val carafe = carafePath(size)
            drawPath(carafe, glass)
            val height = if (moving) (0.8f + flow.toFloat().coerceAtMost(12f) * 0.3f).dp.toPx() else 0f
            clipPath(carafe) {
                wave(level, height, -seconds * 3, 3.dp.toPx(), color.copy(alpha = 0.45f))
                wave(level, height, seconds * 4, 0f, color)
            }
            val y = size.height * 10 / 126
            drawLine(rim, Offset(size.width * 27 / 112, y), Offset(size.width * 85 / 112, y), 5.dp.toPx(), StrokeCap.Round)
        }
        // Dark text on the glass, white text where the coffee stands.
        val plain = MaterialTheme.colorScheme.onSurface
        CarafeText(time, count, label, if (timeIsOver) WarnOrange else plain, plain, Modifier.drawWithContent {
            clipRect(bottom = size.height * surface(level)) { this@drawWithContent.drawContent() }
        })
        CarafeText(time, count, label, Color.White, Color.White, Modifier.drawWithContent {
            clipRect(top = size.height * surface(level)) { this@drawWithContent.drawContent() }
        }, Shadow(Color.Black.copy(alpha = 0.45f), blurRadius = 6f))
        ParticleBurst(splash, 9, 750, Modifier.fillMaxSize()) { drawOval(color, Offset(-3.5.dp.toPx(), -5.dp.toPx()), Size(7.dp.toPx(), 10.dp.toPx())) }
    }
}

@Composable
private fun CarafeText(time: String?, count: Int?, label: String, timeColor: Color, labelColor: Color, modifier: Modifier, shadow: Shadow? = null) {
    val style = TextStyle(fontFamily = RoundedFont, fontWeight = FontWeight.Bold, shadow = shadow)
    Column(modifier.fillMaxSize().padding(start = 14.dp, end = 14.dp, top = 32.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        // The last three seconds: only the number, big.
        if (count != null) Text("$count", color = timeColor, fontSize = 40.sp, lineHeight = 40.sp, maxLines = 1, style = style)
        else if (time != null) Text(time, color = timeColor, fontSize = 22.sp, lineHeight = 26.sp, maxLines = 1, softWrap = false, style = style)
        Text(label, color = labelColor, fontSize = 12.sp, lineHeight = 15.sp, maxLines = 1, softWrap = false, style = style)
    }
}

private class Particle {
    val dx = Random.nextFloat() * 2 - 1
    val up = 0.5f + Random.nextFloat() * 0.5f
    val spin = Random.nextFloat() * 460 - 230
}

/** One short burst of [count] particles whenever [trigger] counts up. Draws past its bounds, never takes touches. */
@Composable
fun ParticleBurst(trigger: Int, count: Int, millis: Int, modifier: Modifier = Modifier, particle: DrawScope.() -> Unit) {
    var progress by remember { mutableFloatStateOf(1f) }
    var particles by remember { mutableStateOf(emptyList<Particle>()) }
    LaunchedEffect(trigger) {
        if (trigger == 0 || !ValueAnimator.areAnimatorsEnabled()) return@LaunchedEffect
        particles = List(count) { Particle() }
        val start = withFrameNanos { it }
        do {
            progress = (withFrameNanos { it - start } / 1e6f / millis).coerceIn(0f, 1f)
        } while (progress < 1f)
    }
    Canvas(modifier) {
        val t = progress
        if (t >= 1f) return@Canvas
        particles.forEach { p ->
            // Up and back down on a parabola that ends below where it started.
            val rise = 4 * t * (1 - t) * p.up - 0.5f * t * t
            // The last quarter shrinks away.
            val size = ((1 - t) * 4).coerceAtMost(1f)
            translate(this.size.width * (0.5f + 0.6f * p.dx * t), this.size.height * (0.2f - 0.6f * rise)) {
                rotate(p.dx * 170 + p.spin * t, Offset.Zero) {
                    scale(size, size, Offset.Zero) { particle() }
                }
            }
        }
    }
}

/** Coffee beans for a five-star cup. */
@Composable
fun BeanBurst(trigger: Int, modifier: Modifier = Modifier) {
    ParticleBurst(trigger, 22, 1500, modifier) {
        drawOval(Color(0xFF9E6136), Offset(-6.dp.toPx(), -8.5.dp.toPx()), Size(12.dp.toPx(), 17.dp.toPx()))
        val crease = Path().apply {
            moveTo(0f, -8.dp.toPx())
            cubicTo(-5.dp.toPx(), -2.dp.toPx(), 5.dp.toPx(), 2.dp.toPx(), 0f, 8.dp.toPx())
        }
        drawPath(crease, Color(0xFF522E17), style = Stroke(1.8.dp.toPx()))
    }
}
