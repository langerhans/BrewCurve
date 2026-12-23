package com.brewlog.app.ui.components

import androidx.activity.compose.LocalActivity
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.clickable
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.TouchApp
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import com.brewlog.app.domain.tr

/** One stop of the app tour: a highlighted element (or none) with a short explanation. */
data class TourStep(
    /** The [tourAnchor] id of the element to highlight; null = a card without a highlight. */
    val anchor: String?,
    val title: String,
    val text: String,
    /** The user taps the highlighted element to go on (it does what it always does), instead of "Next". */
    val tapToContinue: Boolean = false,
)

/**
 * The guided tour of the Brew tab after the setup assistant (same steps as on iOS): dims the screen except one
 * element, explains it, and goes on with "Next" or when you tap the element. Elements report their place with
 * [tourAnchor].
 */
object AppTour {
    var steps by mutableStateOf<List<TourStep>>(emptyList())
        private set
    var index by mutableIntStateOf(0)
        private set
    /** Where each visible element is, in window coordinates. */
    val frames = mutableStateMapOf<String, Rect>()

    val isRunning: Boolean get() = index < steps.size
    val current: TourStep? get() = steps.getOrNull(index)
    val currentFrame: Rect? get() = current?.anchor?.let { frames[it] }

    /** The step waits for its element: after tapping into another screen the tour hides until you're back. */
    val isWaiting: Boolean get() = current?.anchor?.let { frames[it] == null } ?: false

    fun start(espresso: Boolean) {
        steps = steps(espresso)
        index = 0
    }

    fun next() {
        if (isRunning) index += 1
    }

    fun stop() {
        steps = emptyList()
        index = 0
    }

    fun tapped(anchor: String) {
        val step = current ?: return
        if (step.anchor == anchor && step.tapToContinue) index += 1
    }

    fun steps(espresso: Boolean): List<TourStep> = buildList {
        add(TourStep("brew.mode", tr("Filter or espresso"),
            tr("Switch what you brew here. Each side remembers its own brewer, recipe and dose.")))
        add(TourStep("brew.scale", tr("Your scale"),
            tr("Shows the live weight once a scale is connected. Tap it to weigh something quickly.")))
        if (espresso) {
            add(TourStep("brew.machine", tr("Your machine"),
                tr("Temperature, pressure and mode, live from the machine. Connect it in the settings.")))
        } else {
            add(TourStep("brew.scaleCard", tr("Connect the scale"),
                tr("Tap here to connect your Bluetooth scale. Without one, BrewCurve runs as a timer.")))
        }
        add(TourStep("brew.recipe", tr("Pick a recipe"),
            tr("Tap the recipe to see all recipes for your gear, choose one and come back."), tapToContinue = true))
        add(TourStep("brew.dose", if (espresso) tr("Dose and yield") else tr("Coffee and water"),
            if (espresso) tr("Set the dose; the yield follows the recipe's ratio.")
            else tr("Set the coffee; the water and every pour scale with it.")))
        add(TourStep("brew.start", if (espresso) tr("Start the shot") else tr("Start brewing"),
            if (espresso) tr("Tap Start and pull the shot. BrewCurve weighs it and stops it at the yield.")
            else tr("Put the brewer on the scale and tap Start. BrewCurve shows every pour, pings at the target and counts down to the next one.")))
        add(TourStep(null, tr("After every brew"),
            tr("Rate how it tasted and get a tip for next time, like “grind 2 clicks finer”. Every brew lands in the Journal, your bags in Beans, your gear and backups in Gear.")))
    }
}

/**
 * Marks an element the app tour can highlight: reports where it is, counts a tap on it (without taking the tap away),
 * and counts leaving the screen as that tap (it opened another screen). Moving to another place
 * on the same page isn't one: folding the phone rearranges it.
 */
fun Modifier.tourAnchor(id: String): Modifier = composed {
    var frame by remember { mutableStateOf<Rect?>(null) }
    val activity = LocalActivity.current
    val page = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(id) {
        onDispose {
            val leftPage = !page.currentState.isAtLeast(Lifecycle.State.STARTED) && activity?.isChangingConfigurations != true
            if (leftPage) AppTour.tapped(id)
            frame?.let { if (AppTour.frames[id] == it) AppTour.frames.remove(id) }
        }
    }
    this
        .onGloballyPositioned { coordinates ->
            val bounds = coordinates.boundsInWindow()
            if (bounds.width > 1 && bounds.height > 1) {
                frame = bounds
                if (AppTour.frames[id] != bounds) AppTour.frames[id] = bounds
            }
        }
        .pointerInput(id) {
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
                var moved = false
                do {
                    val event = awaitPointerEvent(PointerEventPass.Initial)
                    event.changes.forEach { if ((it.position - down.position).getDistance() > viewConfiguration.touchSlop) moved = true }
                } while (event.changes.any { it.pressed })
                // A scroll that started on it isn't a tap.
                if (!moved) AppTour.tapped(id)
            }
        }
}

