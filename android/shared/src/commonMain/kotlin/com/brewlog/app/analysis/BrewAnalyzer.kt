package com.brewlog.app.analysis

import com.brewlog.app.domain.FilterFlow
import com.brewlog.app.domain.GrinderSpec
import com.brewlog.app.domain.ProcessMethod
import com.brewlog.app.domain.Recipe
import com.brewlog.app.domain.RecipeFilter
import com.brewlog.app.domain.RecipeStep
import com.brewlog.app.domain.RoastLevel
import com.brewlog.app.domain.StepKind
import com.brewlog.app.domain.TasteFeedback
import com.brewlog.app.domain.ValveState
import com.brewlog.app.domain.WeightSample
import com.brewlog.app.domain.fmt1
import com.brewlog.app.domain.mmss
import com.brewlog.app.domain.roundHalfAway
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.truncate

// Rule-based (no AI) brew analysis. 1:1 port of BrewAnalyzer.swift: keep thresholds and texts identical. The order of the
// tips comes from Shared/advice.json (AdviceNet.kt); scripts/advice-cases.json holds brews all platforms have to agree on.

data class GrinderContext(val name: String, val spec: GrinderSpec, val currentValue: Double?)

/** A previous brew of the same bean (and grinder), used to bracket the grind setting. */
data class PastBrew(
    val date: Long,
    val recipeId: String,
    val grindValue: Double?,
    /** Half stars, 0 = not rated. */
    val rating: Double,
    val feedback: Set<TasteFeedback>,
    val totalTime: Double,
    val waterTemp: Double = 0.0,
    /** Water per gram of coffee. */
    val ratio: Double = 0.0,
)

data class AnalysisInput(
    val recipe: Recipe,
    val samples: List<WeightSample>,
    val usedScale: Boolean,
    val totalTime: Double,
    val finalWeight: Double,
    val dose: Double,
    val waterTemp: Double,
    val roastLevel: RoastLevel?,
    val daysOffRoast: Int?,
    val filterName: String,
    val filterFlow: FilterFlow?,
    val filterIdealRoast: RoastLevel?,
    val grinder: GrinderContext?,
    val feedback: Set<TasteFeedback>,
    /** Earlier brews with the same bean and grinder, newest first (excluding the analysed brew). */
    val history: List<PastBrew>,
    /** Recipes BrewCurve may point to (built-in list); the brewed recipe itself is never suggested. */
    val alternatives: List<Recipe> = emptyList(),
    /** Espresso: pressure, temperature and flow from the machine or pressure sensor. */
    val machine: List<com.brewlog.app.domain.MachineSample> = emptyList(),
    /** Exact stars, 0 = not rated. */
    val score: Double = 0.0,
    val tasteScores: Map<String, Double> = emptyMap(),
    val process: ProcessMethod? = null,
    /** Measured extraction and strength in %. */
    val extraction: Double? = null,
    val tds: Double? = null,
    /** The brewing water was chosen. */
    val waterLogged: Boolean = false,
    /** What the last brews with other beans tasted like. */
    val elsewhere: List<Set<TasteFeedback>> = emptyList(),
)

enum class FindingLevel { GOOD, INFO, WARNING }

data class Finding(val level: FindingLevel, val title: String, val detail: String)

data class Suggestion(
    val key: String,
    val title: String,
    val detail: String,
    val priority: Int,
    /** What in the brew data triggered this suggestion (empty = general advice). */
    val evidence: List<String>,
    val grindTarget: Double?,
    /** Water temperature to brew with next time. */
    val waterTemp: Double? = null,
)

data class PourResult(
    val number: Int,
    val stepIndex: Int,
    val step: RecipeStep,
    val target: Double,
    val actualStart: Double? = null,
    val actualEnd: Double? = null,
    val reached: Double? = null,
    val averageFlow: Double? = null,
) {
    val startDelta: Double? get() = actualStart?.let { it - step.time }
    val weightDelta: Double? get() = reached?.let { it - target }
    val detected: Boolean get() = actualStart != null
}

data class BrewMetrics(
    val timeDelta: Double,
    val timeTolerance: Double,
    val drawdown: Double?,
    val expectedDrawdown: Double?,
    val averageFlow: Double?,
    val peakFlow: Double?,
    val bloomRatio: Double?,
    val bloomDuration: Double?,
    val ratio: Double,
)

enum class ExtractionLean(val title: String) {
    UNDER("Leaning under-extracted"),
    BALANCED("Balanced extraction"),
    OVER("Leaning over-extracted"),
    UNEVEN("Uneven extraction"),
    UNKNOWN("Mixed signals"),
}

data class BrewAnalysis(
    val pours: List<PourResult>,
    val metrics: BrewMetrics,
    val findings: List<Finding>,
    val suggestions: List<Suggestion>,
    val lean: ExtractionLean,
    val headline: String,
    /** Grind to use next time (pre-filled in the brew setup for this bean and grinder). */
    val suggestedGrind: Double?,
)

object BrewAnalyzer {

    // MARK: - Pour detection

