package com.brewlog.app

import com.brewlog.app.ui.JournalSections
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.LocalDate

class JournalSectionsTest {
    private val today = LocalDate.of(2026, 3, 2)

    @Test fun groupsByTime() {
        val days = listOf(0L, 0L, 1L, 6L, 7L, 30L, 120L).map { today.minusDays(it) }
        val groups = JournalSections.group(days, today) { it }
        assertEquals(listOf("Today", "Yesterday", "Last 7 days", "February", "January", "November 2025"), groups.keys.toList())
        assertEquals(2, groups.getValue("Today").size)
    }

    @Test fun lastWeekEndsToday() {
        val week = JournalSections.lastWeek(listOf(today, today, today.minusDays(6), today.minusDays(7)), today)
        assertEquals(listOf(1, 0, 0, 0, 0, 0, 2), week.map { it.second })
        assertEquals(today, week.last().first)
    }
}
