package com.brewlog.app.ui.components

import kotlin.math.roundToInt
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.Matrix
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.draw.drawWithCache
import com.brewlog.app.domain.formatDate
import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.BeanAge
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.HourglassBottom
import android.animation.ValueAnimator
import android.graphics.BitmapFactory
import android.util.LruCache
import com.brewlog.app.tools.BeanPhoto
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.brewlog.app.LocalContainer
import com.brewlog.app.domain.BeanVerdict
import com.brewlog.app.domain.BrewMethod
import com.brewlog.app.domain.BuyAgain
import com.brewlog.app.domain.ProcessMethod
import com.brewlog.app.domain.RoastLevel
import com.brewlog.app.domain.StepKind
import com.brewlog.app.domain.TasteAspect
import com.brewlog.app.domain.TasteFeedback
import com.brewlog.app.domain.tr
import com.brewlog.app.ui.theme.GoodGreen
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

// The app's colors and drawings, as on iOS (Palette.swift, BrewerArt.swift).

/** Every brewer, ingredient and taste has its own color next to the accent, the same on every screen. */
object Palette {
    val honey: Color @Composable get() = tone(0xFFC27A12, 0xFFF5B14C)
    val coral: Color @Composable get() = tone(0xFFD65A3C, 0xFFFF8A6B)
    val rose: Color @Composable get() = tone(0xFFCB4480, 0xFFF581AE)
    val plum: Color @Composable get() = tone(0xFF8A56CE, 0xFFBE97F8)
    val sky: Color @Composable get() = tone(0xFF2979CF, 0xFF6CB4FA)
    val lagoon: Color @Composable get() = tone(0xFF158B8B, 0xFF4FD0C8)
    val leaf: Color @Composable get() = tone(0xFF3A8F4E, 0xFF76CF88)
    val mocha: Color @Composable get() = tone(0xFF94623A, 0xFFD09B70)
    val slate: Color @Composable get() = tone(0xFF5C6B80, 0xFF9FB0C8)

    @Composable
    private fun tone(light: Long, dark: Long): Color =
        Color(if (MaterialTheme.colorScheme.background.luminance() < 0.5f) dark else light)

    /** What an icon stands for in this app decides its color, so the same thing looks the same everywhere. */
    @Composable
    fun tint(icon: ImageVector): Color = when (icon.name.substringAfterLast('.')) {
        "Scale", "Star", "AutoAwesome", "Lightbulb", "EmojiEvents" -> honey
        "WaterDrop", "ShowChart", "BarChart" -> sky
        "Opacity", "MenuBook", "SwapHoriz", "Science" -> lagoon
        "Thermostat", "LocalFireDepartment", "Bolt", "Speed" -> coral
        "Eco", "Spa" -> leaf
        "Coffee", "LocalCafe", "Grain" -> mocha
        "Timer", "CalendarToday", "TouchApp", "FormatListNumbered", "Palette" -> plum
        "Favorite", "Notifications", "VolumeUp" -> rose
        "Settings", "Build", "Tune", "Description", "EditNote", "Info" -> slate
        else -> MaterialTheme.colorScheme.primary
    }
}

val BrewMethod.tint: Color
    @Composable get() = when (this) {
        BrewMethod.V60 -> Palette.honey
        BrewMethod.HYBRID -> Palette.lagoon
        BrewMethod.KALITA -> Palette.rose
        BrewMethod.UNIVERSAL -> Palette.sky
        BrewMethod.ESPRESSO -> Palette.mocha
    }

/** For tight spots such as the filter bar. */
val BrewMethod.shortName: String
    get() = when (this) {
        BrewMethod.HYBRID -> "Switch"
        BrewMethod.KALITA -> tr("Flat|brewer")
        BrewMethod.UNIVERSAL -> tr("Any|brewer")
        else -> displayName
    }