    data class Segment(val start: Double, val end: Double, val startWeight: Double, val endWeight: Double) {
        val duration: Double get() = max(end - start, 0.1)
        val poured: Double get() = endWeight - startWeight
    }

    /** Smoothed flow (g/s) for each sample using a ~1 s backward window (used for analysis). */
    fun flows(samples: List<WeightSample>): List<Double> {
        val result = ArrayList<Double>(samples.size)
        var j = 0
        for (i in samples.indices) {
            while (j < i && samples[i].t - samples[j].t > 1.0) j++
            val dt = samples[i].t - samples[j].t
            result.add(if (dt > 0.3) (samples[i].w - samples[j].w) / dt else 0.0)
        }
        return result
    }

    /** Flow (g/s) centred on each sample (±half the window). Lines up with the weight curve, so used for charts. */
    fun centeredFlows(samples: List<WeightSample>, window: Double = 1.0): List<Double> {
        if (samples.size <= 1) return List(samples.size) { 0.0 }
        val half = window / 2
        val result = DoubleArray(samples.size)
        var lo = 0
        var hi = 0
        for (i in samples.indices) {
            val t = samples[i].t
            while (lo < i && samples[lo].t < t - half) lo++
            if (hi < i) hi = i
            while (hi + 1 < samples.size && samples[hi + 1].t <= t + half) hi++
            val dt = samples[hi].t - samples[lo].t
            result[i] = if (dt >= 0.3) (samples[hi].w - samples[lo].w) / dt else 0.0
        }
        return result.toList()
    }

    /** Splits the weight curve into pour segments (periods where weight rises). */
    fun detectSegments(samples: List<WeightSample>): List<Segment> {
        if (samples.size <= 5) return emptyList()
        val flow = flows(samples)
        val raw = mutableListOf<Pair<Int, Int>>()
        var inPour = false
        var startIndex = 0
        var lowSince: Int? = null

        for (i in samples.indices) {
            if (!inPour) {
                if (flow[i] > 1.0) {
                    inPour = true
                    lowSince = null
                    // Walk back to where the weight actually started rising.
                    var k = i
                    val windowStart = samples.indexOfLast { it.t <= samples[i].t - 1.0 }.let { if (it < 0) 0 else it }
                    val base = samples[windowStart].w
                    while (k > windowStart && samples[k - 1].w > base + 0.3) k--
                    startIndex = max(k - 1, 0)
                }
            } else if (flow[i] < 0.4) {
                val low = lowSince ?: i
                lowSince = low
                if (samples[i].t - samples[low].t >= 0.8) {
                    raw.add(startIndex to i)
                    inPour = false
                    lowSince = null
                }
            } else {
                lowSince = null
            }
        }
        if (inPour) raw.add(startIndex to samples.size - 1)

        val segments = raw.map { (from, to) ->
            var peak = Double.NEGATIVE_INFINITY
            for (index in from..to) peak = max(peak, samples[index].w)
            var endIndex = to
            for (index in from..to) {
                if (samples[index].w >= peak - 0.3) {
                    endIndex = index
                    break
                }
            }
            Segment(samples[from].t, samples[endIndex].t, samples[from].w, peak)
        }

        // Merge segments separated by tiny pauses.
        val merged = mutableListOf<Segment>()
        for (segment in segments) {
            val last = merged.lastOrNull()
            if (last != null && segment.start - last.end < 1.5) {
                merged[merged.size - 1] = last.copy(end = segment.end, endWeight = max(last.endWeight, segment.endWeight))
            } else {
                merged.add(segment)
            }
        }
        return merged.filter { it.poured >= 2 }
    }

    /** Splits continuous pours that run through an intermediate target (e.g. pouring 0:45→1:45 without pausing). */
    fun splitAtTargets(segments: List<Segment>, samples: List<WeightSample>, recipe: Recipe): List<Segment> {
        val pours = recipe.pourSteps
        if (pours.size <= 1) return segments
        val result = mutableListOf<Segment>()
        for (segment in segments) {
            var current = segment
            for (offset in 0 until pours.size - 1) {
                val target = pours[offset].target ?: continue
                val nextTime = pours[offset + 1].time
                if (current.startWeight >= target - 5 || current.endWeight <= target + 5) continue
                if (nextTime <= current.start - 10 || nextTime >= current.end + 10) continue
                val crossing = samples.firstOrNull { it.t >= current.start && it.w >= target } ?: continue
                result.add(Segment(current.start, crossing.t, current.startWeight, crossing.w))
                current = Segment(crossing.t, current.end, crossing.w, current.endWeight)
            }
            result.add(current)
        }
        return result.filter { it.poured >= 2 }
    }

