package com.brewlog.app.ui.components

import android.app.Activity
import androidx.activity.compose.LocalActivity
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.window.layout.FoldingFeature
import androidx.window.layout.WindowInfoTracker

/** How much room the window has, and how a foldable is standing. */
enum class WindowShape {
    /** A phone, the outer screen of a foldable, a narrow split screen. */
    PHONE,

    /** Two columns next to each other: an unfolded phone, a tablet. */
    WIDE,

    /** Half folded like a small laptop: one part stands up, the other lies on the table. Flip phones are too narrow for it. */
    TABLETOP;

    companion object {
        fun of(width: Dp, height: Dp, halfFolded: Boolean): WindowShape = when {
            width < 600.dp -> PHONE
            halfFolded -> TABLETOP
            height >= 480.dp -> WIDE
            else -> PHONE
        }
    }
}

/** Where the horizontal hinge of a half-folded phone runs, from the top of the window. */
data class Hinge(val top: Dp, val bottom: Dp)

@Composable
fun rememberWindowShape(hinge: Hinge?): WindowShape {
    val size = LocalWindowInfo.current.containerSize
    val density = LocalDensity.current
    return with(density) { WindowShape.of(size.width.toDp(), size.height.toDp(), hinge != null) }
}

/** The hinge while the phone stands half folded with the hinge lying flat, otherwise null. */
@Composable
fun rememberTabletopHinge(): Hinge? {
    val activity: Activity? = LocalActivity.current
    val density = LocalDensity.current
    val fold by produceState<FoldingFeature?>(null, activity) {
        if (activity == null) return@produceState
        WindowInfoTracker.getOrCreate(activity).windowLayoutInfo(activity).collect { info ->
            value = info.displayFeatures.filterIsInstance<FoldingFeature>().firstOrNull {
                it.state == FoldingFeature.State.HALF_OPENED && it.orientation == FoldingFeature.Orientation.HORIZONTAL
            }
        }
    }
    return remember(fold, density) {
        fold?.let { with(density) { Hinge(it.bounds.top.toDp(), it.bounds.bottom.toDp()) } }
    }
}
