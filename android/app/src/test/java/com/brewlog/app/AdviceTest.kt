package com.brewlog.app

import com.brewlog.app.analysis.AdviceNet
import com.brewlog.app.analysis.AnalysisInput
import com.brewlog.app.analysis.BrewAnalyzer
import com.brewlog.app.analysis.GrinderContext
import com.brewlog.app.analysis.PastBrew
import com.brewlog.app.domain.FilterFlow
import com.brewlog.app.domain.GrindUnit
import com.brewlog.app.domain.GrinderSpec
import com.brewlog.app.domain.Lang
import com.brewlog.app.domain.MachineSample
import com.brewlog.app.domain.ProcessMethod
import com.brewlog.app.domain.RecipeLibrary
import com.brewlog.app.domain.RoastLevel
import com.brewlog.app.domain.TasteFeedback
import com.brewlog.app.domain.WeightSample
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.math.roundToInt

/** The weights and the English words of the brew tips, as the app loads them when it starts. */
fun loadAdvice() {
    AdviceNet.load(File("../../Shared/advice.json").readText())
    loadLanguage("en")
}

fun loadLanguage(language: String) = Lang.load(language) { File("../../Shared/lang/$it.json").readText() }

/** scripts/advice-cases.json: brews with the tips they get, word for word the same as on iOS and web (web/tests/advice.test.ts writes them). */
class AdviceTest {
    @Serializable
    private data class Past(
        val recipe: String? = null, val grind: Double? = null, val stars: Double, val words: Set<TasteFeedback> = emptySet(), val time: Double,
        val temp: Double? = null, val ratio: Double? = null,
    )

    @Serializable
    private data class Case(
        val name: String, val recipe: String, val time: Double, val water: Double, val dose: Double? = null, val temp: Double, val roast: RoastLevel? = null,
        val days: Int? = null, val process: ProcessMethod? = null, val paper: String = "Paper", val flow: FilterFlow? = null, val paperFor: RoastLevel? = null,
        val grind: Double? = null, val words: Set<TasteFeedback> = emptySet(), val stars: Double = 0.0, val scores: Map<String, Double> = emptyMap(),
        val extraction: Double? = null, val tds: Double? = null, val waterLogged: Boolean = false, val elsewhere: List<Set<TasteFeedback>> = emptyList(),
        val history: List<Past> = emptyList(), val curve: List<List<Double>>? = null, val machine: List<List<Double>>? = null,
        val tips: List<String>, val headline: String, val nextGrind: Double?,
    )

    private val presets = RecipeLibrary.parse(File("../../Shared/recipes.json").readText())
    private val cases = Json.decodeFromString<List<Case>>(File("../../scripts/advice-cases.json").readText())

    init { loadAdvice() }

    /** The curve between its corners. */
    private fun readings(corners: List<List<Double>>, step: Double): List<List<Double>> {
        var k = 0
        return (0..(corners.last()[0] / step).roundToInt()).map { i ->
            val t = i * step
            while (k < corners.size - 2 && t > corners[k + 1][0]) k += 1
            val (a, b) = corners[k] to corners[k + 1]
            val part = ((t - a[0]) / (b[0] - a[0])).coerceIn(0.0, 1.0)
            listOf(t) + (1 until a.size).map { a[it] + (b[it] - a[it]) * part }
        }
    }

    private fun input(c: Case): AnalysisInput {
        val recipe = presets.first { it.id == c.recipe }
        val dose = c.dose ?: recipe.dose
        return AnalysisInput(
            recipe = recipe, samples = c.curve?.let { readings(it, 0.1) }.orEmpty().map { WeightSample(it[0], it[1]) }, usedScale = c.curve != null,
            totalTime = c.time, finalWeight = c.water, dose = dose, waterTemp = c.temp, roastLevel = c.roast, daysOffRoast = c.days, filterName = c.paper,
            filterFlow = c.flow, filterIdealRoast = c.paperFor,
            grinder = c.grind?.let { GrinderContext("C40", GrinderSpec(unit = GrindUnit.CLICKS, step = 1.0, adjustStep = 2.0, finerIsLower = true), it) },
            feedback = c.words,
            history = c.history.mapIndexed { i, h ->
                PastBrew(-i * 86_400_000L, h.recipe ?: c.recipe, h.grind, h.stars, h.words, h.time, h.temp ?: c.temp, h.ratio ?: (c.water / dose))
            },
            alternatives = presets, machine = c.machine?.let { readings(it, 0.5) }.orEmpty().map { MachineSample(t = it[0], p = it[1], c = it[2]) },
            score = c.stars, tasteScores = c.scores, process = c.process, extraction = c.extraction, tds = c.tds, waterLogged = c.waterLogged, elsewhere = c.elsewhere,
        )
    }

    @Test fun givesTheSameTipsAsTheOtherApps() {
        assertTrue(cases.size > 100)
        val wrong = cases.mapNotNull { c ->
            val a = BrewAnalyzer.analyze(input(c))
            val tips = a.suggestions.map { "${it.key} ${it.priority} | ${it.title} | ${if (it.key == "history") "" else it.detail} | ${it.evidence.joinToString("; ")}" }
            if (tips == c.tips && a.headline == c.headline && a.suggestedGrind == c.nextGrind) null
            else "${c.name}: ${(tips - c.tips.toSet()).ifEmpty { listOf(a.headline, "${a.suggestedGrind}") }} instead of ${(c.tips - tips.toSet()).ifEmpty { listOf(c.headline, "${c.nextGrind}") }}"
        }
        assertEquals("", wrong.take(5).joinToString("\n"))
    }
}
