package com.brewlog.app.analysis

import com.brewlog.app.domain.BeanAge
import com.brewlog.app.domain.BrewMethod
import com.brewlog.app.domain.StarScore
import com.brewlog.app.domain.TasteFeedback
import com.brewlog.app.domain.formatDate
import com.brewlog.app.domain.mmss
import com.brewlog.app.domain.num
import com.brewlog.app.domain.num1
import com.brewlog.app.domain.roundHalfAway
import com.brewlog.app.domain.tr
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sign

/**
 * The brew tips as one small network: signals (0 to 1) in, points per tip out. The weights are Shared/advice.json, the
 * same for AdviceNet.swift and web/src/analysis/advice.ts. About 200 multiplications per brew. scripts/advice-cases.json
 * holds brews on which all three have to agree.
 */
object AdviceNet {
    @Serializable
    private data class Tip(val tip: String, val key: String? = null, val weights: Map<String, Double>)

    @Serializable
    private data class Table(val show: Double, val filter: List<Tip>, val espresso: List<Tip>)

    data class Ranked(
        val tip: String, val key: String, val score: Double,
        /** The signals behind it, strongest first. */
        val because: List<String>,
    )

    private var table = Table(0.0, emptyList(), emptyList())
    private val json = Json { ignoreUnknownKeys = true }

    /** Reads Shared/advice.json, once when the app starts. */
    fun load(text: String) {
        table = json.decodeFromString(Table.serializer(), text)
    }

    /** Sums don't depend on the order they were added in. */
    private fun even(x: Double) = floor(x * 1e6 + 0.5) / 1e6

    /** All tips worth showing, best first, one per key. */
    fun rank(espresso: Boolean, signals: Map<String, Double>): List<Ranked> {
        val best = LinkedHashMap<String, Ranked>()
        for (tip in if (espresso) table.espresso else table.filter) {
            var sum = 0.0
            val parts = HashMap<String, Double>()
            for ((condition, weight) in tip.weights) {
                val terms = condition.split(' ')
                var on = 1.0
                for (term in terms) on *= if (term.startsWith('-')) 1 - (signals[term.drop(1)] ?: 0.0) else signals[term] ?: 0.0
                sum += on * weight
                if (on * weight > 0) for (term in terms) if (!term.startsWith('-')) parts[term] = (parts[term] ?: 0.0) + on * weight
            }
            val score = even(sum)
            val key = tip.key ?: tip.tip
            if (score < table.show || score <= (best[key]?.score ?: 0.0)) continue
            best[key] = Ranked(tip.tip, key, min(score, 100.0),
                parts.entries.sortedWith(compareByDescending<Map.Entry<String, Double>> { even(it.value) }.thenBy { it.key }).map { it.key })
        }
        return best.values.sortedByDescending { it.score }
    }
}

/** How far a value is on the way from [from] (0) to [to] (1). */
internal fun ramp(value: Double, from: Double, to: Double): Double = ((value - from) / (to - from)).coerceIn(0.0, 1.0)

/** How much a coffee's age speaks for resting it (until two weeks) or for fresher beans (from six weeks on). */
internal fun ageSignals(days: Int?): Map<String, Double> = mapOf(
    "fresh" to (days?.let { ramp((BeanAge.REST_DAYS - it).toDouble(), 0.0, 8.0) } ?: 0.0),
    "stale" to (days?.let { ramp(it.toDouble(), BeanAge.PRIME_DAYS - 6.0, BeanAge.PRIME_DAYS + 14.0) } ?: 0.0),
)

internal fun Boolean.signal(): Double = if (this) 1.0 else 0.0

/** What was tasted: the words tapped, and where none was tapped what the stars and the parts of the taste tell. */
fun AnalysisInput.tasteSignals(): Map<String, Double> {
    fun word(name: TasteFeedback, otherwise: Double = 0.0) = if (name in feedback) 1.0 else if (feedback.isEmpty()) otherwise else 0.0
    fun part(name: String) = tasteScores[name] ?: 0.0
    /** 1 at "barely there", 0 from 2.5 on. */
    fun low(name: String) = if (part(name) > 0) ramp(2.5 - part(name), 0.0, 1.0) else 0.0
    val notSweet = low("sweetness")
    val sour = word(TasteFeedback.SOUR, min(ramp(part("acidity"), 3.5, 4.5), notSweet))
    val bitter = word(TasteFeedback.BITTER)
    val astringent = word(TasteFeedback.ASTRINGENT)
    val weak = word(TasteFeedback.WEAK, low("body"))
    val strong = word(TasteFeedback.STRONG)
    val flat = word(TasteFeedback.FLAT, min(low("aroma"), notSweet))
    val tasted = maxOf(sour, max(bitter, astringent), maxOf(weak, strong, max(flat, notSweet)))
    val wordless = feedback.isEmpty() && tasted == 0.0
    val quiet = if (wordless && score > 0) ramp(4 - score, 0.0, 1.0) else 0.0
    return mapOf(
        "sour" to sour, "bitter" to bitter, "astringent" to astringent, "weak" to weak, "strong" to strong, "flat" to flat, "notSweet" to notSweet,
        "uneven" to min(sour, max(bitter, astringent)),
        "quiet" to quiet,
        "negative" to max(tasted, quiet),
        "untasted" to (wordless && score == 0.0).signal(),
        "sameElsewhere" to if (elsewhere.size >= 3) {
            ramp(elsewhere.count { other -> other.any { it in feedback } }.toDouble() / elsewhere.size, 0.3, 0.7)
        } else 0.0,
    )
}