val StepKind.tint: Color
    @Composable get() = when (this) {
        StepKind.BLOOM -> Palette.honey
        StepKind.POUR, StepKind.PREINFUSE -> Palette.sky
        StepKind.SWIRL, StepKind.STIR -> Palette.plum
        StepKind.CLOSE_VALVE, StepKind.OPEN_VALVE -> Palette.lagoon
        else -> Palette.mocha
    }

val TasteFeedback.tint: Color
    @Composable get() = when (this) {
        TasteFeedback.PERFECT -> GoodGreen
        TasteFeedback.SOUR -> Palette.honey
        TasteFeedback.BITTER -> Palette.coral
        TasteFeedback.WEAK -> Palette.sky
        TasteFeedback.STRONG -> Palette.rose
        TasteFeedback.ASTRINGENT -> Palette.leaf
        TasteFeedback.FLAT -> Palette.slate
    }

val BeanVerdict.tint: Color
    @Composable get() = when (this) {
        BeanVerdict.STANDOUT -> Palette.honey
        BeanVerdict.SOLID -> Palette.lagoon
        BeanVerdict.ORDINARY -> Palette.slate
    }

val BuyAgain.tint: Color
    @Composable get() = when (this) {
        BuyAgain.YES -> Palette.leaf
        BuyAgain.MAYBE -> Palette.honey
        BuyAgain.NO -> Palette.coral
    }

val TasteAspect.tint: Color
    @Composable get() = when (this) {
        TasteAspect.AROMA -> Palette.plum
        TasteAspect.SWEETNESS -> Palette.rose
        TasteAspect.ACIDITY -> Palette.honey
        TasteAspect.BODY -> Palette.mocha
        TasteAspect.AFTERTASTE -> Palette.lagoon
    }

/** Backs beans without a photo, so the shelf isn't one shade of brown. */
val ProcessMethod.tint: Color
    @Composable get() = when (this) {
        ProcessMethod.WASHED -> Palette.sky
        ProcessMethod.NATURAL -> Palette.rose
        ProcessMethod.HONEY -> Palette.honey
        ProcessMethod.ANAEROBIC -> Palette.plum
        ProcessMethod.OTHER -> Palette.leaf
    }

/** An icon on a soft tile in its own color. */
@Composable
fun IconTile(icon: ImageVector, tint: Color = Palette.tint(icon), size: Dp = 30.dp) {
    Box(
        Modifier.size(size).clip(RoundedCornerShape(size * 0.32f)).background(tint.copy(alpha = 0.17f)),
        contentAlignment = Alignment.Center,
    ) { Icon(icon, null, tint = tint, modifier = Modifier.size(size * 0.58f)) }
}

// MARK: Brewers

private val CoffeeBrown = Color(0xFF8C5430)
private val Crema = Color(0xFFDB9E5C)
private val RinseWater = Color(0xFF6BB8EB)
private val RinseSurface = Color(0xFFC2E6FF)

/** The brewer as a small drawing with coffee (or [water], for rinsing) in it, filling up when it appears. */
@Composable
fun BrewerArt(method: BrewMethod, modifier: Modifier = Modifier, level: Float = 0.6f, size: Dp = 56.dp, water: Boolean = false) {
    var filled by rememberSaveable { mutableStateOf(!ValueAnimator.areAnimatorsEnabled()) }
    LaunchedEffect(Unit) { filled = true }
    val amount by animateFloatAsState(if (filled) level else 0f, spring(0.62f, 45f), label = "level")
    val tint = method.tint
    val line = MaterialTheme.colorScheme.onSurface
    Canvas(modifier.size(size)) {
        // Drawn on a 100 × 100 grid.
        scale(this.size.width / 100f, this.size.height / 100f, Offset.Zero) {
            if (method.isEspresso) drawEspressoCup(tint, line, amount) else drawPourOver(method, tint, line, amount, water)
        }
    }
}

