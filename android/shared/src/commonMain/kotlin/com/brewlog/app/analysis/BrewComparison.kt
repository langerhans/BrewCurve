package com.brewlog.app.analysis

import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.StarScore
import com.brewlog.app.domain.grams
import com.brewlog.app.domain.grams1
import com.brewlog.app.domain.mmss
import com.brewlog.app.domain.num1
import com.brewlog.app.domain.tr
import kotlin.math.abs

/** Two brews side by side: what was different, and which one to compare with. Same rules as `BrewComparison` on iOS. */
object BrewComparison {
    data class Row(val title: String, val left: String, val right: String, val differs: Boolean)

    /** The brews that can be compared with [brew] (filter with filter, espresso with espresso): the same beans first, newest first. */
    fun candidates(brew: Brew, brews: List<Brew>): List<Brew> = brews
        .filter { it.id != brew.id && it.isEspresso == brew.isEspresso }
        .sortedWith(compareByDescending<Brew> { sameBean(brew, it) }.thenByDescending { it.date })

    /** Shown first: the best rated cup of the same beans and recipe, else the last one of the same beans, of the same recipe, of any. */
    fun partner(brew: Brew, brews: List<Brew>): Brew? {
        val others = candidates(brew, brews)
        val sameRecipe = others.filter { it.recipeId == brew.recipeId }
        return sameRecipe.filter { sameBean(brew, it) && it.score > 0 }.maxWithOrNull(compareBy<Brew> { it.score }.thenBy { it.date })
            ?: others.firstOrNull { sameBean(brew, it) }
            ?: sameRecipe.firstOrNull()
            ?: others.firstOrNull()
    }

    private fun sameBean(a: Brew, b: Brew) = a.beanId != null && a.beanId == b.beanId

    /** Rows without a value on both sides are left out. Tiny differences (a second, a gram) don't count as different. */
    fun rows(left: Brew, leftBean: Bean?, right: Brew, rightBean: Bean?): List<Row> {
        val espresso = left.isEspresso
        fun text(title: String, value: (Brew, Bean?) -> String): Row {
            val a = value(left, leftBean)
            val b = value(right, rightBean)
            return Row(title, a, b, a != b)
        }
        fun number(title: String, tolerance: Double, show: (Double) -> String, value: (Brew, Bean?) -> Double?): Row {
            val a = value(left, leftBean)?.takeIf { it > 0 }
            val b = value(right, rightBean)?.takeIf { it > 0 }
            return Row(title, a?.let(show).orEmpty(), b?.let(show).orEmpty(),
                if (a != null && b != null) abs(a - b) >= tolerance - 1e-9 else a != b)
        }
        return listOf(
            number(tr("Rating"), 0.1, { StarScore.text(it) + " ★" }) { brew, _ -> brew.score },
            text(tr("Taste")) { brew, _ -> brew.feedback.sortedBy { it.ordinal }.joinToString(", ") { it.title } },
            text(tr("Beans")) { _, bean -> bean?.name.orEmpty() },
            text(tr("Recipe")) { brew, _ -> brew.recipeName },
            text(tr("Grind")) { brew, _ -> brew.grindDisplay },
            number(tr("Dose"), 0.2, { it.grams1() }) { brew, _ -> brew.dose },
            number(tr(if (espresso) "Yield|short" else "Water"), if (espresso) 1.0 else 3.0, { it.grams() }) { brew, _ -> brew.finalWeight },
            number(tr("Ratio"), 0.2, { "1:${num1(it)}" }) { brew, _ -> brew.ratio },
            number(tr("Time"), if (espresso) 1.0 else 3.0, { it.mmss() }) { brew, _ -> brew.totalTime },
            number(tr(if (espresso) "Brew temp" else "Water temp"), 1.0, { "${it.toInt()} °C" }) { brew, _ -> brew.waterTemp },
            number(tr("Days off roast"), 1.0, { it.toInt().toString() }) { brew, bean -> brew.daysOffRoast(bean)?.toDouble() },
            number(tr("Extraction"), 0.1, { "${num1(it)} %" }) { brew, _ -> brew.extractionYield },
            text(tr("Grinder")) { brew, _ -> brew.grinderName },
            text(tr(if (espresso) "Brewer|machine" else "Brewer")) { brew, _ -> brew.brewerName },
            text(tr("Filter")) { brew, _ -> brew.filterName },
            text(tr("Water profile")) { brew, _ -> brew.waterName },
        ).filter { it.left.isNotEmpty() || it.right.isNotEmpty() }
    }
}
