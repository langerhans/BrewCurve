package com.brewlog.app.ui

import com.brewlog.app.domain.appLocale
import com.brewlog.app.domain.tr
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit

/** The journal by time: Today, Yesterday, Last 7 days, then month by month (same as iOS). */
object JournalSections {
    /** Expects the items newest first and keeps their order. */
    fun <T> group(items: List<T>, today: LocalDate = LocalDate.now(), date: (T) -> LocalDate): Map<String, List<T>> =
        items.groupBy { title(date(it), today) }

    fun title(date: LocalDate, today: LocalDate): String {
        val days = ChronoUnit.DAYS.between(date, today)
        return when {
            days <= 0 -> tr("Today")
            days == 1L -> tr("Yesterday")
            days < 7 -> tr("Last 7 days")
            else -> date.format(DateTimeFormatter.ofPattern(if (date.year == today.year) "MMMM" else "MMMM yyyy", appLocale()))
        }
    }

    /** Cups per day over the last seven days, oldest first, today last. */
    fun lastWeek(dates: List<LocalDate>, today: LocalDate = LocalDate.now()): List<Pair<LocalDate, Int>> =
        (6 downTo 0).map { back -> today.minusDays(back.toLong()).let { day -> day to dates.count { it == day } } }

    fun day(millis: Long): LocalDate = Instant.ofEpochMilli(millis).atZone(ZoneId.systemDefault()).toLocalDate()
}
