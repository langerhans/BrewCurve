package com.brewlog.app.analysis

import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.BeanAge
import com.brewlog.app.domain.BeanVerdict
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.BuyAgain
import com.brewlog.app.domain.ProcessMethod
import com.brewlog.app.domain.RoastLevel
import com.brewlog.app.domain.num1
import com.brewlog.app.domain.tr
import java.time.DayOfWeek
import java.time.Instant
import java.time.ZoneId
import java.time.ZonedDateTime

/**
 * Which bag on the shelf to open today, and why. Mirrors BrewCurve/Analysis/DailyBean.swift and
 * web/src/analysis/dailyBean.ts: same weights, same texts.
 */
object DailyBean {
    data class Pick(val bean: Bean, val reasons: List<String>)

    private const val DAY = 86_400_000L
    private val decafWords = Regex("decaf|entkoffein|koffeinfrei", RegexOption.IGNORE_CASE)

    /**
     * The beans worth brewing now, the best first. Empty without a real choice (fewer than two bags with enough left).
     * Beans that still rest are never offered.
     */
    fun picks(beans: List<Bean>, brews: List<Brew>, espresso: Boolean, now: ZonedDateTime = ZonedDateTime.now()): List<Pick> {
        val history = brews.sortedByDescending { it.date }
        val dose = history.firstOrNull { it.isEspresso == espresso && it.dose > 0 }?.dose ?: if (espresso) 18.0 else 15.0
        val shelf = beans.filter { !it.isArchived && it.remaining >= dose }
        if (shelf.size < 2) return emptyList()

        val beanOf = beans.associateBy { it.id }
        val recent = history.mapNotNull { beanOf[it.beanId] }
        val last = recent.firstOrNull()
        val sameBean = recent.takeWhile { it.id == last?.id }.size
        val sameProcess = recent.takeWhile { it.process == last?.process }.size
        val millis = now.toInstant().toEpochMilli()
        val weekend = now.dayOfWeek == DayOfWeek.SATURDAY || now.dayOfWeek == DayOfWeek.SUNDAY

        val ready = shelf.filter { bean -> bean.daysOffRoast(millis)?.let { BeanAge.phase(it) != BeanAge.Phase.RESTING } ?: true }
        return ready.map { bean ->
            val reasons = mutableListOf<Pair<Int, String>>()
            var score = 0
            fun add(weight: Int, text: String? = null) {
                score += weight
                if (text != null) reasons += weight to text
            }

            val cups = history.filter { it.beanId == bean.id }
            val decaf = decafWords.containsMatchIn("${bean.name} ${bean.varietal} ${bean.tastingNotes} ${bean.notes}")
            if (decaf && now.hour >= 17) add(60, tr("Decaf for the evening")) else if (decaf) add(-30)

            if (bean.remaining < dose * 2) add(45, tr("Enough for one last cup"))
            bean.daysOffRoast(millis)?.let { days ->
                when {
                    BeanAge.phase(days) == BeanAge.Phase.OLD -> add(35, tr("Drink it soon, {n} days off roast", "n" to days))
                    days < BeanAge.REST_DAYS + 7 -> add(40, tr("Rested {n} days, ready now", "n" to days))
                    else -> add(25, tr("In its prime, {n} days off roast", "n" to days))
                }
            }

            if (cups.isEmpty()) {
                add(if (weekend) 45 else 30, if (weekend) tr("Weekend, time to open a new one") else tr("You haven't tried it yet"))
            } else {
                val ago = (millis - cups.first().date) / DAY
                if (ago >= 7) add(20, tr("You last had it {n} days ago", "n" to ago))
            }

            if (last != null) {
                if (bean.id == last.id) add(-40)
                else if (sameProcess >= 3 && bean.process != last.process && last.process != ProcessMethod.OTHER) {
                    add(40, when (last.process) {
                        ProcessMethod.WASHED -> tr("A change after {n} washed coffees", "n" to sameProcess)
                        ProcessMethod.NATURAL -> tr("A change after {n} natural coffees", "n" to sameProcess)
                        ProcessMethod.HONEY -> tr("A change after {n} honey coffees", "n" to sameProcess)
                        ProcessMethod.ANAEROBIC -> tr("A change after {n} anaerobic coffees", "n" to sameProcess)
                        ProcessMethod.OTHER -> null
                    })
                } else if (sameBean >= 3) add(30, tr("A change after {n} cups of {bean}", "n" to sameBean, "bean" to last.name))
            }

            val rated = cups.map { it.score }.filter { it > 0 }
            val average = if (rated.isEmpty()) 0.0 else rated.average()
            if (bean.verdict == BeanVerdict.STANDOUT || (rated.size >= 2 && average >= 4.3)) {
                add(20, if (rated.isEmpty()) tr("One of your best") else tr("One of your best, {stars} stars", "stars" to num1(average)))
            } else if (bean.buyAgain == BuyAgain.NO || (rated.size >= 2 && average < 2.8)) add(-25)

            val here = cups.count { it.isEspresso == espresso }
            if (cups.size >= 2 && here == 0) add(-30)
            else if (here == 0 && bean.roastLevel == (if (espresso) RoastLevel.LIGHT else RoastLevel.DARK)) add(-15)
            if (!weekend && now.hour in 5..9 && here >= 2 && average >= 3.5) add(12, tr("Dialed in, quick for the morning"))

            score to Pick(bean, reasons.sortedByDescending { it.first }.take(2).map { it.second })
        }
            .filter { (score, pick) -> score > 0 && pick.reasons.isNotEmpty() }
            .sortedWith(compareByDescending<Pair<Int, Pick>> { it.first }.thenBy { it.second.bean.displayName })
            .map { it.second }
    }

    /** "2026-12-24#1": a pick stays taken or dismissed until the next cup or the next day. */
    fun moment(brews: List<Brew>, now: ZonedDateTime = ZonedDateTime.now()): String {
        val day = now.toLocalDate()
        return "$day#${brews.count { Instant.ofEpochMilli(it.date).atZone(ZoneId.systemDefault()).toLocalDate() == day }}"
    }
}
