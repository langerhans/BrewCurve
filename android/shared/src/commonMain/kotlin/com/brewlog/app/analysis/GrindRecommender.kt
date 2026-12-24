package com.brewlog.app.analysis

import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.Equipment
import com.brewlog.app.domain.Extraction
import com.brewlog.app.domain.MachineSample
import com.brewlog.app.domain.Recipe
import com.brewlog.app.domain.StarScore
import com.brewlog.app.domain.TasteFeedback
import com.brewlog.app.domain.WeightSample
import com.brewlog.app.domain.num
import com.brewlog.app.domain.tr

// Port of BrewCurve/Analysis/BrewAnalysis+Brew.swift.

/** Earlier brews of the same bean on the same grinder, newest first. */
fun Brew.relatedHistory(brews: List<Brew>): List<Brew> {
    val bean = beanId ?: return emptyList()
    return brews
        .filter { it.id != id && it.beanId == bean && it.grinderId == grinderId && it.date < date }
        .sortedByDescending { it.date }
}

/** Days off roast at the time of brewing. */
fun Brew.daysOffRoast(bean: Bean?): Int? = bean?.daysOffRoast(date)

fun Brew.analysisInput(
    allBrews: List<Brew>,
    bean: Bean?,
    samples: List<WeightSample>,
    alternatives: List<Recipe> = emptyList(),
    machine: List<MachineSample> = emptyList(),
): AnalysisInput? {
    val recipe = recipe ?: return null
    val grinder = grinderSpec?.let { GrinderContext(grinderName.ifEmpty { tr("grinder") }, it, grindValue) }
    val history = relatedHistory(allBrews).map {
        PastBrew(it.date, it.recipeId, it.grindValue, it.score, it.feedback, it.totalTime, it.waterTemp,
            if (it.dose > 0) it.finalWeight / it.dose else 0.0)
    }
    return AnalysisInput(
        recipe = recipe,
        // Without the scale's spikes, so a knock doesn't count as an overpour or a fast pour.
        samples = WeightCleanup.despiked(samples),
        usedScale = usedScale,
        totalTime = totalTime,
        finalWeight = finalWeight,
        dose = dose,
        waterTemp = waterTemp,
        roastLevel = bean?.roastLevel,
        daysOffRoast = daysOffRoast(bean),
        filterName = filterName,
        filterFlow = filterFlow,
        filterIdealRoast = filterIdealRoast,
        grinder = grinder,
        feedback = feedback,
        history = history,
        alternatives = alternatives,
        machine = machine,
        score = score,
        tasteScores = tasteScores,
        process = bean?.process,
        extraction = tds?.takeIf { it > 0 }?.let { Extraction.yield(it, effectiveBeverageWeight, dose) },
        tds = tds?.takeIf { it > 0 },
        waterLogged = waterId != null,
        elsewhere = allBrews.filter { it.id != id && it.beanId != beanId && it.feedback.isNotEmpty() && it.date < date && it.isEspresso == isEspresso }
            .sortedByDescending { it.date }.take(8).map { it.feedback },
    )
}

fun Brew.analyze(
    allBrews: List<Brew>,
    bean: Bean?,
    samples: List<WeightSample>,
    alternatives: List<Recipe> = emptyList(),
    machine: List<MachineSample> = emptyList(),
): BrewAnalysis? = analysisInput(allBrews, bean, samples, alternatives, machine)?.let(BrewAnalyzer::analyze)

/** The last brew of this bean with this recipe, when its review left something to improve. */
fun lastToImprove(beanId: String?, recipeId: String, brews: List<Brew>): Brew? = beanId?.let { bean ->
    brews.filter { it.beanId == bean && it.recipeId == recipeId }.maxByOrNull { it.date }?.takeIf { it.isReviewed && TasteFeedback.PERFECT !in it.feedback }
}

data class GrindRecommendation(val value: Double, val reason: String)

/** Picks a starting grind for the next brew from your own history. */
object GrindRecommender {
    fun recommend(beanId: String?, grinder: Equipment?, recipeId: String, brews: List<Brew>): GrindRecommendation? {
        if (grinder == null) return null
        val spec = grinder.grinder
        val sameGrinder = brews.filter { it.grinderId == grinder.id && it.grindValue != null }.sortedByDescending { it.date }

        // Reference brew → its grind. Reviewed with a suggestion → the suggestion. Otherwise → last grind.
        // The scope is "bean" or "recipe", as in Shared/lang.
        fun fromPool(pool: List<Brew>, scope: String): GrindRecommendation? {
            val last = pool.firstOrNull() ?: return null
            val lastValue = last.grindValue ?: return null
            if (TasteFeedback.PERFECT in last.feedback || last.rating >= 5) {
                return GrindRecommendation(lastValue, tr("start-grind.reference-$scope"))
            }
            val suggested = last.suggestedGrind
            if (suggested != null && suggested != lastValue) {
                return GrindRecommendation(suggested,
                    tr("start-grind.suggested-$scope", "from" to spec.format(lastValue), "to" to spec.format(suggested)))
            }
            val best = pool.filter { it.score >= 4 }.maxByOrNull { it.score }
            val bestValue = best?.grindValue
            if (best != null && bestValue != null) {
                return GrindRecommendation(bestValue, tr("start-grind.best-$scope", "stars" to num(StarScore.text(best.score))))
            }
            return GrindRecommendation(lastValue, tr("start-grind.last-$scope"))
        }

        if (beanId != null) {
            val sameBean = sameGrinder.filter { it.beanId == beanId }
            val sameRecipe = sameBean.filter { it.recipeId == recipeId }
            fromPool(sameRecipe.ifEmpty { sameBean }, "bean")?.let { return it }
        }
        fromPool(sameGrinder.filter { it.recipeId == recipeId }, "recipe")?.let { return it }
        val last = sameGrinder.firstOrNull()
        val value = last?.grindValue ?: return null
        return GrindRecommendation(value, tr("start-grind.last-grinder"))
    }
}
