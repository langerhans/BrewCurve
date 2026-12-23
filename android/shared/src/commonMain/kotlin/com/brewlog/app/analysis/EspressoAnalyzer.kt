package com.brewlog.app.analysis

import com.brewlog.app.domain.BeanAge
import com.brewlog.app.domain.MachineSample
import com.brewlog.app.domain.TasteFeedback
import com.brewlog.app.domain.WeightSample
import com.brewlog.app.domain.fmt1
import com.brewlog.app.domain.grams
import com.brewlog.app.domain.mmss
import com.brewlog.app.domain.roundHalfAway
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

// Port of EspressoAnalyzer.swift (rule-based, no AI): keep thresholds and texts identical. The order of the tips comes
// from Shared/advice.json (AdviceNet.kt).

object EspressoAnalyzer {
    const val TIME_TOLERANCE = 3.0
    const val RATIO_TOLERANCE = 0.2

    /** Time of the first gram in the cup. */
    fun firstDrops(samples: List<WeightSample>): Double? = samples.firstOrNull { it.w >= 1 }?.t

    data class PressureSummary(
        val peak: Double,
        /** Largest fall within 2 s while the pump was still pushing (not the ramp-down at the end). */
        val suddenDrop: Double,
        val dropTime: Double?,
        val averageTemperature: Double?,
    )

    fun pressureSummary(machine: List<MachineSample>): PressureSummary? {
        if (machine.size < 4) return null
        val peakSample = machine.reduce { a, b -> if (b.p > a.p) b else a }
        if (peakSample.p < 1) return null
        val end = machine.last().t
        val window = machine.filter { it.t >= peakSample.t && it.t <= end - 3 }
        var drop = 0.0
        var dropTime: Double? = null
        window.forEachIndexed { i, sample ->
            for (later in window.drop(i + 1)) {
                if (later.t - sample.t > 2) break
                if (sample.p - later.p > drop) {
                    drop = sample.p - later.p
                    dropTime = later.t
                }
            }
        }
        val temps = machine.mapNotNull { it.c }
        return PressureSummary(peakSample.p, drop, dropTime, if (temps.isEmpty()) null else temps.average())
    }

