package com.brewlog.app.domain

import kotlin.math.ceil
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** How the water goes on the bed: in circles, or straight down in the middle. */
@Serializable
enum class PourStyle(private val shown: () -> String) {
    @SerialName("circular") CIRCULAR({ tr("In circles") }),
    @SerialName("straight") STRAIGHT({ tr("Straight, in the middle") });

    val label: String get() = shown()
}

/** The step's own setting, otherwise what its note says; in circles when the recipe says nothing. */
val RecipeStep.pourStyle: PourStyle get() = pour ?: pourStyleOf(effectiveNote)

private val circles = Regex("circ|spiral|kreis", RegexOption.IGNORE_CASE)
private val straight = Regex("\\b(cent(er|re|ral)|middle|mitt(e|ig)|zentr|straight(?! (away|after)))", RegexOption.IGNORE_CASE)

fun pourStyleOf(note: String?): PourStyle =
    if (note != null && !circles.containsMatchIn(note) && straight.containsMatchIn(note)) PourStyle.STRAIGHT else PourStyle.CIRCULAR

/** Without a scale: whether the recipe has water running at this moment, from 3 seconds before a pour starts. */
fun Recipe.isPourTime(elapsed: Double): Boolean = targetCurve().zipWithNext().any { (start, end) ->
    end.second > start.second && elapsed >= start.first - 3 && elapsed < end.first
}

/** [on] of three lights are on; [go]: all green, it is time. */
data class StartLightState(val on: Int = 0, val go: Boolean = false) {
    /** The number to show: 3, 2, 1, null when nothing is counted. */
    val count: Int? get() = if (on > 0 && !go) 4 - on else null
}

/**
 * Three start lights before every step and the end of the brew: one more is on with each of the last three seconds,
 * then all are green for a moment.
 */
fun Recipe.startLights(elapsed: Double): StartLightState {
    val times = (steps.map { it.time } + targetTime).filter { it > 0 }
    if (times.any { elapsed >= it && elapsed - it < 0.9 }) return StartLightState(3, go = true)
    val remaining = (times.filter { it > elapsed }.minOrNull() ?: return StartLightState()) - elapsed
    return if (remaining <= 3) StartLightState(4 - ceil(remaining).toInt()) else StartLightState()
}