/** [BrewerArt] on a tile in the brewer's color. */
@Composable
fun BrewerTile(method: BrewMethod, level: Float = 0.6f, size: Dp = 58.dp) {
    val tint = method.tint
    Box(
        Modifier.size(size).clip(RoundedCornerShape(size * 0.27f))
            .background(Brush.verticalGradient(listOf(tint.copy(alpha = 0.32f), tint.copy(alpha = 0.12f)))),
        contentAlignment = Alignment.Center,
    ) { BrewerArt(method, level = level, size = size * 0.8f) }
}

private fun DrawScope.box(color: Color, x: Float, y: Float, width: Float, height: Float, radius: Float) =
    drawRoundRect(color, Offset(x, y), Size(width, height), CornerRadius(radius, radius))

private fun DrawScope.fillWithCoffee(vessel: Path, level: Float, top: Float, bottom: Float, water: Boolean = false) = clipPath(vessel) {
    val surface = bottom - (bottom - top) * level.coerceIn(0f, 1.08f)
    if (level <= 0f) return@clipPath
    drawRect(if (water) RinseWater else CoffeeBrown, Offset(0f, surface), Size(100f, 100f))
    drawRect(if (water) RinseSurface else Crema, Offset(0f, surface), Size(100f, 3.5f))
}

private fun DrawScope.drawPourOver(method: BrewMethod, tint: Color, line: Color, level: Float, water: Boolean) {
    val flat = method == BrewMethod.KALITA
    val dripper = Path().apply {
        if (flat) { moveTo(20f, 9f); lineTo(80f, 9f); lineTo(68f, 42f); lineTo(32f, 42f) }
        else { moveTo(17f, 9f); lineTo(83f, 9f); lineTo(58f, 44f); lineTo(42f, 44f) }
        close()
    }
    drawArc(tint.copy(alpha = 0.75f), -70f, 170f, false, Offset(69f, 14f), Size(18f, 18f), style = Stroke(5f, cap = StrokeCap.Round))
    drawPath(dripper, tint)
    val ribs = if (flat) listOf(36f to 41f, 50f to 50f, 64f to 59f) else listOf(34f to 45f, 50f to 50f, 66f to 55f)
    ribs.forEach { (from, to) -> drawLine(Color.White.copy(alpha = 0.45f), Offset(from, 15f), Offset(to, 37f), 2.6f, StrokeCap.Round) }
    box(tint, 13f, 6f, 74f, 7f, 3.5f)
    box(Color.White.copy(alpha = 0.25f), 13f, 6f, 74f, 7f, 3.5f)
    if (method == BrewMethod.HYBRID) {
        box(tint, 31f, 42f, 38f, 11f, 4f)
        box(Color.White.copy(alpha = 0.8f), 64f, 44f, 17f, 6f, 3f)
    } else {
        box(tint, 28f, 43f, 44f, 6f, 3f)
    }
    val glass = Path().apply {
        moveTo(36f, 56f)
        lineTo(64f, 56f)
        cubicTo(80f, 68f, 84f, 94f, 74f, 94f)
        lineTo(26f, 94f)
        cubicTo(16f, 94f, 20f, 68f, 36f, 56f)
        close()
    }
    drawPath(glass, line.copy(alpha = 0.13f))
    fillWithCoffee(glass, level, 60f, 94f, water)
    drawPath(glass, line.copy(alpha = 0.3f), style = Stroke(2.4f, join = StrokeJoin.Round))
}

private fun DrawScope.drawEspressoCup(tint: Color, line: Color, level: Float) {
    // The portafilter with its two streams.
    box(tint, 22f, 8f, 56f, 13f, 5f)
    box(tint.copy(alpha = 0.8f), 40f, 20f, 20f, 7f, 3f)
    box(Crema, 43f, 27f, 3.4f, 28f, 1.7f)
    box(Crema, 54f, 27f, 3.4f, 28f, 1.7f)
    drawArc(tint, -80f, 175f, false, Offset(66f, 50f), Size(20f, 20f), style = Stroke(5.5f, cap = StrokeCap.Round))
    val cup = Path().apply {
        moveTo(22f, 45f)
        lineTo(78f, 45f)
        cubicTo(78f, 70f, 72f, 84f, 60f, 84f)
        lineTo(40f, 84f)
        cubicTo(28f, 84f, 22f, 70f, 22f, 45f)
        close()
    }
    drawPath(cup, line.copy(alpha = 0.13f))
    fillWithCoffee(cup, level, 50f, 84f)
    drawPath(cup, tint, style = Stroke(3.5f, join = StrokeJoin.Round))
    box(tint, 18f, 88f, 64f, 6f, 3f)
}

