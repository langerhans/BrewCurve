@file:OptIn(ExperimentalLayoutApi::class)

package com.brewlog.app.ui.components

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.EmojiEvents
import androidx.compose.material.icons.filled.ShoppingCart
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
import androidx.compose.material.icons.filled.Verified
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.brewlog.app.LocalContainer
import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.BeanVerdict
import com.brewlog.app.domain.BuyAgain
import com.brewlog.app.domain.StarScore
import com.brewlog.app.domain.TasteAspect
import com.brewlog.app.domain.TasteFeedback
import com.brewlog.app.domain.tr
import com.brewlog.app.ui.theme.GoodGreen
import com.brewlog.app.ui.theme.StarOrange
import kotlin.math.sin

/** Reports where a finger slides sideways (0..1). Taps still reach what lies inside, and scrolling stays with the page. */
private fun Modifier.slide(onSlide: (Float) -> Unit, onEnd: () -> Unit): Modifier = composed {
    val slide by rememberUpdatedState(onSlide)
    val end by rememberUpdatedState(onEnd)
    pointerInput(Unit) {
        detectHorizontalDragGestures(onDragEnd = { end() }, onDragCancel = { end() }) { change, _ ->
            change.consume()
            slide((change.position.x / size.width).coerceIn(0f, 1f))
        }
    }
}

/** How much of the segment or star [index] (1..5) a value fills. */
private fun share(value: Double, index: Int): Float = (value - (index - 1)).coerceIn(0.0, 1.0).toFloat()

@Composable
private fun PartStar(share: Float, size: Dp, empty: Color, modifier: Modifier = Modifier) {
    Box(modifier.size(size)) {
        Icon(Icons.Filled.StarBorder, null, Modifier.size(size), tint = empty)
        if (share > 0) Icon(Icons.Filled.Star, null, Modifier.size(size).drawWithContent {
            clipRect(right = this.size.width * share) { this@drawWithContent.drawContent() }
        }, tint = StarOrange)
    }
}

/**
 * Five stars: tap the left half of a star for the half (the same value again clears the rating), slide sideways for the
 * values in between. What it means stands below.
 */
@Composable
fun StarRating(score: Double, onChange: (Double) -> Unit) {
    val haptics = LocalContainer.current.haptics
    // While the finger slides; saved when it lifts.
    var draft by remember { mutableStateOf<Double?>(null) }
    val shown = draft ?: score
    // The filled stars hop, one after the other, when a new score is tapped.
    val hop = remember { Animatable(1f) }
    var tapped by remember { mutableIntStateOf(0) }
    LaunchedEffect(tapped) {
        if (tapped == 0) return@LaunchedEffect
        hop.snapTo(0f)
        hop.animateTo(1f, tween(450, easing = LinearEasing))
    }
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Row(Modifier.slide(
            onSlide = { part ->
                val next = if (part < 0.05f) 0.0 else StarScore.snapped(part * 5.0)
                // A tick at every half star.
                if ((next * 2).toInt() != ((draft ?: score) * 2).toInt()) haptics.tap()
                draft = next
            },
            onEnd = {
                draft?.takeIf { it != score }?.let(onChange)
                draft = null
            },
        )) {
            for (i in 1..5) {
                Box(Modifier.size(50.dp), contentAlignment = Alignment.Center) {
                    PartStar(share(shown, i), 40.dp, MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.4f), Modifier.graphicsLayer {
                        val t = if (i - 0.5 <= score) (hop.value * 1.6f - i * 0.12f).coerceIn(0f, 1f) else 0f
                        val jump = sin(t * Math.PI).toFloat()
                        translationY = -7.dp.toPx() * jump
                        scaleX = 1 + 0.15f * jump
                        scaleY = scaleX
                    })
                    Row(Modifier.size(50.dp)) {
                        for (value in listOf(i - 0.5, i.toDouble())) {
                            Box(
                                Modifier.weight(1f).fillMaxHeight()
                                    .semantics { contentDescription = tr(if (value == 1.0) "{n} star" else "{n} stars", "n" to StarScore.text(value)) }
                                    .clickable(remember { MutableInteractionSource() }, indication = null) {
                                        tapped += 1
                                        onChange(if (score == value) 0.0 else value)
                                    },
                            )
                        }
                    }
                }
            }
        }
        Text(
            if (shown > 0) "${StarScore.text(shown)} · ${StarScore.word(shown)}" else StarScore.word(0.0),
            fontWeight = FontWeight.SemiBold,
            color = if (shown > 0) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
fun StarsLabel(score: Double) {
    Row(Modifier.semantics { contentDescription = tr("{n} of 5 stars", "n" to StarScore.text(score)) }) {
        for (i in 1..5) PartStar(share(score, i), 11.dp, MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.3f))
    }
}