/**
 * The dimmed screen with a hole around the highlighted element and the explanation card. Taps in the hole reach the
 * element (four blockers sit around it); taps elsewhere are held back so the tour isn't lost by accident.
 */
@Composable
fun AppTourOverlay() {
    val step = AppTour.current
    val visible = step != null && !AppTour.isWaiting
    var origin by remember { mutableStateOf(Offset.Zero) }
    Box(Modifier.fillMaxSize().onGloballyPositioned { origin = it.boundsInWindow().topLeft }) {
        AnimatedVisibility(visible, enter = fadeIn(), exit = fadeOut()) {
            val shown = step ?: return@AnimatedVisibility
            val density = LocalDensity.current
            val pad = with(density) { 8.dp.toPx() }
            val accent = MaterialTheme.colorScheme.primary
            BoxWithConstraints(Modifier.fillMaxSize()) {
                val width = with(density) { maxWidth.toPx() }
                val height = with(density) { maxHeight.toPx() }
                val edge = with(density) { 4.dp.toPx() }
                // The element plus a margin, but never past the screen's edges.
                val hole = AppTour.currentFrame?.let {
                    Rect(
                        max(it.left - origin.x - pad, edge), max(it.top - origin.y - pad, edge),
                        min(it.right - origin.x + pad, width - edge), min(it.bottom - origin.y + pad, height - edge),
                    )
                }?.takeIf { it.width > 0 && it.height > 0 }
                Canvas(Modifier.fillMaxSize().graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }) {
                    drawRect(Color.Black.copy(alpha = 0.55f))
                    if (hole != null) {
                        val radius = CornerRadius(16.dp.toPx())
                        drawRoundRect(Color.Transparent, hole.topLeft, hole.size, radius, blendMode = BlendMode.Clear)
                        drawRoundRect(accent, hole.topLeft, hole.size, radius,
                            style = androidx.compose.ui.graphics.drawscope.Stroke(2.5.dp.toPx()))
                    }
                }
                // Hold back taps outside the hole.
                val blocks = if (hole == null) listOf(Rect(0f, 0f, width, height)) else listOf(
                    Rect(0f, 0f, width, max(hole.top, 0f)),
                    Rect(0f, min(hole.bottom, height), width, height),
                    Rect(0f, max(hole.top, 0f), max(hole.left, 0f), min(hole.bottom, height)),
                    Rect(min(hole.right, width), max(hole.top, 0f), width, min(hole.bottom, height)),
                )
                blocks.filter { it.width > 0 && it.height > 0 }.forEach { block ->
                    Box(
                        Modifier
                            .offset { IntOffset(block.left.roundToInt(), block.top.roundToInt()) }
                            .size(with(density) { block.width.toDp() }, with(density) { block.height.toDp() })
                            .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) {},
                    )
                }
                // The card: below the element when there is room, else above; without an element in the middle.
                val cardHeightGuess = with(density) { 240.dp.toPx() }
                val gap = with(density) { 14.dp.toPx() }
                val below = hole == null || hole.bottom + gap + cardHeightGuess < height
                val alignment = when {
                    hole == null -> Alignment.Center
                    below -> Alignment.TopCenter
                    else -> Alignment.BottomCenter
                }
                val modifier = when {
                    hole == null -> Modifier
                    below -> Modifier.padding(top = with(density) { (hole.bottom + gap).toDp() })
                    else -> Modifier.padding(bottom = with(density) { (height - hole.top + gap).coerceAtLeast(0f).toDp() })
                }
                Box(Modifier.fillMaxSize().then(modifier).padding(horizontal = 16.dp), contentAlignment = alignment) {
                    TourCard(shown)
                }
            }
        }
    }
}

@Composable
private fun TourCard(step: TourStep) {
    Surface(Modifier.widthIn(max = 420.dp).fillMaxWidth(), shape = RoundedCornerShape(20.dp), color = MaterialTheme.colorScheme.surface,
        shadowElevation = 12.dp) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(tr("{n} of {total}", "n" to AppTour.index + 1, "total" to AppTour.steps.size), Modifier.weight(1f), style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                TextButton(onClick = AppTour::stop) { Text(tr("Skip tour")) }
            }
            Text(step.title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            Text(step.text, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (step.tapToContinue) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Filled.TouchApp, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(tr("Tap the highlighted card"), Modifier.weight(1f), color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.SemiBold)
                    TextButton(onClick = AppTour::next) { Text(tr("Next")) }
                }
            } else {
                Button(onClick = AppTour::next, modifier = Modifier.fillMaxWidth()) {
                    Text(if (AppTour.index + 1 == AppTour.steps.size) tr("Let's brew") else tr("Next"), fontWeight = FontWeight.SemiBold)
                }
            }
        }
    }
}
