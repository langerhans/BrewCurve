package com.brewlog.app.domain

import java.time.LocalDate
import java.time.temporal.ChronoUnit

private val confetti = listOf("bit_confetti1", "bit_confetti2", "bit_confetti3")

/**
 * Which festive look the app wears on a day: feasts first (movable ones follow Easter), else the season.
 * Mirrors BrewCurve/App/Season.swift and web/src/domain/season.ts.
 *
 * @param shows when it shows, for the settings.
 * @param hat drawing in art/season, like [falling] (what drifts down behind the cards; empty: nothing falls) and
 *   [burst] (what flies out of a tapped title).
 */
enum class Season(
    val raw: String, val title: String, val shows: String, val hat: String,
    val falling: List<String>, val burst: List<String>, val snow: Boolean = false,
) {
    CHRISTMAS("christmas", "Christmas", "1–26 December", "hat_santa",
        listOf("bit_snow", "bit_snow", "bit_flake"), listOf("bit_flake", "bit_star", "bit_snow"), snow = true),
    NEW_YEAR("newYear", "New Year", "31 December and 1 January", "hat_party", confetti, listOf("bit_star") + confetti),
    WINTER("winter", "Winter", "December to February", "hat_beanie",
        listOf("bit_snow", "bit_snow", "bit_flake"), listOf("bit_flake", "bit_snow"), snow = true),
    CARNIVAL("carnival", "Carnival", "Thursday to Tuesday before Ash Wednesday", "hat_jester", confetti, confetti),
    VALENTINE("valentine", "Valentine's Day", "14 February", "hat_hearts", listOf("bit_heart"), listOf("bit_heart")),
    SPRING("spring", "Spring", "March to May", "hat_blossom", listOf("bit_petal"), listOf("bit_petal")),
    EASTER("easter", "Easter", "Palm Sunday to Easter Monday", "hat_bunny", listOf("bit_petal"), listOf("bit_egg", "bit_petal")),
    SUMMER("summer", "Summer", "June to August", "hat_straw", emptyList(), listOf("bit_ice")),
    COFFEE_DAY("coffeeDay", "International Coffee Day", "1 October", "hat_crown", listOf("bit_bean"), listOf("bit_bean", "bit_star")),
    AUTUMN("autumn", "Autumn", "September to November", "hat_leaf",
        listOf("bit_leaf_red", "bit_leaf_gold"), listOf("bit_leaf_red", "bit_leaf_gold")),
    HALLOWEEN("halloween", "Halloween", "24–31 October", "hat_witch", listOf("bit_bat", "bit_leaf_gold"), listOf("bit_bat"));

    /** The wish that replaces "Good morning" on the feast itself. [date] null: the look was picked by hand. */
    fun wish(date: LocalDate?): String? {
        val day = date?.dayOfMonth
        return when (this) {
            CHRISTMAS -> "Merry Christmas".takeIf { day == null || day >= 24 }
            NEW_YEAR -> if (day == 31) "New Year's Eve" else "Happy New Year"
            CARNIVAL -> "Happy Carnival"
            VALENTINE -> "Happy Valentine's"
            EASTER -> "Happy Easter".takeIf { date == null || fromEaster(date) >= 0 }
            COFFEE_DAY -> "Happy Coffee Day"
            HALLOWEEN -> "Happy Halloween".takeIf { day == null || day == 31 }
            WINTER, SPRING, SUMMER, AUTUMN -> null
        }
    }

    companion object {
        fun fromRaw(raw: String?): Season? = entries.firstOrNull { it.raw == raw }

        /** Easter Sunday (Gregorian). */
        fun easterSunday(year: Int): LocalDate {
            val a = year % 19
            val b = year / 100
            val c = year % 100
            val h = (19 * a + b - b / 4 - (b - (b + 8) / 25 + 1) / 3 + 15) % 30
            val l = (32 + 2 * (b % 4) + 2 * (c / 4) - h - c % 4) % 7
            val m = (a + 11 * h + 22 * l) / 451
            val n = h + l - 7 * m + 114
            return LocalDate.of(year, n / 31, n % 31 + 1)
        }

        /** Days from Easter Sunday of the same year; negative before it. */
        private fun fromEaster(date: LocalDate): Long = ChronoUnit.DAYS.between(easterSunday(date.year), date)

        fun on(date: LocalDate): Season {
            val month = date.monthValue
            val day = date.dayOfMonth
            val easter = fromEaster(date)
            return when {
                (month == 12 && day == 31) || (month == 1 && day == 1) -> NEW_YEAR
                month == 12 && day <= 26 -> CHRISTMAS
                month == 2 && day == 14 -> VALENTINE
                easter in -52..-47 -> CARNIVAL
                easter in -7..1 -> EASTER
                month == 10 && day == 1 -> COFFEE_DAY
                month == 10 && day >= 24 -> HALLOWEEN
                month == 12 || month <= 2 -> WINTER
                month <= 5 -> SPRING
                month <= 8 -> SUMMER
                else -> AUTUMN
            }
        }
    }
}