    fun matchPours(recipe: Recipe, segments: List<Segment>): List<PourResult> {
        val pourIndices = recipe.steps.indices.filter { recipe.steps[it].kind.isPour && recipe.steps[it].target != null }
        val assigned = mutableMapOf<Int, MutableList<Segment>>()
        var minPosition = 0
        for (segment in segments) {
            if (minPosition >= pourIndices.size) break
            var best = minPosition
            var bestDistance = Double.POSITIVE_INFINITY
            for (position in minPosition until pourIndices.size) {
                val distance = abs(segment.start - recipe.steps[pourIndices[position]].time)
                if (distance < bestDistance) {
                    bestDistance = distance
                    best = position
                }
            }
            assigned.getOrPut(pourIndices[best]) { mutableListOf() }.add(segment)
            minPosition = best
        }

        var pourCounter = 0
        return pourIndices.map { index ->
            val step = recipe.steps[index]
            val number = if (step.kind == StepKind.BLOOM) 0 else ++pourCounter
            val base = PourResult(number, index, step, step.target ?: 0.0)
            val segs = assigned[index]
            if (segs.isNullOrEmpty()) {
                base
            } else {
                val first = segs.first()
                val last = segs.last()
                val pouredTime = segs.sumOf { it.duration }
                base.copy(
                    actualStart = first.start,
                    actualEnd = last.end,
                    reached = last.endWeight,
                    averageFlow = (last.endWeight - first.startWeight) / max(pouredTime, 0.5),
                )
            }
        }
    }

    // MARK: - Main analysis

