package com.brewlog.app

import com.brewlog.app.domain.Season
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.LocalDate

/** The same dates as SeasonTests.swift and web/tests/season.test.ts. */
class SeasonTest {
    private fun on(date: String) = Season.on(LocalDate.parse(date))
    private fun Season.wishOn(date: String) = wish(LocalDate.parse(date))

    @Test fun easter() {
        assertEquals(
            listOf("2024-03-31", "2025-04-20", "2026-04-05", "2027-03-28", "2028-04-16", "2038-04-25"),
            listOf(2024, 2025, 2026, 2027, 2028, 2038).map { Season.easterSunday(it).toString() },
        )
    }

    @Test fun followsTheDate() {
        val expected = mapOf(
            "2026-11-30" to Season.AUTUMN, "2026-12-01" to Season.CHRISTMAS, "2026-12-26" to Season.CHRISTMAS, "2026-12-27" to Season.WINTER,
            "2026-12-31" to Season.NEW_YEAR, "2027-01-01" to Season.NEW_YEAR, "2027-01-02" to Season.WINTER, "2027-02-03" to Season.WINTER,
            "2027-02-04" to Season.CARNIVAL, "2027-02-09" to Season.CARNIVAL, "2027-02-10" to Season.WINTER, "2027-02-14" to Season.VALENTINE,
            "2027-03-20" to Season.SPRING, "2027-03-21" to Season.EASTER, "2027-03-29" to Season.EASTER, "2027-03-30" to Season.SPRING,
            "2027-06-01" to Season.SUMMER, "2027-10-01" to Season.COFFEE_DAY, "2027-10-24" to Season.HALLOWEEN, "2027-11-01" to Season.AUTUMN,
            "2026-02-14" to Season.VALENTINE, "2026-02-13" to Season.CARNIVAL,
        )
        assertEquals(expected, expected.mapValues { on(it.key) })
    }

    @Test fun wishesOnlyOnTheFeastItself() {
        assertNull(Season.CHRISTMAS.wishOn("2026-12-23"))
        assertEquals("Merry Christmas", Season.CHRISTMAS.wishOn("2026-12-24"))
        assertEquals("New Year's Eve", Season.NEW_YEAR.wishOn("2026-12-31"))
        assertEquals("Happy New Year", Season.NEW_YEAR.wishOn("2027-01-01"))
        assertNull(Season.EASTER.wishOn("2027-03-27"))
        assertEquals("Happy Easter", Season.EASTER.wishOn("2027-03-28"))
        assertEquals("Happy Halloween", Season.HALLOWEEN.wish(null))
        assertNull(Season.WINTER.wish(null))
    }
}