// MARK: Beans

/** One coffee bean; not [filled] is a dashed outline (a day without coffee). */
@Composable
fun BeanGlyph(modifier: Modifier = Modifier, color: Color = Color(0xFF9E6136), filled: Boolean = true) {
    val outline = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.5f)
    Canvas(modifier.rotate(24f)) {
        val left = size.width * 0.16f
        val top = size.height * 0.04f
        val w = size.width * 0.68f
        val h = size.height * 0.92f
        if (!filled) {
            val dash = PathEffect.dashPathEffect(floatArrayOf(3.dp.toPx(), 3.dp.toPx()))
            drawOval(outline, Offset(left, top), Size(w, h), style = Stroke(1.5.dp.toPx(), pathEffect = dash))
            return@Canvas
        }
        drawOval(color, Offset(left, top), Size(w, h))
        val crease = Path().apply {
            moveTo(left + w / 2, top + h * 0.04f)
            cubicTo(left + w * 0.12f, top + h * 0.36f, left + w * 0.88f, top + h * 0.64f, left + w / 2, top + h * 0.96f)
        }
        drawPath(crease, Color.Black.copy(alpha = 0.4f), style = Stroke(maxOf(size.width * 0.07f, 1.2.dp.toPx()), cap = StrokeCap.Round))
    }
}

/** A coffee bag in the color of the process with a bean in the color of the roast, for beans without a photo. */
@Composable
fun BeanBagArt(roast: RoastLevel, process: ProcessMethod, modifier: Modifier = Modifier) {
    val tint = process.tint
    BoxWithConstraints(
        modifier.background(Brush.linearGradient(listOf(tint.copy(alpha = 0.42f), tint.copy(alpha = 0.16f)))),
        contentAlignment = Alignment.Center,
    ) {
        val side = minOf(maxWidth, maxHeight)
        Box(
            Modifier.rotate(-4f).size(side * 0.52f, side * 0.74f).clip(RoundedCornerShape(side * 0.07f)).background(tint),
            contentAlignment = Alignment.TopCenter,
        ) {
            // The folded top.
            Box(Modifier.fillMaxWidth().height(side * 0.12f).background(Color.Black.copy(alpha = 0.2f)))
            Box(
                Modifier.offset(y = side * 0.24f).size(side * 0.34f).clip(CircleShape).background(Color.White.copy(alpha = 0.9f)),
                contentAlignment = Alignment.Center,
            ) { BeanGlyph(Modifier.size(side * 0.22f, side * 0.24f), roastTint(roast)) }
        }
    }
}

/** Decoded photos for all screens, so scrolling a list doesn't decode them again; sizes in KB. */
private val decodedPhotos = object : LruCache<String, ImageBitmap>(24 * 1024) {
    override fun sizeOf(key: String, value: ImageBitmap) = value.asAndroidBitmap().allocationByteCount / 1024
}

/**
 * The bean's photo decoded once per change, null when it has none. [size]: the shorter side it is shown at. A photo has
 * up to 1024 pixels (4 MB decoded), a row in a list needs a fraction of that. null = the whole photo.
 */
@Composable
fun rememberBeanPhoto(beanId: String?, size: Dp? = null): ImageBitmap? {
    val repo = LocalContainer.current.repository
    val version by repo.photoVersion.collectAsStateWithLifecycle()
    val pixels = size?.let { with(LocalDensity.current) { it.roundToPx() } } ?: 0
    return remember(beanId, version, pixels) {
        val key = "$beanId#$version#$pixels"
        decodedPhotos.get(key) ?: beanId?.let(repo::beanPhoto)?.let { decodePhoto(it, pixels) }?.also { decodedPhotos.put(key, it) }
    }
}