/** "Got the best out of it": says the brew can't be improved, not how good it was, so it leaves the stars alone. */
@Composable
fun BestOutOfItButton(selected: Boolean, onClick: () -> Unit) {
    val shape = RoundedCornerShape(14.dp)
    val tint = if (selected) GoodGreen else MaterialTheme.colorScheme.onSurface
    Row(
        Modifier.fillMaxWidth().clip(shape)
            .background(if (selected) GoodGreen.copy(alpha = 0.16f) else MaterialTheme.colorScheme.surfaceVariant)
            .border(1.5.dp, if (selected) GoodGreen else androidx.compose.ui.graphics.Color.Transparent, shape)
            .clickable(onClick = onClick)
            .padding(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.Filled.Verified, null, Modifier.size(24.dp), tint = tint)
        Spacer(Modifier.width(12.dp))
        Column {
            Text(TasteFeedback.PERFECT.title, fontWeight = FontWeight.SemiBold, color = tint)
            Text(TasteFeedback.PERFECT.subtitle, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

/** Five segments for one part of the taste: tap for a whole value (again clears it, 0), slide for the ones in between. */
@Composable
fun AspectRow(aspect: TasteAspect, value: Double, onChange: (Double) -> Unit) {
    val haptics = LocalContainer.current.haptics
    var draft by remember { mutableStateOf<Double?>(null) }
    val shown = draft ?: value
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(aspect.title, Modifier.width(92.dp), style = MaterialTheme.typography.bodyMedium)
        Row(Modifier.weight(1f).slide(
            onSlide = { part ->
                // From 1 to 5 in tenths; all the way to the left clears it.
                val next = if (part < 0.05f) 0.0 else StarScore.snapped(part * 5.0).coerceAtLeast(1.0)
                if ((next * 2).toInt() != ((draft ?: value) * 2).toInt()) haptics.tap()
                draft = next
            },
            onEnd = {
                draft?.takeIf { it != value }?.let(onChange)
                draft = null
            },
        )) {
            for (i in 1..5) {
                Box(
                    Modifier.weight(1f).height(44.dp)
                        .semantics { contentDescription = tr("{aspect} {n} of 5", "aspect" to aspect.title, "n" to i) }
                        .clickable(remember { MutableInteractionSource() }, indication = null) { onChange(if (value == i.toDouble()) 0.0 else i.toDouble()) }
                        .padding(horizontal = 2.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Box(Modifier.fillMaxWidth().height(12.dp).clip(RoundedCornerShape(50)).background(MaterialTheme.colorScheme.surfaceVariant)) {
                        Box(Modifier.fillMaxWidth(share(shown, i)).fillMaxHeight().background(aspect.tint))
                    }
                }
            }
        }
        Text(if (shown > 0) StarScore.text(shown) else "–", Modifier.width(34.dp).padding(start = 8.dp), fontWeight = FontWeight.SemiBold, maxLines = 1)
    }
}

/** Is the coffee a standout or nothing special, and would you buy it again? Kept with the bean, not the brew. */
@Composable
fun BeanVerdictChips(verdict: BeanVerdict?, buyAgain: BuyAgain?, onVerdict: (BeanVerdict?) -> Unit, onBuyAgain: (BuyAgain?) -> Unit) {
    Text(tr("Overall"), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    Spacer(Modifier.height(8.dp))
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        BeanVerdict.entries.forEach { item ->
            PillChip(item.title, verdict == item, tint = item.tint, optional = true) {
                onVerdict(if (verdict == item) null else item)
            }
        }
    }
    Spacer(Modifier.height(14.dp))
    Text(tr("Would you buy it again?"), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    Spacer(Modifier.height(8.dp))
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        BuyAgain.entries.forEach { item ->
            PillChip(item.title, buyAgain == item, tint = item.tint, optional = true) {
                onBuyAgain(if (buyAgain == item) null else item)
            }
        }
    }
}

/** The verdict as small icons for the bean list: trophy for a standout, cart to buy again. */
@Composable
fun BeanVerdictIcons(bean: Bean) {
    Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        if (bean.verdict == BeanVerdict.STANDOUT) {
            Icon(Icons.Filled.EmojiEvents, BeanVerdict.STANDOUT.title, Modifier.size(16.dp), tint = StarOrange)
        }
        when (bean.buyAgain) {
            BuyAgain.YES -> Icon(Icons.Filled.ShoppingCart, BuyAgain.YES.title, Modifier.size(16.dp), tint = GoodGreen)
            BuyAgain.NO -> Icon(Icons.Filled.Cancel, BuyAgain.NO.title, Modifier.size(16.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
            else -> Unit
        }
    }
}
