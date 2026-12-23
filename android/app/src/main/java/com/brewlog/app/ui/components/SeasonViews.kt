package com.brewlog.app.ui.components

import android.animation.ValueAnimator
import android.os.PowerManager
import androidx.annotation.DrawableRes
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.core.graphics.drawable.toBitmap
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.brewlog.app.LocalContainer
import com.brewlog.app.R
import com.brewlog.app.domain.Season
import kotlinx.coroutines.launch
import java.time.LocalDate
import kotlin.math.PI
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.random.Random

// The seasonal look (Season), as on iOS: a hat on the titles, snow or leaves behind the Brew tab's cards, and what flies
// out of a tapped title. Everything can be switched off in Settings and stands still when the system's animations are off.

/** art/season, converted by scripts/season-art.py. */
@DrawableRes
private fun drawing(name: String): Int = when (name) {
    "hat_santa" -> R.drawable.season_hat_santa
    "hat_party" -> R.drawable.season_hat_party
    "hat_beanie" -> R.drawable.season_hat_beanie
    "hat_jester" -> R.drawable.season_hat_jester
    "hat_hearts" -> R.drawable.season_hat_hearts
    "hat_blossom" -> R.drawable.season_hat_blossom
    "hat_bunny" -> R.drawable.season_hat_bunny
    "hat_straw" -> R.drawable.season_hat_straw
    "hat_crown" -> R.drawable.season_hat_crown
    "hat_leaf" -> R.drawable.season_hat_leaf
    "hat_witch" -> R.drawable.season_hat_witch
    "bit_snow" -> R.drawable.season_bit_snow
    "bit_flake" -> R.drawable.season_bit_flake
    "bit_star" -> R.drawable.season_bit_star
    "bit_confetti1" -> R.drawable.season_bit_confetti1
    "bit_confetti2" -> R.drawable.season_bit_confetti2
    "bit_confetti3" -> R.drawable.season_bit_confetti3
    "bit_heart" -> R.drawable.season_bit_heart
    "bit_petal" -> R.drawable.season_bit_petal
    "bit_egg" -> R.drawable.season_bit_egg
    "bit_ice" -> R.drawable.season_bit_ice
    "bit_bean" -> R.drawable.season_bit_bean
    "bit_leaf_red" -> R.drawable.season_bit_leaf_red
    "bit_leaf_gold" -> R.drawable.season_bit_leaf_gold
    "bit_bat" -> R.drawable.season_bit_bat
    else -> error("No drawing $name")
}

/** The look worn now, null when it is switched off, and its wish for the greeting. Follows the date when the app comes back. */
@Composable
fun rememberSeason(): Pair<Season?, String?> {
    val settings by LocalContainer.current.settings.settings.collectAsStateWithLifecycle()
    var today by remember { mutableStateOf(LocalDate.now()) }
    LifecycleResumeEffect(Unit) {
        today = LocalDate.now()
        onPauseOrDispose {}
    }
    if (!settings.seasonal) return null to null
    val chosen = Season.fromRaw(settings.seasonTheme)
    val season = chosen ?: Season.on(today)
    return season to season.wish(if (chosen == null) today else null)
}

/**
 * A title with the season's hat on its first letter. A tap makes the hat hop and throws a handful of the season; five
 * quick taps fill the screen.
 */
