package com.brewlog.app.analysis

import com.brewlog.app.domain.BeanAge
import com.brewlog.app.domain.MachineSample
import com.brewlog.app.domain.TasteFeedback
import com.brewlog.app.domain.WeightSample
import com.brewlog.app.domain.grams
import com.brewlog.app.domain.mmss
import com.brewlog.app.domain.num1
import com.brewlog.app.domain.roundHalfAway
import com.brewlog.app.domain.tr
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

// Port of EspressoAnalyzer.swift (rule-based, no AI): keep thresholds identical. The texts are in Shared/lang, the order
// of the tips comes from Shared/advice.json (AdviceNet.kt).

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
        fun find(level: FindingLevel, key: String, vararg args: Pair<String, Any>) { findings += finding(level, "espresso-findings.$key", *args) }
        val times = arrayOf("time" to input.totalTime.mmss(), "planned" to recipe.targetTime.mmss(), "seconds" to abs(timeDelta).toInt(),
            "tolerance" to TIME_TOLERANCE.toInt())
        if (!timeShort && !timeLong) find(FindingLevel.GOOD, "time-good", *times)
        else find(FindingLevel.WARNING, if (timeShort) "time-short" else "time-long", *times)
        if (ratio > 0) {
            val off = ratioLow || ratioHigh
            find(if (off) FindingLevel.INFO else FindingLevel.GOOD, if (off) "ratio-off" else "ratio-good", "ratio" to num1(ratio),
                "planned" to recipe.ratioText, "actual" to input.finalWeight.grams(), "target" to recipe.water.grams(), "dose" to num1(input.dose))
        }
        if (drops != null) {
            when {
                drops < 3 -> find(FindingLevel.WARNING, "drops-early", "time" to drops.mmss())
                drops > 12 -> find(FindingLevel.INFO, "drops-late", "time" to drops.mmss())
                else -> find(FindingLevel.GOOD, "drops-good", "time" to drops.mmss())
            }
        }
        if (cupFlow != null) {
            find(if (cupFlow >= recipe.flowMin && cupFlow <= recipe.flowMax) FindingLevel.GOOD else FindingLevel.INFO, "flow",
                "flow" to num1(cupFlow), "min" to num1(recipe.flowMin), "max" to num1(recipe.flowMax))
        }
        if (pressure != null) {
            find(if (pressureLow) FindingLevel.WARNING else FindingLevel.GOOD, if (pressureLow) "pressure-low" else "pressure-good",
                "bar" to num1(pressure.peak), "planned" to roundHalfAway(targetPressure).toInt())
            val dropTime = pressure.dropTime
            if (pressure.suddenDrop >= 2 && dropTime != null) {
                find(FindingLevel.WARNING, "pressure-fell", "bar" to num1(pressure.suddenDrop), "time" to dropTime.mmss())
            }
            val avg = pressure.averageTemperature
            if (avg != null && abs(avg - temp) > 2) find(FindingLevel.INFO, "temp-off", "temp" to num1(avg), "planned" to temp.toInt())
        }
        input.daysOffRoast?.let { days ->
            val phase = BeanAge.phase(days)
            if (phase == BeanAge.Phase.RESTING) find(FindingLevel.INFO, "beans-resting", "days" to days)
            else if (phase == BeanAge.Phase.OLD) find(FindingLevel.INFO, "beans-old", "days" to days)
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
        val took = tr(if (timeDelta > 0) "why.shot-longer" else "why.shot-faster", *times)
        val brewedAt = tr("why.shot-temp", "temp" to heat.toInt())
        val shotRatio = tr("why.shot-ratio", "ratio" to num1(ratio))
        val dropTime = pressure?.dropTime
        val reasons = input.commonReasons() + mapOf(
            "timeShort" to took, "timeLong" to took,
            "tooOpen" to if (fast >= lowPressure) took else tr("why.low-pressure", "bar" to num1(pressure?.peak ?: 0.0)),
            "channel" to if (pressure != null && pressure.suddenDrop >= 2 && dropTime != null)
                tr("why.pressure-fell", "bar" to num1(pressure.suddenDrop), "time" to dropTime.mmss())
                else tr("why.first-drops", "time" to (drops ?: 0.0).mmss()),
            "heatOff" to tr("why.heatOff", "actual" to num1(heat), "planned" to temp.toInt()),
            "tempLow" to brewedAt, "tempHigh" to brewedAt,
            "ratioLow" to shotRatio, "ratioHigh" to shotRatio,
        )
        fun yieldText(r: Double) = "1:${num1(r)} (${roundHalfAway(input.dose * r).toInt()} g)"

        // The words are in Shared/lang. Here is only what a tip needs beyond them: its numbers, and which detail fits.
        fun words(tip: String): TipWords? {
            val path = "espresso-tips.$tip"
            val amounts = arrayOf("target" to recipe.water.grams(), "actual" to input.finalWeight.grams())
            return when (tip) {
                "grind-finer", "grind-coarser" -> input.grindWords(coarser = tip == "grind-coarser", if (timeVeryOff) 2.0 else 1.0, tr("$path.why"))
                "ratio-longer" -> if (ratioLow) TipWords(tr("$path.title-stopped", *amounts), tr("$path.detail-stopped", *amounts))
                    else tipWords(path, "yield" to yieldText(max(ratio, targetRatio) + 0.3))
                "ratio-shorter" -> if (ratioHigh) TipWords(tr("$path.title-overrun", *amounts), tr("$path.detail-overrun", *amounts))
                    else tipWords(path, "yield" to yieldText(max(min(ratio, targetRatio) - 0.3, 1.0)))
                "dose-up" -> tipWords(path, "dose" to num1(input.dose + 1))
                "temp-up" -> {
                    val target = min(temp.toInt() + 2, 98)
                    tipWords(path, "temp" to target, detail = if (light > 0) "detail-light" else "detail").copy(waterTemp = target.toDouble())
                }
                "temp-down" -> {
                    val target = max(temp.toInt() - 2, 85)
                    tipWords(path, "temp" to target, detail = if (dark > 0) "detail-dark" else "detail").copy(waterTemp = target.toDouble())
                }
                "history" -> better?.let { input.historyWords(it.first, "espresso-tips") }
                else -> tipWords(path)
            }
        }
        val perfect = TasteFeedback.PERFECT in feedback
        val sorted = if (perfect) listOf(input.repeatTip("espresso-tips"))
        else suggestions(AdviceNet.rank(espresso = true, signals), signals, reasons, better?.first, ::words)
        val suggestedGrind = if (perfect) input.grinder?.currentValue else nextGrind(sorted)

        val headline = tr(when {
            taste.getValue("quiet") > 0 -> "headline.quiet"
            taste.getValue("untasted") > 0 -> "espresso-headline.untasted-${lean.key}"
            perfect -> "headline.perfect"
            lean == ExtractionLean.UNEVEN -> "espresso-headline.uneven"
            sour && timeShort -> "espresso-headline.sour-under"
            bitter && timeLong -> "espresso-headline.bitter-over"
            else -> "headline.change"
        })

        val metrics = BrewMetrics(timeDelta, TIME_TOLERANCE, null, null, cupFlow, null, null, null, ratio)
        return BrewAnalysis(
            pours = emptyList(), metrics = metrics,
            findings = findings.withIndex().sortedWith(compareByDescending<IndexedValue<Finding>> { it.value.level.ordinal }.thenBy { it.index }).map { it.value },
            suggestions = sorted, lean = lean, headline = headline, suggestedGrind = suggestedGrind,
        )
    }
}
