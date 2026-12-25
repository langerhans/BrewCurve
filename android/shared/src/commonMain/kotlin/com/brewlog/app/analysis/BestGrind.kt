package com.brewlog.app.analysis

import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.GrinderSpec
import com.brewlog.app.domain.roundHalfAway

/**
 * Which grind of a coffee tasted best so far, from its rated brews: one result per grinder, pour-over and espresso apart.
 * Same rules as `BestGrind` on iOS.
 */
object BestGrind {
    /** Fewer rated cups, or all at one setting, say nothing about the grind. */
    const val MIN_CUPS = 3
    const val MIN_SETTINGS = 2

    /** All rated cups at one setting. */
    data class Setting(val grind: Double, val score: Double, val cups: Int)

    data class Result(
        val grinderName: String,
        val spec: GrinderSpec,
        val espresso: Boolean,
        /** From the lowest to the highest number on the grinder. */
        val settings: List<Setting>,
        val best: Setting,
    ) {
        val cups: Int get() = settings.sumOf { it.cups }
    }

    private data class Key(val grinder: String, val unit: String, val espresso: Boolean)

    /** The grinder with the most rated cups first. */
    fun results(brews: List<Brew>): List<Result> = brews
        .filter { it.score > 0 && it.grindValue != null }
        .sortedByDescending { it.date }
        .groupBy { Key(it.grinderId ?: it.grinderName, (it.grinderSpec ?: GrinderSpec()).unit.name, it.isEspresso) }
        .values
        .mapNotNull(::result)
        .sortedByDescending { it.cups }

    /** [brews] of one grinder, newest first. */
    private fun result(brews: List<Brew>): Result? {
        val settings = brews.groupBy { roundHalfAway((it.grindValue ?: 0.0) * 100) }
            .map { (hundredths, cups) -> Setting(hundredths / 100, cups.sumOf { it.score } / cups.size, cups.size) }
        if (brews.size < MIN_CUPS || settings.size < MIN_SETTINGS) return null
        // The best average, then the setting confirmed by more cups, then the one used last (the first in the list).
        val best = settings.maxWithOrNull(compareBy<Setting> { roundHalfAway(it.score * 10) }.thenBy { it.cups }) ?: return null
        val newest = brews.first()
        return Result(newest.grinderName, newest.grinderSpec ?: GrinderSpec(), newest.isEspresso, settings.sortedBy { it.grind }, best)
    }
}