private fun decodePhoto(bytes: ByteArray, pixels: Int): ImageBitmap? {
    val options = BitmapFactory.Options()
    if (pixels > 0) {
        options.inJustDecodeBounds = true
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        options.inSampleSize = BeanPhoto.sampleSize(options.outWidth, options.outHeight, pixels)
        options.inJustDecodeBounds = false
    }
    return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)?.asImageBitmap()
}

/** The bean's photo filling its frame, or its bag drawn. [size]: see [rememberBeanPhoto]. */
@Composable
fun BeanPicture(beanId: String, roast: RoastLevel, process: ProcessMethod, modifier: Modifier = Modifier, size: Dp? = null) {
    val photo = rememberBeanPhoto(beanId, size)
    if (photo != null) Image(photo, null, modifier, contentScale = ContentScale.Crop) else BeanBagArt(roast, process, modifier)
}

/** What's left in the bag: green, then honey, then coral when it runs out. */
@Composable
fun RemainingBar(remaining: Double, bag: Double, modifier: Modifier = Modifier) {
    val share = if (bag > 0) (remaining / bag).coerceIn(0.0, 1.0).toFloat() else 0f
    val color = when {
        share > 0.4f -> Palette.leaf
        share > 0.15f -> Palette.honey
        else -> Palette.coral
    }
    Box(modifier.fillMaxWidth().height(6.dp).clip(CircleShape).background(MaterialTheme.colorScheme.surfaceVariant)) {
        Box(Modifier.fillMaxWidth(share).fillMaxHeight().clip(CircleShape).background(color))
    }
}

