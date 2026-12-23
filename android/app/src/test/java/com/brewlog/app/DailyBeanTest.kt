package com.brewlog.app

import com.brewlog.app.analysis.DailyBean
import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.BrewMethod
import com.brewlog.app.domain.ProcessMethod
import com.brewlog.app.domain.Recipe
import com.brewlog.app.domain.RoastLevel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.ZoneId
import java.time.ZonedDateTime

/** The same shelves as DailyBeanTests.swift and web/tests/dailyBean.test.ts. */
class DailyBeanTest {
    private fun at(day: Int, hour: Int) = ZonedDateTime.of(2026, 12, day, hour, 0, 0, 0, ZoneId.systemDefault())
    /** A Wednesday morning. */
    private val morning = at(23, 8)
    private fun ago(days: Int) = morning.toInstant().toEpochMilli() - days * 86_400_000L

    private fun bean(name: String, off: Int? = null, remaining: Double = 250.0, process: ProcessMethod = ProcessMethod.WASHED,
                     roast: RoastLevel = RoastLevel.LIGHT, archived: Boolean = false) =
        Bean(id = name, name = name, process = process, roastLevel = roast, remaining = remaining, isArchived = archived, roastDate = off?.let(::ago))

    private fun brew(bean: String, days: Int, score: Double = 0.0, espresso: Boolean = false) =
        Brew(id = "$bean-$days", date = ago(days), beanId = bean, dose = 15.0, recipe = Recipe(method = if (espresso) BrewMethod.ESPRESSO else BrewMethod.V60)).withScore(score)

    private fun picks(beans: List<Bean>, brews: List<Brew>, now: ZonedDateTime = morning) = DailyBean.picks(beans, brews, espresso = false, now)

    @Test fun needsAChoice() {
        assertTrue(picks(listOf(bean("a")), emptyList()).isEmpty())
        assertTrue(picks(listOf(bean("a"), bean("b", remaining = 10.0)), emptyList()).isEmpty())
        assertTrue(picks(listOf(bean("a"), bean("b", archived = true)), emptyList()).isEmpty())
    }

    @Test fun aChangeAfterTheSameProcessOrBag() {
        val found = picks(listOf(bean("Guji"), bean("Yirga"), bean("Cake", process = ProcessMethod.HONEY)),
            listOf(brew("Guji", 1), brew("Yirga", 2), brew("Guji", 3), brew("Cake", 5)))
        assertEquals("Cake", found.first().bean.id)
        assertEquals(listOf("A change after 3 washed coffees"), found.first().reasons)
        val same = picks(listOf(bean("Guji"), bean("Yirga")), listOf(brew("Guji", 1), brew("Guji", 2), brew("Guji", 3), brew("Yirga", 4)))
        assertEquals(listOf("A change after 3 cups of Guji"), same.first().reasons)
    }

    @Test fun emptiesABag() {
        val beans = listOf(bean("rest", 25, remaining = 20.0), bean("open", 25))
        val found = picks(beans, beans.map { brew(it.id, 2) })
        assertEquals("rest", found.first().bean.id)
        assertEquals(listOf("Enough for one last cup", "In its prime, 25 days off roast"), found.first().reasons)
    }

    @Test fun waitsUntilBeansHaveRestedForTwoWeeks() {
        val found = picks(listOf(bean("soon", 13, remaining = 20.0), bean("ready", 14), bean("prime", 30)), emptyList())
        assertEquals(listOf("ready", "prime"), found.map { it.bean.id })
        assertEquals(listOf("Rested 14 days, ready now", "You haven't tried it yet"), found.first().reasons)
        assertTrue(picks(listOf(bean("a", 2), bean("b", 9)), emptyList()).isEmpty())
        // Frozen: the roast date says nothing.
        val frozen = picks(listOf(bean("a", 2).copy(frozenAt = ago(1)), bean("b", 90).copy(frozenAt = ago(60))), emptyList())
        assertEquals(List(2) { listOf("You haven't tried it yet") }, frozen.map { it.reasons })
    }

    @Test fun hurriesWithOldBeans() {
        val found = picks(listOf(bean("old", 45), bean("now", 25)), listOf(brew("now", 1), brew("old", 12)))
        assertEquals(listOf("Drink it soon, 45 days off roast", "You last had it 12 days ago"), found.first().reasons)
    }

    @Test fun opensANewBagOnTheWeekend() {
        val beans = listOf(bean("new"), bean("known"))
        assertEquals(listOf("Weekend, time to open a new one"), picks(beans, listOf(brew("known", 1)), at(26, 10)).first().reasons)
        assertEquals(listOf("You haven't tried it yet"), picks(beans, listOf(brew("known", 1))).first().reasons)
    }

    @Test fun decafInTheEvening() {
        val beans = listOf(bean("Night Decaf"), bean("Guji", 25), bean("Yirga", 25))
        val brews = listOf(brew("Guji", 1), brew("Night Decaf", 2), brew("Yirga", 3))
        assertEquals("Night Decaf", picks(beans, brews, at(23, 20)).first().bean.id)
        assertFalse(picks(beans, brews).any { it.bean.id == "Night Decaf" })
    }

    @Test fun favouritesAndNoEspressoBeansForFilter() {
        val found = picks(listOf(bean("best"), bean("meh"), bean("last")), listOf(brew("last", 1), brew("best", 2, 5.0), brew("best", 3, 4.5),
            brew("meh", 4, 2.0), brew("meh", 5, 2.0)))
        assertEquals(listOf("best"), found.map { it.bean.id })
        assertEquals(listOf("One of your best, 4.8 stars", "Dialed in, quick for the morning"), found.first().reasons)
        val filter = picks(listOf(bean("blend", 25, roast = RoastLevel.DARK), bean("filter", 25)),
            listOf(brew("blend", 2, espresso = true), brew("blend", 3, espresso = true), brew("filter", 4)))
        assertEquals("filter", filter.first().bean.id)
    }

    @Test fun startsOverAfterTheNextCupAndTheNextDay() {
        val one = listOf(brew("a", 0))
        val moment = DailyBean.moment(one, morning)
        assertEquals("2026-12-23#1", moment)
        assertNotEquals(moment, DailyBean.moment(one + brew("b", 0), morning))
        assertNotEquals(moment, DailyBean.moment(one, at(24, 8)))
    }
}