    fun analyze(input: AnalysisInput): BrewAnalysis {
        if (input.recipe.isEspresso) return EspressoAnalyzer.analyze(input)
        val recipe = input.recipe
        val samples = input.samples
        val hasCurve = input.usedScale && samples.size > 10

        var segments: List<Segment> = emptyList()
        var pours: List<PourResult> = emptyList()
        if (hasCurve) {
            segments = splitAtTargets(detectSegments(samples), samples, recipe)
            pours = matchPours(recipe, segments)
        }

        // Metrics
        val tolerance = max(15.0, recipe.targetTime * 0.08)
        val timeDelta = input.totalTime - recipe.targetTime
        val ratio = if (input.dose > 0) input.finalWeight / input.dose else 0.0

        val totalPoured = segments.sumOf { it.poured }
        val totalPourTime = segments.sumOf { it.duration }
        val averageFlow: Double? = if (totalPourTime > 2) totalPoured / totalPourTime else null
        val peakFlow: Double? = if (hasCurve) flows(samples).maxOrNull() else null

        val valveRecipe = recipe.steps.any { it.kind == StepKind.OPEN_VALVE || it.valve == ValveState.CLOSED }
        var drawdown: Double? = null
        var expectedDrawdown: Double? = null
        var drawdownMissing = false
        val lastSegment = segments.lastOrNull()
        if (valveRecipe) {
            val open = recipe.steps.lastOrNull { it.kind == StepKind.OPEN_VALVE }
            if (open != null) {
                drawdown = input.totalTime - open.time
                expectedDrawdown = recipe.targetTime - open.time
            }
        } else if (lastSegment != null && input.totalTime - lastSegment.end < 5) {
            drawdownMissing = true
        } else if (lastSegment != null) {
            drawdown = input.totalTime - lastSegment.end
            val planned = recipe.pourSteps
            val last = planned.lastOrNull()
            val lastTarget = last?.target
            if (last != null && lastTarget != null) {
                val previousTarget = if (planned.size > 1) planned[planned.size - 2].target ?: 0.0 else 0.0
                val idealFlow = max((recipe.flowMin + recipe.flowMax) / 2, 1.0)
                expectedDrawdown = max(recipe.targetTime - (last.time + (lastTarget - previousTarget) / idealFlow), 20.0)
            }
        }

        val bloomStep = recipe.steps.firstOrNull { it.kind == StepKind.BLOOM }
        var bloomRatio: Double? = null
        var bloomDuration: Double? = null
        val plannedBloom = bloomStep?.target
        if (plannedBloom != null && input.dose > 0) {
            val actual = pours.firstOrNull()?.reached ?: plannedBloom
            bloomRatio = actual / input.dose
            if (pours.size > 1) {
                bloomDuration = pours[1].actualStart ?: pours[1].step.time
            } else if (recipe.pourSteps.size > 1) {
                bloomDuration = recipe.pourSteps[1].time
            }
        }

        val metrics = BrewMetrics(timeDelta, tolerance, drawdown, expectedDrawdown, averageFlow, peakFlow, bloomRatio, bloomDuration, ratio)
        val drawdownValue = drawdown
        val expectedDrawdownValue = expectedDrawdown
        val bloomRatioValue = bloomRatio
        val bloomDurationValue = bloomDuration

        val timeLong = !drawdownMissing && timeDelta > tolerance
        val timeShort = !drawdownMissing && timeDelta < -tolerance
        val timeVeryOff = !drawdownMissing && abs(timeDelta) > tolerance * 2
        val drawdownSlow = drawdownValue != null && expectedDrawdownValue != null && drawdownValue > expectedDrawdownValue + 25
        val drawdownFast = drawdownValue != null && expectedDrawdownValue != null && drawdownValue < expectedDrawdownValue - 25
        val flowFast = averageFlow?.let { it > recipe.flowMax * 1.15 } ?: false
        val flowSlow = averageFlow?.let { it < recipe.flowMin * 0.85 } ?: false
        val roastIndex = input.roastLevel?.index
        val tempLow = input.waterTemp > 0 &&
            (input.waterTemp < recipe.temperature - 2.5 || ((roastIndex ?: 2) <= 1 && input.waterTemp < 92))
        val tempHigh = input.waterTemp > 0 &&
            (input.waterTemp > recipe.temperature + 2.5 || ((roastIndex ?: 0) >= 3 && input.waterTemp > 93))
        val ratioLow = ratio > 0 && ratio < recipe.ratio - 0.7
        val ratioHigh = ratio > 0 && ratio > recipe.ratio + 0.7
        val bloomSmall = bloomRatioValue?.let { it < 1.8 } ?: false
        val bloomShort = bloomDurationValue?.let { it < 25 } ?: false
        val tooFresh = input.daysOffRoast?.let { it < 4 } ?: false
        val stale = input.daysOffRoast?.let { it > 45 } ?: false
        val filterSlowish = input.filterFlow == FilterFlow.SLOW || input.filterFlow == FilterFlow.MEDIUM
        val filterFast = input.filterFlow == FilterFlow.FAST

        val findings = buildFindings(
            input, recipe, pours, tolerance, timeDelta, timeLong, drawdownMissing, drawdownValue, expectedDrawdownValue,
            drawdownSlow, drawdownFast, bloomRatioValue, bloomSmall, bloomDurationValue, bloomShort, averageFlow, flowFast,
            flowSlow, ratio, roastIndex, tooFresh, stale,
        )

        var overScore = 0.0
        var underScore = 0.0
        if (timeLong) overScore += 1
        if (timeShort) underScore += 1
        if (drawdownSlow) overScore += 0.5
        if (drawdownFast) underScore += 0.5
        if (tempHigh) overScore += 0.5
        if (tempLow) underScore += 0.5
        if (ratioHigh) overScore += 0.5
        if (ratioLow) underScore += 0.5
        if (bloomSmall || bloomShort) underScore += 0.3
        if (flowFast) overScore += 0.3

        var lean = when {
            overScore - underScore >= 1 -> ExtractionLean.OVER
            underScore - overScore >= 1 -> ExtractionLean.UNDER
            overScore < 0.5 && underScore < 0.5 -> ExtractionLean.BALANCED
            else -> ExtractionLean.UNKNOWN
        }

        val feedback = input.feedback
        val taste = input.tasteSignals()
        val unevenTaste = taste.getValue("uneven") >= 0.5
        if (unevenTaste) lean = ExtractionLean.UNEVEN

        // Suggestions: every number as a signal, 0.5 where it starts to stand out (Shared/advice.json has the weights)
        val starts = pours.filter { it.step.time > 0 }.mapNotNull { it.startDelta }
        val offPlan = if (starts.isEmpty()) 0.0 else starts.sumOf { abs(it) } / starts.size
        val roast = roastIndex ?: 2
        val light = if (roast == 0) 1.0 else if (roast == 1) 0.7 else 0.0
        val dark = if (roast == 4) 1.0 else if (roast == 3) 0.7 else 0.0
        val temp = input.waterTemp
        val targetRatio = recipe.ratio
        val drawdownDelta = if (drawdownValue != null && expectedDrawdownValue != null) drawdownValue - expectedDrawdownValue else 0.0
        val flow = averageFlow ?: 0.0
        val better = input.betterBefore()
        val signals = taste + input.learnedSignals() + mapOf(
            "timeShort" to if (drawdownMissing) 0.0 else ramp(-timeDelta, tolerance * 0.5, tolerance * 1.5),
            "timeLong" to if (drawdownMissing) 0.0 else ramp(timeDelta, tolerance * 0.5, tolerance * 1.5),
            "drawdownFast" to ramp(-drawdownDelta, 10.0, 40.0),
            "drawdownSlow" to ramp(drawdownDelta, 10.0, 40.0),
            "flowFast" to ramp(flow / recipe.flowMax, 1.0, 1.3),
            "flowSlow" to if (averageFlow != null) ramp(1 - flow / recipe.flowMin, 0.0, 0.3) else 0.0,
            "pourTiming" to ramp(offPlan, 3.0, 11.0),
            "bloomPoor" to max(bloomRatioValue?.let { ramp(2.1 - it, 0.0, 0.6) } ?: 0.0, bloomDurationValue?.let { ramp(30 - it, 0.0, 10.0) } ?: 0.0),
            "tempLow" to if (temp > 0) max(ramp(recipe.temperature - temp, 1.0, 4.0), if (roast <= 1) ramp(94 - temp, 0.0, 4.0) else 0.0) else 0.0,
            "tempHigh" to if (temp > 0) max(ramp(temp - recipe.temperature, 1.0, 4.0), if (roast >= 3) ramp(temp, 91.0, 95.0) else 0.0) else 0.0,
            "hotWater" to if (temp > 0) ramp(temp, 97.0, 99.0) else 1.0,
            "coolWater" to if (temp > 0) ramp(90 - temp, 0.0, 4.0) else 1.0,
            "ratioLow" to if (ratio > 0) ramp(targetRatio - ratio, 0.2, 1.2) else 0.0,
            "ratioHigh" to if (ratio > 0) ramp(ratio - targetRatio, 0.2, 1.2) else 0.0,
            "yieldLow" to (input.extraction?.let { ramp(19 - it, 0.0, 2.0) } ?: 0.0),
            "yieldHigh" to (input.extraction?.let { ramp(it - 21, 0.0, 2.0) } ?: 0.0),
            "strengthLow" to (input.tds?.let { ramp(1.25 - it, 0.0, 0.2) } ?: 0.0),
            "strengthHigh" to (input.tds?.let { ramp(it - 1.4, 0.0, 0.2) } ?: 0.0),
            "light" to light, "dark" to dark,
            "natural" to (input.process == ProcessMethod.NATURAL || input.process == ProcessMethod.ANAEROBIC).signal(),
            "fresh" to (input.daysOffRoast?.let { ramp(6.0 - it, 0.0, 4.0) } ?: 0.0),
            "stale" to (input.daysOffRoast?.let { ramp(it.toDouble(), 30.0, 60.0) } ?: 0.0),
            "filterFast" to filterFast.signal(),
            "filterSlow" to if (input.filterFlow == FilterFlow.SLOW) 1.0 else if (input.filterFlow == FilterFlow.MEDIUM) 0.5 else 0.0,
            "paperForDark" to (input.filterIdealRoast == RoastLevel.DARK).signal(),
            "paperForLight" to (input.filterIdealRoast == RoastLevel.LIGHT).signal(),
            "waterLogged" to input.waterLogged.signal(),
            "fourSix" to recipe.id.startsWith("kasuya-46").signal(),
            "immersion" to recipe.steps.any { it.valve == ValveState.CLOSED }.signal(),
            "betterBefore" to (better?.second ?: 0.0),
        )

        val drawdownText = if (drawdownValue != null && expectedDrawdownValue != null) {
            "Drawdown ${drawdownValue.mmss()}, about ${expectedDrawdownValue.mmss()} expected"
        } else null
        val took = "Brew took ${input.totalTime.mmss()}, ${abs(timeDelta).toInt()} s ${if (timeDelta > 0) "longer" else "faster"} than planned"
        val pourRate = "Average pour rate ${fmt1(flow)} g/s"
        val reasons = input.commonReasons() + mapOf(
            "timeShort" to took, "timeLong" to took, "drawdownFast" to drawdownText, "drawdownSlow" to drawdownText,
            "flowFast" to pourRate, "flowSlow" to pourRate,
            "pourTiming" to "Pours started ${roundHalfAway(offPlan).toInt()} s off the plan on average",
            "bloomPoor" to if (bloomSmall || !bloomShort) "Bloom was ${fmt1(bloomRatioValue ?: 0.0)}× dose" else "Bloom lasted ${(bloomDurationValue ?: 0.0).toInt()} s",
            "tempLow" to "Water was ${temp.toInt()} °C", "tempHigh" to "Water was ${temp.toInt()} °C",
            "ratioLow" to "Brewed at 1:${fmt1(ratio)}", "ratioHigh" to "Brewed at 1:${fmt1(ratio)}",
            "filterFast" to "${input.filterName} drains fast",
        )

        fun words(tip: String): TipWords? = when (tip) {
            "grind-finer" -> input.grindWords(coarser = false, if (timeVeryOff) 2.0 else 1.0, "Finer coffee gives more away and slows the water: sweeter, less sour.")
            "grind-coarser" -> input.grindWords(coarser = true, if (timeVeryOff) 2.0 else 1.0, "Coarser coffee gives less away and drains faster: less bitter, less harsh.")
            "temp-up" -> {
                val target = truncate(min(max(temp + 3, if (light > 0 && temp < 92) 94.0 else 0.0), 100.0))
                TipWords("Use hotter water: ${target.toInt()} °C", "Heat dissolves more sweetness and aroma, without changing the flow.", waterTemp = target)
            }
            "temp-down" -> {
                val target = truncate(max(min(temp - 3, if (dark > 0 && temp > 93) 90.0 else 100.0), 80.0))
                TipWords("Use cooler water: ${target.toInt()} °C", if (dark > 0) "Dark roasts dissolve easily and turn harsh when the water is too hot."
                    else "Cooler water leaves more of the bitter part behind.", waterTemp = target)
            }
            "evenness" -> TipWords("Even out the extraction", when {
                unevenTaste -> "Sour and bitter together: water rushes past some of the coffee and stays too long in the rest. Pour gently in the centre, and swirl after the bloom and the last pour so the bed is flat."
                timeLong -> "Slow but still sour: the water found a channel or the paper clogged, so a finer grind won't help. Pour gently in the centre and swirl so the bed is flat."
                else -> "Quick but still bitter: usually a channel, or water too hot for this roast. Pour gently in the centre."
            })
            "drawdown" -> TipWords("Speed up the drawdown", "Swirl gently instead of stirring at the end, and stay off the paper walls." +
                if (filterSlowish) " A faster paper (CAFEC Abaca+, T-92, Hario tabbed or Sibarist FAST) helps too." else "")
            "fines" -> TipWords("Reduce fines", "Coffee dust clogs the paper and over-extracts. Go a little coarser, or sift the dust out.")
            "bloom" -> TipWords("Bloom longer and bigger", "Use 2–3× the dose in water for 40–45 s, and swirl so nothing stays dry.")
            "ratio-more" -> TipWords("Use all of the water", "You stopped short of ${recipe.water.toInt()} g. Less water makes the cup stronger and extracts less.")
            "ratio-less" -> TipWords("Stop at ${recipe.water.toInt()} g", "More water than planned dilutes the cup and keeps pulling out the late, bitter part.")
            "dose-up" -> TipWords("Use a bit more coffee", "Strength is mostly the ratio. Try 1 g more (about 1:${fmt1(max(targetRatio - 1, 12.0))}) with the same water.")
            "ratio-longer" -> TipWords("Use a longer ratio", "Try about 1:${fmt1(targetRatio + 1)}: the same coffee with more water, or 1 g less coffee.")
            "steep-longer" -> TipWords("Steep longer", "Open the valve 20–30 s later: stronger, and more extracted.")
            "steep-shorter" -> TipWords("Steep shorter", "Open the valve 20–30 s earlier: lighter, and less bitter.")
            "46-sweet" -> TipWords("Shift the 4:6 balance toward sweetness", "The first 40 % set the balance. Make the first pour smaller and the second larger (e.g. 50 g, then 70 g).")
            "46-more" -> TipWords("Split the last 60 % into more pours", "In 4:6 the number of pours after the first two sets the strength. One more makes it stronger.")
            "46-fewer" -> TipWords("Use fewer pours for the last 60 %", "In 4:6 two larger pours instead of three give a lighter cup.")
            "agitation-up" -> TipWords("Add a little agitation", "Pour a bit faster, or swirl gently after the bloom and the last pour.")
            "gentle" -> TipWords("Pour more gently", "Lower the kettle and keep a thin, steady stream. Hard pours stir up the bed and pull out bitter, drying compounds.")
            "walls" -> TipWords("Pour in the centre and flatten the bed", "Water poured onto the paper runs past the coffee. Finish with a gentle swirl.")
            "rinse" -> TipWords("Rinse the paper well", "Plenty of hot water takes the paper taste away and heats the brewer.")
            "timing" -> TipWords("Stay closer to the pour times", "Early or late pours change the contact time, so cups differ even at the same grind. Let the sounds call out the next pour.")
            "filter-slower" -> TipWords("Try a slower paper", "CAFEC T-90 or the Hario standard paper keep the water in contact longer.")
            "paper-dark" -> TipWords("Use a dark-roast paper", "CAFEC T-83 (or T-90) gives dark roasts more body and less harshness.")
            "paper-light" -> TipWords("Use a light-roast paper", "${input.filterName} is made for dark roasts. CAFEC T-92 or T-90 gets more out of light ones.")
            "fresh" -> TipWords("Use fresher beans", "Aroma and sweetness fade with time, so cups turn flat and bitterness stands out.")
            "rest" -> TipWords("Let the beans rest", "Fresh beans release gas that pushes the water away. Give them a few more days.")
            "water" -> TipWords("Check your water", "Very soft water tastes flat or sour, very hard water dulls the acidity. Aim for about 50–100 ppm hardness.")
            "clean" -> TipWords("Clean grinder and brewer", "Old coffee oils taste bitter and dry, whatever the bean.")
            "clarity" -> clarityAdvice(recipe, input)?.let { TipWords(it.first, it.second) }
            "history" -> better?.let { input.historyWords(it.first, "brew") }
            else -> null
        }

        val perfect = TasteFeedback.PERFECT in feedback
        val sorted = if (perfect) listOf(input.repeatTip("brew"))
        else suggestions(AdviceNet.rank(espresso = false, signals), signals, reasons, better?.first, ::words)
        val suggestedGrind = if (perfect) input.grinder?.currentValue else nextGrind(sorted)
        val sour = taste.getValue("sour") >= 0.5
        val bitter = taste.getValue("bitter") >= 0.5

        val headline = when {
            taste.getValue("quiet") > 0 -> "Tap what you tasted, then the tips get more exact."
            taste.getValue("untasted") > 0 -> when (lean) {
                ExtractionLean.BALANCED -> "Everything went to plan. Now taste it and tell BrewCurve how it was."
                ExtractionLean.OVER -> "The data leans over-extracted: watch for bitterness."
                ExtractionLean.UNDER -> "The data leans under-extracted: watch for sourness."
                else -> "Taste it and tell BrewCurve how it was to get tailored tips."
            }
            perfect -> "Nailed it. These settings are your reference for this coffee."
            lean == ExtractionLean.UNEVEN -> "Sour and bitter at the same time points to uneven extraction."
            sour && lean == ExtractionLean.UNDER -> "Under-extracted: the brew data agrees with the sourness."
            bitter && lean == ExtractionLean.OVER -> "Over-extracted: the brew data agrees with the bitterness."
            sour || bitter -> "Here's what to change next time, most impactful first."
            else -> "A few tweaks for next time."
        }

        return BrewAnalysis(
            pours = pours,
            metrics = metrics,
            findings = findings.sortedByDescending { it.level.ordinal },
            suggestions = sorted,
            lean = lean,
            headline = headline,
            suggestedGrind = suggestedGrind,
        )
    }

