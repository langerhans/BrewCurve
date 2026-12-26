package com.brewlog.app.domain

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

// Port of BrewCurve/Recipes/Recipe.swift. JSON field names are identical, so recipes.json is shared with iOS.

@Serializable
enum class BrewMethod(val english: String, private val shown: () -> String = { english }) {
    @SerialName("v60") V60("V60"),
    @SerialName("switch") HYBRID("Hario Switch"),
    @SerialName("kalita") KALITA("Flat bottom", { tr("Flat bottom") }),
    @SerialName("universal") UNIVERSAL("Any pour-over", { tr("Any pour-over") }),
    // Espresso recipes come with the shared recipes.json / online list (iOS has the full espresso mode).
    @SerialName("espresso") ESPRESSO("Espresso", { tr("Espresso") });

    val displayName: String get() = shown()

    val isEspresso: Boolean get() = this == ESPRESSO
}

@Serializable
enum class StepKind(private val shown: () -> String) {
    @SerialName("bloom") BLOOM({ tr("Bloom") }),
    @SerialName("pour") POUR({ tr("Pour") }),
    @SerialName("swirl") SWIRL({ tr("Swirl") }),
    @SerialName("stir") STIR({ tr("Stir") }),
    @SerialName("closeValve") CLOSE_VALVE({ tr("Close valve") }),
    @SerialName("openValve") OPEN_VALVE({ tr("Open valve") }),
    @SerialName("remove") REMOVE({ tr("Remove dripper") }),
    @SerialName("preinfuse") PREINFUSE({ tr("Pre-infusion") }),
    @SerialName("extract") EXTRACT({ tr("Extract") });

    val title: String get() = shown()

    val isPour: Boolean get() = this == BLOOM || this == POUR || this == EXTRACT
}

@Serializable
enum class ValveState {
    @SerialName("open") OPEN,
    @SerialName("closed") CLOSED,
}

@Serializable
data class RecipeStep(
    val kind: StepKind = StepKind.POUR,
    /** Start time in seconds from brew start. */
    val time: Double = 0.0,
    /** Cumulative target weight in grams (pours/blooms only). */
    val target: Double? = null,
    /** Valve state for hybrid brewers like the Hario Switch. */
    val valve: ValveState? = null,
    val note: String? = null,
    val water: Double? = null,
    val description: String? = null,
    /** How to pour; without it the note decides ([pourStyle]). */
    val pour: PourStyle? = null,
) {
    val effectiveTarget: Double? get() = target ?: water
    val effectiveNote: String? get() = note ?: description

    /** The note of a built-in recipe in the language of the app; your own as you wrote it. */
    val shownNote: String? get() = effectiveNote?.let(::builtIn)

    val headline: String
        get() = if (kind.isPour && effectiveTarget != null) {
            val amount = "${roundHalfAway(effectiveTarget!!).toLong()} g"
            when (kind) {
                StepKind.BLOOM -> tr("Bloom to {amount}", "amount" to amount)
                StepKind.EXTRACT -> tr("Extract to {amount}", "amount" to amount)
                else -> tr("Pour to {amount}", "amount" to amount)
            }
        } else {
            kind.title
        }
}

@Serializable
data class TasteProfile(
    val acidity: Int = 3,
    val sweetness: Int = 3,
    val body: Int = 3,
    val clarity: Int = 3,
)

/** One phase of an espresso pressure profile, sent to a GaggiMate as it is (pre-infusion, soak, ramp, decline). */
@Serializable
data class PressurePhase(
    val name: String = "Phase",
    /** How long the phase runs at most, in seconds. */
    val seconds: Double = 10.0,
    /** Target pressure in bar; 0 = pump off (a soak). */
    val pressure: Double = 9.0,
    /** Part of the pre-infusion rather than the extraction. */
    val preinfusion: Boolean? = null,
    /** Seconds to move linearly from the previous pressure to this one; null = right away. */
    val ramp: Double? = null,
)

@Serializable
data class Recipe(
    val id: String = newId(),
    val name: String = "",
    val author: String = "",
    val method: BrewMethod = BrewMethod.UNIVERSAL,
    val summary: String = "",
    /** Plain-language description of how the cup should taste. */
    val tasteNotes: String = "",
    val taste: TasteProfile = TasteProfile(),
    val dose: Double = 15.0,
    val water: Double = 250.0,
    val temperature: Double = 93.0,
    val grind: String = "",
    /** Expected total brew time (incl. drawdown) in seconds. */
    val targetTime: Double = 180.0,
    /** Healthy average pour rate range in g/s. */
    val flowMin: Double = 3.0,
    val flowMax: Double = 6.0,
    val steps: List<RecipeStep> = emptyList(),
    val tips: List<String> = emptyList(),
    val isCustom: Boolean? = null,
    /** Espresso: peak brew pressure in bar the recipe is designed for (e.g. 9, or 6 for turbo shots). */
    val pressure: Double? = null,
    /** Espresso: an exact pressure curve for machines with pressure control (GaggiMate). Null = built from
     *  [pressure] and the pre-infusion step. */
    val pressureProfile: List<PressurePhase>? = null,
    /** Milk drinks: milk in grams. Set on iPhone and kept here, so a sync doesn't lose it. */
    val milk: Double? = null,
) {
    val isEspresso: Boolean get() = method == BrewMethod.ESPRESSO

    /** The texts of a built-in recipe in the language of the app; your own as you wrote them. */
    val shownSummary: String get() = builtIn(summary)
    val shownTasteNotes: String get() = builtIn(tasteNotes)
    val shownGrind: String get() = builtIn(grind)
    val shownTips: List<String> get() = tips.map(::builtIn)

    val ratio: Double get() = if (dose > 0) water / dose else 0.0

    val ratioText: String get() = "1:" + num1(ratio)

    val pourSteps: List<RecipeStep> get() = steps.filter { it.kind.isPour && it.target != null }

    /** Copy scaled to a new dose. Times stay the same; weights scale with the dose. */
    fun scaled(newDose: Double): Recipe {
        if (dose <= 0 || newDose <= 0 || abs(newDose - dose) <= 0.01) return this
        val factor = newDose / dose
        return copy(
            dose = newDose,
            water = roundHalfAway(water * factor),
            steps = steps.map { step ->
                val target = step.target
                if (target != null) step.copy(target = roundHalfAway(target * factor)) else step
            },
        )
    }

    /** Expected cumulative weight over time, used to draw the "ideal" line on charts. */
    fun targetCurve(): List<Pair<Double, Double>> {
        val points = mutableListOf(0.0 to 0.0)
        var previous = 0.0
        val idealFlow = max((flowMin + flowMax) / 2, 1.0)
        val pours = pourSteps
        pours.forEachIndexed { offset, step ->
            val target = step.target ?: return@forEachIndexed
            val nextStart = if (offset + 1 < pours.size) pours[offset + 1].time else targetTime
            var duration = (target - previous) / idealFlow
            duration = min(duration, max(nextStart - step.time - 1, 1.0))
            points.add(step.time to previous)
            points.add(step.time + duration to target)
            previous = target
        }
        points.add(targetTime to previous)
        return points
    }
}