/** Two weeks of rest after roasting: how far the beans are, and from when they taste best. */
@Composable
fun RestLine(roastDate: Long, modifier: Modifier = Modifier) {
    val days = Bean(roastDate = roastDate).daysOffRoast() ?: return
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        if (BeanAge.phase(days) == BeanAge.Phase.RESTING) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.HourglassBottom, null, Modifier.size(16.dp), tint = Palette.honey)
                Spacer(Modifier.width(6.dp))
                Text(tr("Resting"), Modifier.weight(1f), style = MaterialTheme.typography.labelLarge)
                Text(tr("{n} of {total} days", "n" to days, "total" to BeanAge.REST_DAYS), style = MaterialTheme.typography.labelLarge)
            }
            Box(Modifier.fillMaxWidth().height(6.dp).clip(CircleShape).background(MaterialTheme.colorScheme.surfaceVariant)) {
                Box(Modifier.fillMaxWidth(days.coerceAtLeast(0) / BeanAge.REST_DAYS.toFloat()).fillMaxHeight().clip(CircleShape).background(Palette.honey))
            }
        }
        Text(BeanAge.rest(days, formatDate(roastDate + BeanAge.REST_DAYS * 86_400_000L)), style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

private val icicles = floatArrayOf(20f, 11f, 28f, 14f, 9f, 23f, 12f, 17f)
private val frost = floatArrayOf(10f, 3f, 12f, 5f, 9f, 2f)

/** The ice around frozen beans, over the clipped content. The same edge as web/src/ui/iceFrame.tsx and IceFrame in BeanViews.swift. */
fun Modifier.iceFrame(): Modifier = drawWithCache {
    val edge = iceEdge(size.width / density, size.height / density)
    edge.transform(Matrix().apply { scale(density, density) })
    val ring = Path().apply {
        fillType = PathFillType.EvenOdd
        addRect(Rect(Offset.Zero, size))
        addPath(edge)
    }
    val ice = Brush.linearGradient(0f to Color(0xF2FFFFFF), 0.5f to Color(0xE6CDEBFF), 1f to Color(0xE68FCBF7), end = Offset(size.width, size.height))
    val chill = Brush.verticalGradient(0f to Color(0x4DBFE6FF), 0.6f to Color(0x00BFE6FF))
    onDrawWithContent {
        drawContent()
        drawRect(chill)
        drawPath(ring, ice)
        drawPath(edge, Color(0xBFFFFFFF), style = Stroke(1.dp.toPx()))
    }
}

/** Where the ice ends on the inside, in dp: icicles at the top, uneven frost on the other sides. */
private fun iceEdge(w: Float, h: Float): Path = Path().apply {
    if (w <= 60 || h <= 60) return@apply
    moveTo(5f, 24f)
    quadraticTo(5f, 6f, 20f, 6f)
    val count = ((w - 44) / 11).roundToInt().coerceAtLeast(1)
    val step = (w - 44) / count
    for (i in 0..count) {
        val x = 22 + step * i
        // Short on the right, where a tile shows the verdict.
        val tip = if (x > w - 62) minOf(icicles[i % 8], 11f) else icicles[i % 8]
        lineTo(x - 4.5f, 6f)
        quadraticTo(x - 1, 7f, x, tip)
        quadraticTo(x + 1, 7f, x + 4.5f, 6f)
    }
    lineTo(w - 20, 6f)
    quadraticTo(w - 5, 6f, w - 5, 24f)
    val rows = ((h - 46) / 24).roundToInt().coerceAtLeast(1)
    val tall = (h - 46) / rows
    for (i in 0 until rows) quadraticTo(w - frost[i % 6], 24 + tall * (i + 0.5f), w - 5, 24 + tall * (i + 1))
    quadraticTo(w - 5, h - 5, w - 22, h - 5)
    val columns = ((w - 44) / 26).roundToInt().coerceAtLeast(1)
    val wide = (w - 44) / columns
    for (i in 0 until columns) quadraticTo(w - 22 - wide * (i + 0.5f), h - frost[i % 6], w - 22 - wide * (i + 1), h - 5)
    quadraticTo(5f, h - 5, 5f, h - 22)
    for (i in 0 until rows) quadraticTo(frost[(i + 2) % 6], h - 22 - tall * (i + 0.5f), 5f, h - 22 - tall * (i + 1))
    close()
}

// MARK: Segments

data class Segment<T>(val value: T, val title: String, val icon: ImageVector, val tint: Color, val marked: Boolean = false)

/**
 * Icons with their names side by side over the full width. The highlight slides to the chosen one in its color.
 * [stacked] puts the name under the icon, for more than three options.
 */
@Composable
fun <T> SegmentBar(options: List<Segment<T>>, selection: T, modifier: Modifier = Modifier, stacked: Boolean = false, onPick: (T) -> Unit) {
    if (options.isEmpty()) return
    val haptics = LocalContainer.current.haptics
    val index = options.indexOfFirst { it.value == selection }.coerceAtLeast(0)
    val height = if (stacked) 58.dp else 42.dp
    BoxWithConstraints(
        modifier.fillMaxWidth().clip(RoundedCornerShape(if (stacked) 20.dp else 16.dp))
            .background(MaterialTheme.colorScheme.surface).padding(4.dp),
    ) {
        val width = maxWidth / options.size
        val x by animateDpAsState(width * index, spring(0.68f, 380f), label = "segment")
        val color by animateColorAsState(options[index].tint, label = "segmentColor")
        Box(Modifier.offset(x = x).size(width, height).clip(RoundedCornerShape(if (stacked) 16.dp else 12.dp)).background(color.copy(alpha = 0.2f)))
        Row {
            options.forEach { option ->
                val chosen = option.value == options[index].value
                val content = if (chosen) option.tint else MaterialTheme.colorScheme.onSurfaceVariant
                val pop by animateFloatAsState(if (chosen) 1.12f else 1f, spring(Spring.DampingRatioMediumBouncy, Spring.StiffnessMedium), label = "pop")
                val source = remember { MutableInteractionSource() }
                val cell = Modifier.weight(1f).height(height).springy(source)
                    .clickable(source, null, role = Role.Tab) { onPick(option.value); haptics.tap() }
                    .semantics {
                        selected = chosen
                        if (option.marked) contentDescription = tr("{name}, your brewer", "name" to option.title)
                    }
                val icon: @Composable () -> Unit = {
                    Box {
                        Icon(option.icon, null, Modifier.size(if (stacked) 22.dp else 18.dp).graphicsLayer(scaleX = pop, scaleY = pop), tint = content)
                        if (option.marked) Box(Modifier.align(Alignment.TopEnd).offset(6.dp, (-2).dp).size(7.dp).clip(CircleShape).background(option.tint))
                    }
                }
                val title: @Composable () -> Unit = {
                    Text(option.title, color = content, fontWeight = FontWeight.SemiBold, maxLines = 1, softWrap = false, overflow = TextOverflow.Ellipsis,
                        style = if (stacked) MaterialTheme.typography.labelMedium else MaterialTheme.typography.labelLarge)
                }
                if (stacked) {
                    Column(cell, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                        icon()
                        Spacer(Modifier.height(4.dp))
                        title()
                    }
                } else {
                    Row(cell, horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
                        icon()
                        Spacer(Modifier.width(6.dp))
                        title()
                    }
                }
            }
        }
    }
}

// MARK: Motion

/** The brew's weight curve, small. Read off the main thread, then drawn from left to right. */
@Composable
fun BrewSparkline(brewId: String, tint: Color, modifier: Modifier = Modifier) {
    val repo = LocalContainer.current.repository
    val points by produceState(emptyList<Offset>(), brewId) {
        value = withContext(Dispatchers.IO) {
            val samples = repo.samples(brewId)
            val end = samples.lastOrNull()?.t ?: 0.0
            val peak = samples.maxOfOrNull { it.w } ?: 0.0
            if (samples.size < 2 || end <= 0 || peak <= 0) emptyList()
            else samples.filterIndexed { i, _ -> i % maxOf(samples.size / 48, 1) == 0 || i == samples.lastIndex }
                .map { Offset((it.t / end).toFloat(), (it.w / peak).toFloat().coerceIn(0f, 1f)) }
        }
    }
    val drawn = remember(brewId) { Animatable(0f) }
    LaunchedEffect(points) { if (points.isNotEmpty()) drawn.animateTo(1f, tween(700)) }
    Canvas(modifier) {
        if (points.isEmpty()) return@Canvas
        fun at(p: Offset) = Offset(p.x * size.width, size.height - p.y * size.height)
        val line = Path().apply {
            points.forEachIndexed { i, p -> at(p).let { if (i == 0) moveTo(it.x, it.y) else lineTo(it.x, it.y) } }
        }
        val area = Path().apply {
            addPath(line)
            lineTo(size.width, size.height)
            lineTo(0f, size.height)
            close()
        }
        clipRect(right = size.width * drawn.value) {
            drawPath(area, Brush.verticalGradient(listOf(tint.copy(alpha = 0.35f), tint.copy(alpha = 0.02f))))
            drawPath(line, tint, style = Stroke(2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
        }
    }
}

/** Comes in from below with a small spring, one card after the other ([index]); once, not on every scroll. */
fun Modifier.riseIn(index: Int = 0): Modifier = composed {
    var seen by rememberSaveable { mutableStateOf(!ValueAnimator.areAnimatorsEnabled()) }
    val progress = remember { Animatable(if (seen) 1f else 0f) }
    LaunchedEffect(Unit) {
        if (seen) return@LaunchedEffect
        seen = true
        delay(minOf(index, 7) * 45L)
        progress.animateTo(1f, spring(0.74f, 160f))
    }
    graphicsLayer {
        alpha = progress.value.coerceIn(0f, 1f)
        translationY = (1 - progress.value) * 22.dp.toPx()
        val grown = 0.94f + 0.06f * progress.value
        scaleX = grown
        scaleY = grown
    }
}