    private fun buildFindings(
        input: AnalysisInput, recipe: Recipe, pours: List<PourResult>, tolerance: Double, timeDelta: Double,
        timeLong: Boolean, drawdownMissing: Boolean, drawdown: Double?, expectedDrawdown: Double?,
        drawdownSlow: Boolean, drawdownFast: Boolean, bloomRatio: Double?, bloomSmall: Boolean,
        bloomDuration: Double?, bloomShort: Boolean, averageFlow: Double?, flowFast: Boolean, flowSlow: Boolean,
        ratio: Double, roastIndex: Int?, tooFresh: Boolean, stale: Boolean,
    ): List<Finding> {
        val findings = mutableListOf<Finding>()
        val planned = "${input.totalTime.mmss()} vs ${recipe.targetTime.mmss()} planned."

        when {
            drawdownMissing -> findings += Finding(FindingLevel.INFO, "Drawdown not recorded",
                "Finish was tapped right after the last pour. Tap Finish when the bed is dry so total time and drawdown can be analysed.")
            abs(timeDelta) <= tolerance -> findings += Finding(FindingLevel.GOOD, "Brew time on target", planned)
            else -> findings += Finding(FindingLevel.WARNING,
                if (timeLong) "Brew ran long (+${timeDelta.toInt()} s)" else "Brew finished fast (−${(-timeDelta).toInt()} s)",
                "$planned Contact time is one of the biggest extraction levers.")
        }

        if (drawdown != null && expectedDrawdown != null) {
            if (drawdownSlow) {
                findings += Finding(FindingLevel.WARNING, "Slow drawdown",
                    "${drawdown.mmss()} after the last pour (expected about ${expectedDrawdown.mmss()}). " +
                        "Usually caused by a fine grind, lots of fines, a slow paper or too much agitation at the end.")
            } else if (drawdownFast) {
                findings += Finding(FindingLevel.INFO, "Fast drawdown",
                    "${drawdown.mmss()} after the last pour (expected about ${expectedDrawdown.mmss()}). " +
                        "The water passed through quickly, so there was less contact time.")
            }
        }

        if (bloomRatio != null) {
            findings += if (bloomSmall) {
                Finding(FindingLevel.WARNING, "Small bloom (${fmt1(bloomRatio)}× dose)",
                    "Aim for 2–3× the coffee weight so that all grounds are wet and degas evenly.")
            } else {
                Finding(FindingLevel.GOOD, "Bloom ${fmt1(bloomRatio)}× dose", "Enough water to saturate the bed.")
            }
        }
        if (bloomDuration != null && bloomShort) {
            findings += Finding(FindingLevel.INFO, "Short bloom (${bloomDuration.toInt()} s)",
                "30–45 s gives CO₂ time to escape so water can extract evenly.")
        }

        for (pour in pours) {
            val label = if (pour.step.kind == StepKind.BLOOM) "Bloom" else "Pour ${pour.number}"
            if (!pour.detected) {
                findings += Finding(FindingLevel.INFO, "$label not detected", "No clear pour around ${pour.step.time.mmss()}.")
                continue
            }
            val startDelta = pour.startDelta
            if (startDelta != null && abs(startDelta) > 5 && pour.step.time > 0) {
                findings += Finding(FindingLevel.INFO,
                    "$label started ${roundHalfAway(abs(startDelta)).toInt()} s ${if (startDelta > 0) "late" else "early"}",
                    "Planned at ${pour.step.time.mmss()}, started at ${(pour.actualStart ?: 0.0).mmss()}.")
            }
            val weightDelta = pour.weightDelta
            if (weightDelta != null) {
                val weightTolerance = max(3.0, pour.target * 0.04)
                val reached = roundHalfAway(pour.reached ?: 0.0).toInt()
                if (weightDelta > weightTolerance) {
                    findings += Finding(FindingLevel.WARNING, "$label overpoured by ${roundHalfAway(weightDelta).toInt()} g",
                        "Reached $reached g, target ${pour.target.toInt()} g. Try a bigger ping buffer in Settings.")
                } else if (weightDelta < -weightTolerance) {
                    findings += Finding(FindingLevel.INFO, "$label underpoured by ${roundHalfAway(abs(weightDelta)).toInt()} g",
                        "Reached $reached g, target ${pour.target.toInt()} g.")
                }
            }
        }

        if (averageFlow != null) {
            val range = "${recipe.flowMin.toInt()}–${recipe.flowMax.toInt()} g/s"
            findings += when {
                flowFast -> Finding(FindingLevel.WARNING, "Fast pours (${fmt1(averageFlow)} g/s)",
                    "The recipe suggests $range. Fast, high pours add agitation and can dig channels.")
                flowSlow -> Finding(FindingLevel.INFO, "Slow pours (${fmt1(averageFlow)} g/s)",
                    "The recipe suggests $range. Very gentle pours add little agitation and the slurry cools down.")
                else -> Finding(FindingLevel.GOOD, "Pour rate on point (${fmt1(averageFlow)} g/s)", "Within the recipe's $range.")
            }
        }

        if (input.usedScale) {
            val delta = input.finalWeight - recipe.water
            findings += if (abs(delta) > max(4.0, recipe.water * 0.02)) {
                Finding(FindingLevel.WARNING, "Total water ${if (delta > 0) "over" else "under"} by ${roundHalfAway(abs(delta)).toInt()} g",
                    "Brewed at 1:${fmt1(ratio)} instead of ${recipe.ratioText}. More water = weaker but more extracted. Less water = stronger.")
            } else {
                Finding(FindingLevel.GOOD, "Ratio 1:${fmt1(ratio)}", "Right on the recipe's ${recipe.ratioText}.")
            }
        }

        if (input.waterTemp > 0) {
            val temp = input.waterTemp.toInt()
            when {
                roastIndex != null && roastIndex <= 1 && input.waterTemp < 92 -> findings += Finding(FindingLevel.WARNING,
                    "Cool water for a light roast", "Light roasts are dense and extract best at 93–100 °C. You used $temp °C.")
                roastIndex != null && roastIndex >= 3 && input.waterTemp > 93 -> findings += Finding(FindingLevel.WARNING,
                    "Hot water for a dark roast", "Dark roasts extract easily. 83–90 °C keeps bitterness down. You used $temp °C.")
                abs(input.waterTemp - recipe.temperature) > 2.5 -> findings += Finding(FindingLevel.INFO,
                    "Water $temp °C (recipe ${recipe.temperature.toInt()} °C)", "Hotter water extracts more. Cooler water extracts less.")
            }
        }

        val days = input.daysOffRoast
        if (days != null) {
            if (tooFresh) {
                findings += Finding(FindingLevel.INFO, "Very fresh beans ($days days)",
                    "Trapped CO₂ pushes water away and causes uneven extraction. Light roasts often peak 7–21 days after roasting.")
            } else if (stale) {
                findings += Finding(FindingLevel.INFO, "Beans are $days days off roast",
                    "Aromatics fade over time, so cups get flatter and more papery.")
            }
        }

        val ideal = input.filterIdealRoast
        if (ideal != null && roastIndex != null) {
            if (ideal == RoastLevel.DARK && roastIndex <= 1) {
                findings += Finding(FindingLevel.INFO, "Dark-roast paper with a light roast",
                    "${input.filterName} is tuned for dark roasts at about 83 °C. With light roasts, a T-92 or T-90 usually extracts better.")
            } else if (ideal == RoastLevel.LIGHT && roastIndex >= 3) {
                findings += Finding(FindingLevel.INFO, "Light-roast paper with a dark roast",
                    "${input.filterName} is tuned for light roasts. A T-83 or T-90 brings more body and less harshness to darker roasts.")
            }
        }

        if (input.grinder == null) {
            findings += Finding(FindingLevel.INFO, "No grinder selected",
                "Add your grinder in Gear and log the setting so suggestions can say exactly how many clicks to change.")
        } else if (input.grinder.currentValue == null) {
            findings += Finding(FindingLevel.INFO, "Grind setting not logged",
                "Log the grind setting so suggestions can give you an exact number.")
        }
        return findings
    }