@Composable
fun SeasonTitle(text: String, style: TextStyle = MaterialTheme.typography.titleLarge, hat: Dp = 26.dp) {
    val container = LocalContainer.current
    val settings by container.settings.settings.collectAsStateWithLifecycle()
    val (season) = rememberSeason()
    val density = LocalDensity.current.density
    val scope = rememberCoroutineScope()
    val hop = remember { Animatable(0f) }
    var origin by remember { mutableStateOf(Offset.Zero) }
    val taps = remember { mutableListOf<Long>() }
    Box(
        Modifier.onGloballyPositioned { origin = it.positionInRoot() }
            .pointerInput(season, settings.seasonTaps) {
                if (season == null || !settings.seasonTaps) return@pointerInput
                detectTapGestures { place ->
                    container.haptics.tap()
                    if (!ValueAnimator.areAnimatorsEnabled()) return@detectTapGestures
                    scope.launch {
                        hop.snapTo(0f)
                        hop.animateTo(1f, tween(230, easing = FastOutSlowInEasing))
                        hop.animateTo(0f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMediumLow))
                    }
                    SeasonStage.toss(season.burst, (origin + place) / density)
                    val now = System.currentTimeMillis()
                    taps.removeAll { now - it > 2500 }
                    taps += now
                    if (taps.size >= 5) {
                        taps.clear()
                        SeasonStage.storm(season.burst)
                    }
                }
            },
    ) {
        Text(text, style = style, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (season != null && settings.seasonHats) {
            // On the letter's corner, so the letter can still be read.
            Image(painterResource(drawing(season.hat)), null, Modifier.offset(-hat * 0.42f, -hat * 0.66f).size(hat).graphicsLayer {
                transformOrigin = TransformOrigin(0.5f, 1f)
                translationY = -hop.value * size.height * 0.8f
                rotationZ = -16f + hop.value * 42f
            })
        }
    }
}

private val SIDE = 32.dp

/** The drawings as small bitmaps: many are drawn every frame, in different sizes. */
@Composable
private fun rememberBits(kinds: Set<String>): Map<String, ImageBitmap> {
    val context = LocalContext.current
    val side = with(LocalDensity.current) { SIDE.roundToPx() }
    return remember(kinds, side) {
        kinds.associateWith { ContextCompat.getDrawable(context, drawing(it))!!.toBitmap(side, side).asImageBitmap() }
    }
}

private fun DrawScope.bit(image: ImageBitmap, center: Offset, size: Float, degrees: Float, alpha: Float) {
    val side = size.roundToInt().coerceAtLeast(1)
    withTransform({
        translate(center.x - side / 2f, center.y - side / 2f)
        rotate(degrees, Offset(side / 2f, side / 2f))
    }) { drawImage(image, dstOffset = IntOffset.Zero, dstSize = IntSize(side, side), alpha = alpha) }
}

private class Flake {
    val left = Random.nextFloat()
    val start = Random.nextFloat()
    val seconds = 11 + Random.nextFloat() * 12
    val sway = 10 + Random.nextFloat() * 26
    val size = Random.nextFloat()
    val alpha = 0.45f + Random.nextFloat() * 0.45f
}

/** Snow, leaves or petals drifting down behind the cards. */
@Composable
fun SeasonFalling() {
    val settings by LocalContainer.current.settings.settings.collectAsStateWithLifecycle()
    val (season) = rememberSeason()
    val context = LocalContext.current
    val kinds = season?.falling.orEmpty()
    val saving = remember { context.getSystemService(PowerManager::class.java)?.isPowerSaveMode == true }
    if (!settings.seasonFalling || kinds.isEmpty() || saving || !ValueAnimator.areAnimatorsEnabled()) return
    val images = rememberBits(kinds.toSet())
    val flakes = remember { List(34) { Flake() } }
    var seconds by remember { mutableFloatStateOf(0f) }
    LaunchedEffect(Unit) {
        val begin = withFrameNanos { it }
        while (true) withFrameNanos { seconds = (it - begin) / 1e9f }
    }
    Canvas(Modifier.fillMaxSize()) {
        // Small dots of snow can be many; leaves and hearts only a few.
        flakes.take(if ("bit_snow" in kinds) 34 else 14).forEachIndexed { index, flake ->
            val kind = kinds[index % kinds.size]
            val way = (seconds / flake.seconds + flake.start) % 1f
            val swing = sin((way * 2 + flake.start) * 2 * PI).toFloat()
            val width = if (kind == "bit_snow") 4 + flake.size * 5 else 11 + flake.size * 9
            bit(
                images.getValue(kind),
                Offset(flake.left * size.width + swing * flake.sway.dp.toPx(), way * (size.height + 60.dp.toPx()) - 30.dp.toPx()),
                width.dp.toPx(), if (kind == "bit_bat") swing * 14 else way * 360, flake.alpha,
            )
        }
    }
}

