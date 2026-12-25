package com.brewlog.app

import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.BeanAge
import com.brewlog.app.domain.BeanAge.Phase
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.LocalDateTime
import java.time.ZoneId

/** The same days as web/tests/beanAge.test.ts and BeanAgeTests in WidgetStatsTests.swift. */
class BeanAgeTest {
    @Test fun restsForTwoWeeksAndIsInItsPrimeUntilSix() {
        assertEquals(listOf(Phase.RESTING, Phase.RESTING, Phase.PRIME, Phase.PRIME, Phase.OLD), listOf(0, 13, 14, 42, 43).map(BeanAge::phase))
    }

    @Test fun countsDownToTheDayTheBeansAreReady() {
        assertEquals(listOf("Ready in 14 days", "Ready in 9 days", "Ready tomorrow", "14 d off roast", "50 d off roast"),
            listOf(0, 5, 13, 14, 50).map(BeanAge::text))
        assertEquals(listOf("Ready in 9 d", "Ready in 1 d", "14 d"), listOf(5, 13, 14).map(BeanAge::short))
        assertEquals(listOf("Best from Jan 4, two weeks after roasting", "Rested and in its prime", "Past its prime, drink it soon"),
            listOf(5, 20, 50).map { BeanAge.rest(it, "Jan 4") })
    }

    /** Roasted yesterday evening is one day off roast in the morning, on every phone. */
    @Test fun countsDaysOnTheCalendar() {
        val zone = ZoneId.systemDefault()
        fun at(day: Int, hour: Int) = LocalDateTime.of(2026, 3, day, hour, 0).atZone(zone).toInstant().toEpochMilli()
        val bean = Bean(roastDate = at(10, 20))
        assertEquals(listOf(0, 1, 1, 2), listOf(at(10, 23), at(11, 7), at(11, 22), at(12, 0)).map { bean.daysOffRoast(it) })
    }

    @Test fun stopsCountingOnceFrozenAndKeepsTheAgeOfTheCupsBefore() {
        val day = 86_400_000L
        val now = System.currentTimeMillis()
        val bean = Bean(name = "Guji", roastDate = now - 60 * day, frozenAt = now - 30 * day)
        assertEquals(listOf(null, 29), listOf(bean.daysOffRoast(now), bean.daysOffRoast(now - 31 * day)))
        assertEquals(listOf("Frozen", "60 d off roast", "Frozen"),
            listOf(bean, bean.copy(frozenAt = null), Bean(frozenAt = now)).map { it.ageText })
    }
}