    fun bracketed(coarser: Boolean, current: Double, grinder: GrinderContext, history: List<PastBrew>): Double? {
        val spec = grinder.spec
        fun isCoarser(a: Double, than: Double) = if (spec.finerIsLower) a > than else a < than
        val candidates = history.mapNotNull { past ->
            val value = past.grindValue
            when {
                value == null || value == current -> null
                coarser -> if (isCoarser(value, current) &&
                    (TasteFeedback.SOUR in past.feedback || TasteFeedback.WEAK in past.feedback)) value else null
                else -> if (!isCoarser(value, current) &&
                    (TasteFeedback.BITTER in past.feedback || TasteFeedback.ASTRINGENT in past.feedback)) value else null
            }
        }
        val nearest = candidates.minByOrNull { abs(it - current) } ?: return null
        val mid = roundHalfAway((current + nearest) / 2 / spec.step) * spec.step
        return if (mid == current || mid == nearest) null else mid
    }

    fun clarityAdvice(recipe: Recipe, input: AnalysisInput): Pair<String, String>? {
        val alternative = RecipeFilter.clearerAlternative(recipe, input.alternatives)
        val paper = if (input.filterFlow == FilterFlow.FAST) null
        else "A fast paper like CAFEC T-92 or Abaca+ brings out brighter, more defined flavours."
        if (alternative == null) return paper?.let { "Try a faster paper" to it }
        val by = if (alternative.author.isEmpty()) "" else " by ${alternative.author}"
        val detail = "${alternative.name}$by is cleaner and brighter than ${recipe.name}." + (paper?.let { " $it" } ?: "")
        return "Try ${alternative.name} for more clarity" to detail
    }
}
