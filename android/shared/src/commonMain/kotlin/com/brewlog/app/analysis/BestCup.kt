package com.brewlog.app.analysis

import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.WeightSample
import com.brewlog.app.domain.fmt1
import kotlin.math.max
import kotlin.math.round

/**
 * The best rated earlier brew of the same recipe and bean: its weight curve is drawn next to the live one, so a good cup
 * can be poured again. Same rules as `BestCup` on iOS.
 */
object BestCup {
    const val MIN_RATING = 4
    /** Points kept of the curve; enough for a smooth line, cheap to redraw many times a second. */
    const val MAX_POINTS = 80

    /** The highest rating wins, then the most recent. Only brews of about the same size count. */
    fun pick(brews: List<Brew>, recipeId: String, beanId: String?, water: Double, excluding: String? = null): Brew? {
        if (recipeId.isEmpty() || water <= 0) return null
        return brews.filter {
            it.id != excluding && it.recipeId == recipeId && it.beanId == beanId && it.score >= MIN_RATING &&
                it.usedScale && it.targetWater > 0 && water / it.targetWater in 0.8..1.25
        }.maxWithOrNull(compareBy<Brew> { it.score }.thenBy { it.date })
    }

    /** The curve thinned out and scaled to today's amount of water. */
    fun curve(samples: List<WeightSample>, from: Double, to: Double): List<WeightSample> {
        if (samples.size < 10 || from <= 0 || to <= 0) return emptyList()
        val step = max((samples.size + MAX_POINTS - 1) / MAX_POINTS, 1)
        val indices = (samples.indices step step).toMutableList()
        if (indices.last() != samples.lastIndex) indices.add(samples.lastIndex)
        return indices.map { WeightSample(samples[it].t, max(samples[it].w, 0.0) * to / from) }
    }
}

/** Quick weigh with a coffee dose: the brew ratio so far and the water for a common ratio. */
object QuickRatio {
    const val USUAL = 16

    /** "1:12.3", or null while there is nothing in the cup. */
    fun text(weight: Double, coffee: Double): String? =
        if (coffee > 0 && weight >= 1) "1:${fmt1(weight / coffee)}" else null

    /** The reading to keep as the coffee dose; null when it can't be one. */
    fun dose(weight: Double): Double? = if (weight in 3.0..150.0) round(weight * 10) / 10 else null
}