/**
 * What the earlier brews of this bean teach: where a setting moved from one brew to the next, did the stars go up?
 * Same recipe only, so another recipe doesn't count as a finer grind.
 */
fun AnalysisInput.learnedSignals(): Map<String, Double> {
    val now = PastBrew(Long.MAX_VALUE, recipe.id, grinder?.currentValue, score, feedback, totalTime, waterTemp, if (dose > 0) finalWeight / dose else 0.0)
    val brews = (listOf(now) + history).filter { it.recipeId == recipe.id && it.rating > 0 }
    fun learn(up: String, down: String, least: Double, value: (PastBrew) -> Double?): Map<String, Double> {
        val steps = brews.zipWithNext { newer, older ->
            val a = value(older) ?: 0.0
            val b = value(newer) ?: 0.0
            if (a != 0.0 && b != 0.0 && abs(b - a) >= least) sign(b - a) * (newer.rating - older.rating) else null
        }.filterNotNull()
        val gain = if (steps.isEmpty()) 0.0 else steps.sum() / steps.size / 1.5
        return mapOf(up to ramp(gain, 0.0, 1.0), down to ramp(-gain, 0.0, 1.0))
    }
    val finerIsLower = grinder?.spec?.finerIsLower ?: true
    return learn(if (finerIsLower) "helpedCoarser" else "helpedFiner", if (finerIsLower) "helpedFiner" else "helpedCoarser", 1e-6) { it.grindValue } +
        learn("helpedHotter", "helpedCooler", 1.0) { it.waterTemp } +
        learn("helpedLonger", "helpedShorter", if (recipe.method == BrewMethod.ESPRESSO) 0.15 else 0.4) { it.ratio }
}

/** The best earlier brew of this bean and recipe at another grind, and by how much it was better (0 to 1). */
fun AnalysisInput.betterBefore(): Pair<PastBrew, Double>? {
    val grinder = grinder ?: return null
    val best = history.filter { it.recipeId == recipe.id && it.grindValue != null && (it.rating >= 4 || TasteFeedback.PERFECT in it.feedback) }
        .maxByOrNull { it.rating } ?: return null
    if (best.grindValue == grinder.currentValue) return null
    return best to if (score > 0) ramp((if (best.rating > 0) best.rating else 5.0) - score, 0.0, 0.8) else 1.0
}

/** The grind that lands on the planned time and the seconds per step, read off this bean's brews at other grinds (null: not enough to tell). */
fun AnalysisInput.grindForTime(coarser: Boolean): Pair<Double, Double>? {
    val spec = grinder?.spec ?: return null
    val value = grinder.currentValue ?: return null
    if (totalTime <= 0) return null
    val points = history.filter { it.recipeId == recipe.id && it.grindValue != null && it.totalTime > 0 }.take(8)
        .map { it.grindValue!! to it.totalTime } + (value to totalTime)
    val x = points.sumOf { it.first } / points.size
    val y = points.sumOf { it.second } / points.size
    val spread = points.sumOf { (it.first - x) * (it.first - x) }
    if (spread < 1e-6) return null
    val slope = points.sumOf { (it.first - x) * (it.second - y) } / spread
    val secondsPerStep = (if (spec.finerIsLower) -slope else slope) * spec.adjustStep
    // Finer has to be slower, by a believable amount.
    if (secondsPerStep < 1 || secondsPerStep > 40) return null
    val needed = (recipe.targetTime - totalTime) / secondsPerStep
    val steps = min(abs(needed), 3.0)
    if (steps < 0.5 || (needed > 0) == coarser) return null
    val signed = steps * spec.adjustStep * (if (coarser == spec.finerIsLower) 1 else -1)
    val target = max(0.0, floor((value + signed) / spec.step + 0.5) * spec.step)
    return if (target == value) null else target to secondsPerStep
}

/** The words of one tip. */
data class TipWords(val title: String, val detail: String, val evidence: List<String> = emptyList(), val grindTarget: Double? = null, val waterTemp: Double? = null)

/** Title and detail of one entry in Shared/lang. [detail]: which of its details, where it has several. */
internal fun tipWords(path: String, vararg args: Pair<String, Any>, detail: String = "detail"): TipWords =
    TipWords(tr("$path.title", *args), tr("$path.$detail", *args))