    fun analyze(input: AnalysisInput): BrewAnalysis {
        val recipe = input.recipe
        val feedback = input.feedback
        val hasCurve = input.usedScale && input.samples.size > 5
        val ratio = if (input.dose > 0) input.finalWeight / input.dose else 0.0
        val targetRatio = recipe.ratio
        val timeDelta = input.totalTime - recipe.targetTime
        val timeShort = timeDelta < -TIME_TOLERANCE
        val timeLong = timeDelta > TIME_TOLERANCE
        val timeVeryOff = abs(timeDelta) > 8
        val ratioLow = ratio > 0 && ratio < targetRatio - RATIO_TOLERANCE
        val ratioHigh = ratio > targetRatio + RATIO_TOLERANCE
        val drops = if (hasCurve) firstDrops(input.samples) else null
        val cupFlow = drops?.let { start -> if (input.totalTime - start > 3) input.finalWeight / (input.totalTime - start) else null }
        val pressure = pressureSummary(input.machine)
        val targetPressure = recipe.pressure ?: 9.0
        val pressureLow = pressure != null && pressure.peak < targetPressure - 2
        val channelSign = (pressure != null && pressure.suddenDrop >= 2) || (drops != null && drops < 3)
        val roastIndex = input.roastLevel?.ordinal
        val temp = input.waterTemp

        // Findings
        val findings = mutableListOf<Finding>()
        when {
            !timeShort && !timeLong -> findings += Finding(FindingLevel.GOOD, "Shot time ${input.totalTime.mmss()}",
                "Right on the ${recipe.targetTime.mmss()} target (±${TIME_TOLERANCE.toInt()} s).")
            timeShort -> findings += Finding(FindingLevel.WARNING, "Fast shot: ${input.totalTime.mmss()}",
                "${(-timeDelta).toInt()} s faster than the ${recipe.targetTime.mmss()} target. Usually the grind is too coarse or the dose too low.")
            else -> findings += Finding(FindingLevel.WARNING, "Slow shot: ${input.totalTime.mmss()}",
                "${timeDelta.toInt()} s slower than the ${recipe.targetTime.mmss()} target. Usually the grind is too fine or the dose too high.")
        }
        if (ratio > 0) {
            val text = "1:" + fmt1(ratio)
            findings += if (ratioLow || ratioHigh) {
                Finding(FindingLevel.INFO, "Ratio $text, planned ${recipe.ratioText}", "${input.finalWeight.grams()} in the cup instead of ${recipe.water.grams()}.")
            } else {
                Finding(FindingLevel.GOOD, "Ratio $text", "${input.finalWeight.grams()} from ${fmt1(input.dose)} g, as planned.")
            }
        }
        if (drops != null) {
            findings += when {
                drops < 3 -> Finding(FindingLevel.WARNING, "Early first drops (${drops.mmss()})",
                    "Coffee came through almost at once. That points to a coarse grind or a channel through the puck.")
                drops > 12 -> Finding(FindingLevel.INFO, "Late first drops (${drops.mmss()})", "A fine grind or a long pre-infusion. Fine if the taste is right.")
                else -> Finding(FindingLevel.GOOD, "First drops at ${drops.mmss()}", "A normal start for a shot.")
            }
        }
        if (cupFlow != null) {
            findings += Finding(if (cupFlow >= recipe.flowMin && cupFlow <= recipe.flowMax) FindingLevel.GOOD else FindingLevel.INFO,
                "Flow ${fmt1(cupFlow)} g/s", "Average in the cup after the first drops. Recipe: ${fmt1(recipe.flowMin)}–${fmt1(recipe.flowMax)} g/s.")
        }
        if (pressure != null) {
            findings += if (pressureLow) {
                Finding(FindingLevel.WARNING, "Low pressure: ${fmt1(pressure.peak)} bar",
                    "The recipe expects about ${roundHalfAway(targetPressure).toInt()} bar. The puck gave little resistance: grind finer or dose a little more.")
            } else {
                Finding(FindingLevel.GOOD, "Peak pressure ${fmt1(pressure.peak)} bar", "Recipe: about ${roundHalfAway(targetPressure).toInt()} bar.")
            }
            val dropTime = pressure.dropTime
            if (pressure.suddenDrop >= 2 && dropTime != null) {
                findings += Finding(FindingLevel.WARNING, "Pressure fell ${fmt1(pressure.suddenDrop)} bar at ${dropTime.mmss()}",
                    "A sudden drop during the shot usually means a channel opened in the puck.")
            }
            val avg = pressure.averageTemperature
            if (avg != null && abs(avg - temp) > 2) {
                findings += Finding(FindingLevel.INFO, "Brew temperature ${fmt1(avg)} °C",
                    "Planned ${temp.toInt()} °C. Let the machine heat up fully and flush before the shot.")
            }
        }
        input.daysOffRoast?.let { days ->
            val phase = BeanAge.phase(days)
            if (phase == BeanAge.Phase.RESTING) findings += Finding(FindingLevel.INFO, "Beans still resting ($days d)",
                "Lots of CO₂ makes shots gush and channel. Beans taste best from two weeks after roasting.")
            else if (phase == BeanAge.Phase.OLD) findings += Finding(FindingLevel.INFO, "Older beans ($days d)",
                "Flavour fades and shots run faster. Grind finer to compensate, or use fresher beans.")
        }

        // Lean
        val taste = input.tasteSignals()
        val sour = taste.getValue("sour") >= 0.5
        val bitter = max(taste.getValue("bitter"), taste.getValue("astringent")) >= 0.5
        val lean = when {
            (sour && bitter) || (channelSign && !timeLong) -> ExtractionLean.UNEVEN
            timeShort || pressureLow -> ExtractionLean.UNDER
            timeLong -> ExtractionLean.OVER
            sour -> ExtractionLean.UNDER
            bitter -> ExtractionLean.OVER
            else -> ExtractionLean.BALANCED
        }

        // Suggestions: every number as a signal, 0.5 where it starts to stand out (Shared/advice.json has the weights)
        val measured = pressure?.averageTemperature
        val heat = measured ?: temp
        val roast = roastIndex ?: 2
        val light = if (roast == 0) 1.0 else if (roast == 1) 0.7 else 0.0
        val dark = if (roast == 4) 1.0 else if (roast == 3) 0.7 else 0.0
        val better = input.betterBefore()
        val fast = ramp(-timeDelta, 1.0, 2 * TIME_TOLERANCE - 1)
        val lowPressure = pressure?.let { ramp(targetPressure - it.peak, 1.0, 3.0) } ?: 0.0
        val signals = taste + input.learnedSignals() + ageSignals(input.daysOffRoast) + mapOf(
            "timeShort" to fast,
            "timeLong" to ramp(timeDelta, 1.0, 2 * TIME_TOLERANCE - 1),
            "tooOpen" to max(fast, lowPressure),
            "channel" to max(pressure?.let { ramp(it.suddenDrop, 1.0, 3.0) } ?: 0.0, drops?.let { ramp(4.5 - it, 0.0, 3.0) } ?: 0.0),
            "heatOff" to (measured?.let { ramp(abs(it - temp), 1.0, 3.0) } ?: 0.0),
            "tempLow" to max(ramp(recipe.temperature - heat, 0.0, 4.0), if (roast <= 1) ramp(94 - heat, 0.0, 4.0) else 0.0),
            "tempHigh" to max(ramp(heat - recipe.temperature, 0.0, 4.0), if (roast >= 3) ramp(heat, 90.0, 94.0) else 0.0),
            "hotWater" to ramp(heat, 95.0, 97.0),
            "coolWater" to ramp(88 - heat, 0.0, 3.0),
            "ratioLow" to if (ratio > 0) ramp(targetRatio - ratio, 0.0, 2 * RATIO_TOLERANCE) else 0.0,
            "ratioHigh" to if (ratio > 0) ramp(ratio - targetRatio, 0.0, 2 * RATIO_TOLERANCE) else 0.0,
            "yieldLow" to (input.extraction?.let { ramp(19 - it, 0.0, 2.0) } ?: 0.0),
            "yieldHigh" to (input.extraction?.let { ramp(it - 21, 0.0, 2.0) } ?: 0.0),
            "strengthLow" to (input.tds?.let { ramp(8 - it, 0.0, 2.0) } ?: 0.0),
            "strengthHigh" to (input.tds?.let { ramp(it - 11, 0.0, 2.0) } ?: 0.0),
            "light" to light, "dark" to dark,
            "waterLogged" to input.waterLogged.signal(),
            "betterBefore" to (better?.second ?: 0.0),
        )
        val took = "Shot took ${input.totalTime.mmss()}, ${abs(timeDelta).toInt()} s ${if (timeDelta > 0) "longer" else "faster"} than planned"
        val dropTime = pressure?.dropTime
        val reasons = input.commonReasons() + mapOf(
            "timeShort" to took, "timeLong" to took,
            "tooOpen" to if (fast >= lowPressure) took else "Peak pressure only ${fmt1(pressure?.peak ?: 0.0)} bar",
            "channel" to if (pressure != null && pressure.suddenDrop >= 2 && dropTime != null) "Pressure fell ${fmt1(pressure.suddenDrop)} bar at ${dropTime.mmss()}"
                else "First drops after ${(drops ?: 0.0).mmss()}",
            "heatOff" to "Machine at ${fmt1(heat)} °C, ${temp.toInt()} °C planned",
            "tempLow" to "Brewed at ${heat.toInt()} °C", "tempHigh" to "Brewed at ${heat.toInt()} °C",
            "ratioLow" to "Ratio 1:${fmt1(ratio)}", "ratioHigh" to "Ratio 1:${fmt1(ratio)}",
        )
        fun yieldText(r: Double) = "1:${fmt1(r)} (${roundHalfAway(input.dose * r).toInt()} g)"

        fun words(tip: String): TipWords? = when (tip) {
            "puck" -> TipWords("Improve the puck prep",
                "Break up clumps with a WDT tool, level the bed and tamp straight. Through a channel the water rushes past: one part turns bitter and dry while the rest stays sour.")
            "grind-finer" -> input.grindWords(coarser = false, if (timeVeryOff) 2.0 else 1.0, "Finer coffee slows the shot down: sweeter, less sour.")
            "grind-coarser" -> input.grindWords(coarser = true, if (timeVeryOff) 2.0 else 1.0, "Coarser coffee lets the water through faster: a quicker, less bitter shot.")
            "ratio-longer" -> if (ratioLow) {
                TipWords("Let it run to ${recipe.water.grams()}", "You stopped at ${input.finalWeight.grams()}. A longer shot is less intense and sweeter.")
            } else {
                TipWords("Longer ratio: ${yieldText(max(ratio, targetRatio) + 0.3)}", "A few more grams make the shot sweeter and less intense, without touching the grind.")
            }
            "ratio-shorter" -> if (ratioHigh) {
                TipWords("Stop at ${recipe.water.grams()}", "You let it run to ${input.finalWeight.grams()}. The last grams are the thinnest and most bitter.")
            } else {
                TipWords("Shorter ratio: ${yieldText(max(min(ratio, targetRatio) - 0.3, 1.0))}", "Stop a few grams earlier: the last ones are the most bitter. The grind can stay.")
            }
            "dose-up" -> TipWords("Dose 1 g more (${fmt1(input.dose + 1)} g)", "Keep the ratio with a little more coffee for a heavier shot. Go a touch coarser if it then runs slow.")
            "temp-up" -> {
                val target = min(temp.toInt() + 2, 98)
                TipWords("Brew hotter: $target °C", if (light > 0) "Light roasts need the heat to turn sweet." else "Hotter water brings out more sweetness and aroma.",
                    waterTemp = target.toDouble())
            }
            "temp-down" -> {
                val target = max(temp.toInt() - 2, 85)
                TipWords("Brew cooler: $target °C", if (dark > 0) "Dark roasts give everything away easily and turn bitter when hot." else "Cooler water leaves more of the harsh part behind.",
                    waterTemp = target.toDouble())
            }
            "preinfusion" -> TipWords("Pre-infuse longer", "Start with 5–8 s at 2–4 bar, so the whole puck is wet before the full pressure.")
            "heat" -> TipWords("Let the machine heat up fully", "Wait a few minutes longer and flush through the portafilter before the shot.")
            "fresh" -> TipWords("Use fresher beans", "Espresso shows it first when the aroma fades. It is best two to six weeks off roast.")
            "rest" -> TipWords("Let the beans rest", "Fresh beans are full of gas: shots gush and channel. Give them two weeks after roasting.")
            "water" -> TipWords("Check your water", "Very soft water tastes flat or sour, very hard water dulls everything and scales up the machine. Aim for about 50–100 ppm hardness.")
            "clean" -> TipWords("Clean machine and grinder", "Old coffee oils taste bitter and dry, whatever the bean. Backflush and brush out the grinder.")
            "history" -> better?.let { input.historyWords(it.first, "shot") }
            else -> null
        }
        val perfect = TasteFeedback.PERFECT in feedback
        val sorted = if (perfect) listOf(input.repeatTip("shot"))
        else suggestions(AdviceNet.rank(espresso = true, signals), signals, reasons, better?.first, ::words)
        val suggestedGrind = if (perfect) input.grinder?.currentValue else nextGrind(sorted)

        val headline = when {
            taste.getValue("quiet") > 0 -> "Tap what you tasted, then the tips get more exact."
            taste.getValue("untasted") > 0 -> when (lean) {
                ExtractionLean.BALANCED -> "The shot went to plan. Now taste it and tell BrewCurve how it was."
                ExtractionLean.UNDER -> "The shot ran fast: watch for sourness."
                ExtractionLean.OVER -> "The shot ran slow: watch for bitterness."
                ExtractionLean.UNEVEN -> "The data hints at channeling. Taste it and tell BrewCurve how it was."
                ExtractionLean.UNKNOWN -> "Taste it and tell BrewCurve how it was to get tailored tips."
            }
            perfect -> "Nailed it. These settings are your reference for this coffee."
            lean == ExtractionLean.UNEVEN -> "Sour and bitter together points to channeling. Start with the puck prep."
            sour && timeShort -> "Under-extracted: the fast shot explains the sourness."
            bitter && timeLong -> "Over-extracted: the slow shot explains the bitterness."
            else -> "Here's what to change next time, most impactful first."
        }

        val metrics = BrewMetrics(timeDelta, TIME_TOLERANCE, null, null, cupFlow, null, null, null, ratio)
        return BrewAnalysis(
            pours = emptyList(), metrics = metrics,
            findings = findings.withIndex().sortedWith(compareByDescending<IndexedValue<Finding>> { it.value.level.ordinal }.thenBy { it.index }).map { it.value },
            suggestions = sorted, lean = lean, headline = headline, suggestedGrind = suggestedGrind,
        )
    }
}
