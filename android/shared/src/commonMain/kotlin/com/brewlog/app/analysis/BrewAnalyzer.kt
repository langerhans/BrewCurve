package com.brewlog.app.analysis

import com.brewlog.app.domain.BeanAge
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
import com.brewlog.app.domain.mmss
import com.brewlog.app.domain.num1
import com.brewlog.app.domain.roundHalfAway
import com.brewlog.app.domain.tr
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.truncate

// Rule-based (no AI) brew analysis. 1:1 port of BrewAnalyzer.swift: keep thresholds identical. The texts are in Shared/lang,
// the order of the tips comes from Shared/advice.json (AdviceNet.kt); scripts/advice-cases.json holds brews all platforms have to agree on.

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

/** The finding at [path] in Shared/lang. */
internal fun finding(level: FindingLevel, path: String, vararg args: Pair<String, Any>) =
    Finding(level, tr("$path.title", *args), tr("$path.detail", *args))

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

enum class ExtractionLean {
    UNDER, BALANCED, OVER, UNEVEN, UNKNOWN;

    /** Its name in Shared/lang. */
    internal val key: String get() = name.lowercase()
    val title: String get() = tr("lean.$key")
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
        val filterSlowish = input.filterFlow == FilterFlow.SLOW || input.filterFlow == FilterFlow.MEDIUM
        val filterFast = input.filterFlow == FilterFlow.FAST