/** Turns the ranking into suggestions: the words come from the analyzers, the reasons from the signals behind each tip. */
fun suggestions(ranked: List<AdviceNet.Ranked>, signals: Map<String, Double>, reasons: Map<String, String?>, better: PastBrew?,
                words: (String) -> TipWords?): List<Suggestion> {
    val list = ranked.mapNotNull { tip ->
        val text = words(tip.tip) ?: return@mapNotNull null
        val evidence = tip.because.filter { (signals[it] ?: 0.0) >= 0.5 }.mapNotNull { reasons[it]?.ifEmpty { null } }.distinct()
        Suggestion(tip.key, text.title, text.detail, tip.score.roundToInt(), (evidence + text.evidence).take(3), text.grindTarget, text.waterTemp)
    }
    // The grind tip leads to the best brew already.
    return list.filter { it.key != "history" || better?.grindValue == null || list.none { other -> other.grindTarget == better.grindValue } }
}

/** The grind to use next time: only when the grind is the first setting to change. One change at a time shows what helped. */
fun nextGrind(suggestions: List<Suggestion>): Double? = suggestions.firstOrNull { it.grindTarget != null || it.waterTemp != null }?.grindTarget

/** Reasons that read the same for filter and espresso. */
internal fun AnalysisInput.commonReasons(): Map<String, String?> {
    val days = daysOffRoast?.let { tr("why.days", "days" to it) }
    val yield = extraction?.let { tr("why.extraction", "value" to num1(it)) }
    val strength = tds?.let { tr("why.strength", "value" to num(hundredths(it))) }
    val learned = listOf("helpedFiner", "helpedCoarser", "helpedHotter", "helpedCooler", "helpedLonger", "helpedShorter", "sameElsewhere")
    return mapOf(
        "fresh" to days, "stale" to days, "yieldLow" to yield, "yieldHigh" to yield, "strengthLow" to strength, "strengthHigh" to strength,
    ) + learned.associateWith { tr("why.$it") }
}

private fun hundredths(x: Double): String {
    val n = roundHalfAway(x * 100).toInt()
    return "${n / 100}.${(n % 100).toString().padStart(2, '0')}"
}

/**
 * The next grind in numbers: where this bean was best, else between two brews that were off in opposite ways, else as far
 * as this bean's own times say, else a step (half a step when the cup was good already).
 */
internal fun AnalysisInput.grindWords(coarser: Boolean, steps: Double, why: String): TipWords {
    val path = if (coarser) "tips.grind-coarser" else "tips.grind-finer"
    val grinder = grinder ?: return TipWords(tr("$path.title-no-number"), tr("$path.detail-no-grinder", "why" to why))
    val spec = grinder.spec
    val value = grinder.currentValue ?: return TipWords(tr("$path.title-no-number"),
        tr("$path.detail-not-logged", "grinder" to grinder.name, "step" to spec.formatDelta(spec.adjustStep * steps), "why" to why))
    val known = betterBefore()?.first?.grindValue?.takeIf { it != value && (if (spec.finerIsLower) it > value else it < value) == coarser }
    val between = BrewAnalyzer.bracketed(coarser, value, grinder, history.filter { it.recipeId == recipe.id })
    val timed = if (known == null && between == null) grindForTime(coarser) else null
    var target = known ?: between ?: timed?.first ?: spec.adjusted(value, coarser, if (score >= 4.3 && steps == 1.0) 0.5 else steps)
    if (target == value) target = spec.adjusted(value, coarser, 1.0)
    return tipWords(path, "from" to spec.format(value), "to" to spec.format(target), "grinder" to grinder.name, "why" to why).copy(
        evidence = when {
            known != null -> listOf(tr("why.best-cup"))
            between != null -> listOf(tr("why.between"))
            timed != null -> listOf(tr("why.timed", "step" to spec.formatDelta(spec.adjustStep), "seconds" to roundHalfAway(timed.second).toInt()))
            else -> emptyList()
        },
        grindTarget = target,
    )
}

/** [section]: "tips" for a brew, "espresso-tips" for a shot. */
internal fun AnalysisInput.historyWords(best: PastBrew, section: String): TipWords? {
    val grind = grinder?.spec?.format(best.grindValue ?: return null) ?: return null
    return tipWords("$section.history",
        "grind" to grind, "date" to formatDate(best.date), "stars" to num(StarScore.text(best.rating)), "time" to best.totalTime.mmss())
}

internal fun AnalysisInput.repeatTip(section: String): Suggestion {
    val words = grinder?.currentValue?.let { tipWords("$section.repeat", "grind" to grinder.spec.format(it), detail = "detail-grind") }
        ?: tipWords("$section.repeat")
    return Suggestion("repeat", words.title, words.detail, 100, emptyList(), null)
}