/** Snow lying on the start button. */
@Composable
fun BoxScope.SnowOnTop() {
    val settings by LocalContainer.current.settings.settings.collectAsStateWithLifecycle()
    if (!settings.seasonFalling || rememberSeason().first?.snow != true) return
    Row(Modifier.align(Alignment.TopCenter).fillMaxWidth().offset(y = (-5).dp), horizontalArrangement = Arrangement.SpaceBetween) {
        Image(painterResource(R.drawable.season_drift), null, Modifier.offset(x = (-2).dp).size(104.dp, 41.6.dp))
        Image(painterResource(R.drawable.season_drift), null, Modifier.offset(x = 2.dp).size(82.dp, 32.8.dp).graphicsLayer { scaleX = -1f })
    }
}

/** What flies out of a tapped title, over the whole app ([SeasonStageOverlay] in AppRoot). All measures in dp. */
object SeasonStage {
    class Piece(
        val kind: String, val x: Float, val y: Float, val dx: Float, val dy: Float, val gravity: Float, val spin: Float,
        val size: Float, val delay: Float, val life: Float, val fades: Boolean,
    )

    internal val shows = mutableStateListOf<List<Piece>>()
    internal var width = 400f
    internal var height = 800f

    private fun between(from: Float, to: Float) = from + Random.nextFloat() * (to - from)

    /** A handful thrown up from the title. */
    fun toss(kinds: List<String>, place: Offset) = play(List(14) { index ->
        Piece(kinds[index % kinds.size], place.x, place.y, between(-120f, 120f), between(-210f, -90f), 420f, between(-360f, 360f),
            between(12f, 24f), 0f, between(1.2f, 1.8f), fades = true)
    })

    /** Five quick taps: a few seconds of the season over the whole screen. */
    fun storm(kinds: List<String>) = play(List(70) { index ->
        val life = between(1.8f, 3.6f)
        Piece(kinds[index % kinds.size], between(0f, width), -40f, between(-20f, 45f), (height + 80) / life, 0f, between(-240f, 240f),
            between(14f, 34f), between(0f, 2.2f), life, fades = false)
    })

    private fun play(pieces: List<Piece>) {
        if (shows.size < 6) shows += pieces
    }
}

@Composable
fun SeasonStageOverlay() {
    val density = LocalDensity.current.density
    Box(Modifier.fillMaxSize().onGloballyPositioned {
        SeasonStage.width = it.size.width / density
        SeasonStage.height = it.size.height / density
    }) {
        SeasonStage.shows.forEach { show -> key(show) { ShowCanvas(show) } }
    }
}

@Composable
private fun ShowCanvas(pieces: List<SeasonStage.Piece>) {
    val images = rememberBits(remember(pieces) { pieces.map { it.kind }.toSet() })
    var seconds by remember { mutableFloatStateOf(0f) }
    LaunchedEffect(pieces) {
        val length = pieces.maxOf { it.delay + it.life }
        val begin = withFrameNanos { it }
        while (seconds < length) withFrameNanos { seconds = (it - begin) / 1e9f }
        SeasonStage.shows.remove(pieces)
    }
    Canvas(Modifier.fillMaxSize()) {
        for (piece in pieces) {
            val time = seconds - piece.delay
            if (time < 0 || time > piece.life) continue
            bit(
                images.getValue(piece.kind),
                Offset((piece.x + piece.dx * time).dp.toPx(), (piece.y + piece.dy * time + piece.gravity * time * time / 2).dp.toPx()),
                piece.size.dp.toPx(), piece.spin * time, if (piece.fades) min(1f, (piece.life - time) / 0.5f) else 1f,
            )
        }
    }
}