        val findings = buildFindings(
            input, recipe, pours, tolerance, timeDelta, timeLong, drawdownMissing, drawdownValue, expectedDrawdownValue,
            drawdownSlow, drawdownFast, bloomRatioValue, bloomSmall, bloomDurationValue, bloomShort, averageFlow, flowFast,
            flowSlow, ratio, roastIndex,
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
        val signals = taste + input.learnedSignals() + ageSignals(input.daysOffRoast) + mapOf(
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
            "filterFast" to filterFast.signal(),
            "filterSlow" to if (input.filterFlow == FilterFlow.SLOW) 1.0 else if (input.filterFlow == FilterFlow.MEDIUM) 0.5 else 0.0,
            "paperForDark" to (input.filterIdealRoast == RoastLevel.DARK).signal(),
            "paperForLight" to (input.filterIdealRoast == RoastLevel.LIGHT).signal(),
            "waterLogged" to input.waterLogged.signal(),
            "fourSix" to recipe.id.startsWith("kasuya-46").signal(),
            "immersion" to recipe.steps.any { it.valve == ValveState.CLOSED }.signal(),
            "betterBefore" to (better?.second ?: 0.0),
        )

        val drained = if (drawdownValue != null && expectedDrawdownValue != null) {
            tr("why.drawdown", "time" to drawdownValue.mmss(), "expected" to expectedDrawdownValue.mmss())
        } else null
        val took = tr(if (timeDelta > 0) "why.brew-longer" else "why.brew-faster",
            "time" to input.totalTime.mmss(), "seconds" to abs(timeDelta).toInt())
        val pourRate = tr("why.flow", "flow" to num1(flow))
        val waterTemp = tr("why.water-temp", "temp" to temp.toInt())
        val brewedAt = tr("why.ratio", "ratio" to num1(ratio))
        val reasons = input.commonReasons() + mapOf(
            "timeShort" to took, "timeLong" to took, "drawdownFast" to drained, "drawdownSlow" to drained,
            "flowFast" to pourRate, "flowSlow" to pourRate,
            "pourTiming" to tr("why.pourTiming", "seconds" to roundHalfAway(offPlan).toInt()),
            "bloomPoor" to if (bloomSmall || !bloomShort) tr("why.bloom-ratio", "ratio" to num1(bloomRatioValue ?: 0.0))
                else tr("why.bloom-time", "seconds" to (bloomDurationValue ?: 0.0).toInt()),
            "tempLow" to waterTemp, "tempHigh" to waterTemp,
            "ratioLow" to brewedAt, "ratioHigh" to brewedAt,
            "filterFast" to tr("why.filterFast", "paper" to input.filterName),
        )

        // The words are in Shared/lang. Here is only what a tip needs beyond them: its numbers, and which detail fits.
        fun words(tip: String): TipWords? {
            fun say(vararg args: Pair<String, Any>, detail: String = "detail") = tipWords("tips.$tip", *args, detail = detail)
            return when (tip) {
                "grind-finer", "grind-coarser" ->
                    input.grindWords(coarser = tip == "grind-coarser", if (timeVeryOff) 2.0 else 1.0, tr("tips.$tip.why"))
                "temp-up" -> {
                    val target = truncate(min(max(temp + 3, if (light > 0 && temp < 92) 94.0 else 0.0), 100.0))
                    say("temp" to target.toInt()).copy(waterTemp = target)
                }
                "temp-down" -> {
                    val target = truncate(max(min(temp - 3, if (dark > 0 && temp > 93) 90.0 else 100.0), 80.0))
                    say("temp" to target.toInt(), detail = if (dark > 0) "detail-dark" else "detail").copy(waterTemp = target)
                }
                "evenness" -> say(detail = if (unevenTaste) "detail-uneven" else if (timeLong) "detail-slow" else "detail")
                "drawdown" -> say(detail = if (filterSlowish) "detail-slow-paper" else "detail")
                "dose-up" -> say("ratio" to num1(max(targetRatio - 1, 12.0)))
                "ratio-longer" -> say("ratio" to num1(targetRatio + 1))
                "clarity" -> clarityAdvice(recipe, input)?.let { TipWords(it.first, it.second) }
                "history" -> better?.let { input.historyWords(it.first, "tips") }
                else -> say("water" to recipe.water.toInt(), "paper" to input.filterName)
            }
        }

        val perfect = TasteFeedback.PERFECT in feedback
        val sorted = if (perfect) listOf(input.repeatTip("tips"))
        else suggestions(AdviceNet.rank(espresso = false, signals), signals, reasons, better?.first, ::words)
        val suggestedGrind = if (perfect) input.grinder?.currentValue else nextGrind(sorted)
        val sour = taste.getValue("sour") >= 0.5
        val bitter = taste.getValue("bitter") >= 0.5

        val headline = tr("headline." + when {
            taste.getValue("quiet") > 0 -> "quiet"
            taste.getValue("untasted") > 0 -> when (lean) {
                ExtractionLean.BALANCED, ExtractionLean.OVER, ExtractionLean.UNDER -> "untasted-${lean.key}"
                else -> "untasted"
            }
            perfect -> "perfect"
            lean == ExtractionLean.UNEVEN -> "uneven"
            sour && lean == ExtractionLean.UNDER -> "sour-under"
            bitter && lean == ExtractionLean.OVER -> "bitter-over"
            sour || bitter -> "change"
            else -> "tweaks"
        })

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
        ratio: Double, roastIndex: Int?,
    ): List<Finding> {
        val findings = mutableListOf<Finding>()
        fun find(level: FindingLevel, key: String, vararg args: Pair<String, Any>) { findings += finding(level, "findings.$key", *args) }

        val times = arrayOf("time" to input.totalTime.mmss(), "planned" to recipe.targetTime.mmss(), "seconds" to abs(timeDelta).toInt())
        when {
            drawdownMissing -> find(FindingLevel.INFO, "drawdown-missing")
            abs(timeDelta) <= tolerance -> find(FindingLevel.GOOD, "time-good", *times)
            else -> find(FindingLevel.WARNING, if (timeLong) "time-long" else "time-short", *times)
        }

        if (drawdown != null && expectedDrawdown != null) {
            val drained = arrayOf("time" to drawdown.mmss(), "expected" to expectedDrawdown.mmss())
            if (drawdownSlow) find(FindingLevel.WARNING, "drawdown-slow", *drained)
            else if (drawdownFast) find(FindingLevel.INFO, "drawdown-fast", *drained)
        }

        if (bloomRatio != null) {
            find(if (bloomSmall) FindingLevel.WARNING else FindingLevel.GOOD, if (bloomSmall) "bloom-small" else "bloom-good",
                "ratio" to num1(bloomRatio))
        }
        if (bloomDuration != null && bloomShort) find(FindingLevel.INFO, "bloom-short", "seconds" to bloomDuration.toInt())

        for (pour in pours) {
            val name = if (pour.step.kind == StepKind.BLOOM) tr("findings.bloom-name") else tr("findings.pour-name", "number" to pour.number)
            if (!pour.detected) {
                find(FindingLevel.INFO, "pour-missing", "pour" to name, "time" to pour.step.time.mmss())
                continue
            }
            val startDelta = pour.startDelta
            if (startDelta != null && abs(startDelta) > 5 && pour.step.time > 0) {
                find(FindingLevel.INFO, if (startDelta > 0) "pour-late" else "pour-early", "pour" to name, "seconds" to roundHalfAway(abs(startDelta)).toInt(),
                    "planned" to pour.step.time.mmss(), "time" to (pour.actualStart ?: 0.0).mmss())
            }
            val weightDelta = pour.weightDelta
            if (weightDelta != null) {
                val weightTolerance = max(3.0, pour.target * 0.04)
                val amounts = arrayOf("pour" to name, "grams" to roundHalfAway(abs(weightDelta)).toInt(),
                    "reached" to roundHalfAway(pour.reached ?: 0.0).toInt(), "target" to pour.target.toInt())
                if (weightDelta > weightTolerance) find(FindingLevel.WARNING, "pour-over", *amounts)
                else if (weightDelta < -weightTolerance) find(FindingLevel.INFO, "pour-under", *amounts)
            }
        }

        if (averageFlow != null) {
            val rates = arrayOf("flow" to num1(averageFlow), "range" to "${recipe.flowMin.toInt()}–${recipe.flowMax.toInt()} g/s")
            when {
                flowFast -> find(FindingLevel.WARNING, "flow-fast", *rates)
                flowSlow -> find(FindingLevel.INFO, "flow-slow", *rates)
                else -> find(FindingLevel.GOOD, "flow-good", *rates)
            }
        }

        if (input.usedScale) {
            val delta = input.finalWeight - recipe.water
            val amounts = arrayOf("grams" to roundHalfAway(abs(delta)).toInt(), "ratio" to num1(ratio), "planned" to recipe.ratioText)
            if (abs(delta) > max(4.0, recipe.water * 0.02)) find(FindingLevel.WARNING, if (delta > 0) "water-over" else "water-under", *amounts)
            else find(FindingLevel.GOOD, "ratio-good", *amounts)
        }

        if (input.waterTemp > 0) {
            val temps = arrayOf("temp" to input.waterTemp.toInt(), "planned" to recipe.temperature.toInt())
            when {
                roastIndex != null && roastIndex <= 1 && input.waterTemp < 92 -> find(FindingLevel.WARNING, "temp-cool-light", *temps)
                roastIndex != null && roastIndex >= 3 && input.waterTemp > 93 -> find(FindingLevel.WARNING, "temp-hot-dark", *temps)
                abs(input.waterTemp - recipe.temperature) > 2.5 -> find(FindingLevel.INFO, "temp-off", *temps)
            }
        }

        input.daysOffRoast?.let { days ->
            val phase = BeanAge.phase(days)
            if (phase == BeanAge.Phase.RESTING) find(FindingLevel.INFO, "beans-resting", "days" to days)
            else if (phase == BeanAge.Phase.OLD) find(FindingLevel.INFO, "beans-old", "days" to days)
        }

        val ideal = input.filterIdealRoast
        if (ideal != null && roastIndex != null) {
            if (ideal == RoastLevel.DARK && roastIndex <= 1) find(FindingLevel.INFO, "paper-for-dark", "paper" to input.filterName)
            else if (ideal == RoastLevel.LIGHT && roastIndex >= 3) find(FindingLevel.INFO, "paper-for-light", "paper" to input.filterName)
        }

        if (input.grinder == null) find(FindingLevel.INFO, "no-grinder")
        else if (input.grinder.currentValue == null) find(FindingLevel.INFO, "grind-not-logged")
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
        val paper = if (input.filterFlow == FilterFlow.FAST) null else tr("tips.clarity.paper")
        if (alternative == null) return paper?.let { tr("tips.clarity.title-paper") to it }
        val (title, detail) = tipWords("tips.clarity", "recipe" to alternative.name, "author" to alternative.author, "brewed" to recipe.name,
            detail = if (alternative.author.isEmpty()) "detail" else "detail-author")
        return title to if (paper != null) "$detail $paper" else detail
    }
}
