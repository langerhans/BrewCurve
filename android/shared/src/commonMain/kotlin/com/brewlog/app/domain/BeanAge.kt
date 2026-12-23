package com.brewlog.app.domain

/**
 * How far a coffee is after roasting. Beans give off gas first and taste best from two weeks on. The same days and words
 * as web/src/domain/beanAge.ts and ActivityShared/BeanAge.swift.
 */
object BeanAge {
    const val REST_DAYS = 14

    /** Six weeks: from then on the aroma fades. */
    const val PRIME_DAYS = 42

    enum class Phase { RESTING, PRIME, OLD }

    fun phase(days: Int): Phase = when {
        days < REST_DAYS -> Phase.RESTING
        days <= PRIME_DAYS -> Phase.PRIME
        else -> Phase.OLD
    }

    /** "Ready in 9 days" while the beans rest, then "16 d off roast". */
    fun text(days: Int): String = when {
        phase(days) != Phase.RESTING -> tr("{n} d off roast", "n" to days)
        days == REST_DAYS - 1 -> tr("Ready tomorrow")
        else -> tr("Ready in {n} days", "n" to REST_DAYS - days)
    }

    /** For a small label: "Ready in 9 d", then "16 d". */
    fun short(days: Int): String = if (phase(days) == Phase.RESTING) tr("Ready in {n} d", "n" to REST_DAYS - days) else tr("{n} d", "n" to days)

    /** One line on where the beans stand. [ready] = the day they have rested for two weeks, written out. */
    fun rest(days: Int, ready: String): String = when (phase(days)) {
        Phase.RESTING -> tr("Best from {ready}, two weeks after roasting", "ready" to ready)
        Phase.PRIME -> tr("Rested and in its prime")
        Phase.OLD -> tr("Past its prime, drink it soon")
    }
}
