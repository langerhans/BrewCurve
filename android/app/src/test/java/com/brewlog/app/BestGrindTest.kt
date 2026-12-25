package com.brewlog.app

import com.brewlog.app.analysis.BestGrind
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.GrindUnit
import com.brewlog.app.domain.GrinderSpec
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Same scenarios as BestGrindTests.swift. */
class BestGrindTest {
    private val clicks = GrinderSpec()

    private fun cup(grind: Double?, stars: Double, date: Long = 0, grinder: String = "C40", spec: GrinderSpec = clicks) =
        Brew(date = date, grinderId = grinder, grinderName = grinder, grinderSpec = spec, grindValue = grind).withScore(stars)

    @Test fun theBestAverageWins() {
        val result = BestGrind.results(listOf(cup(24.0, 3.0), cup(22.0, 5.0), cup(22.0, 4.0), cup(20.0, 4.0))).single()
        assertEquals(listOf(20.0, 22.0, 24.0), result.settings.map { it.grind })
        assertEquals(BestGrind.Setting(22.0, 4.5, 2), result.best)
        assertEquals(4, result.cups)
    }

    @Test fun aTieGoesToMoreCupsThenToTheLastOne() {
        assertEquals(24.0, BestGrind.results(listOf(cup(22.0, 4.0, 9), cup(24.0, 4.0, 1), cup(24.0, 4.0, 2))).single().best.grind, 0.0)
        assertEquals(22.0, BestGrind.results(listOf(cup(24.0, 4.0, 1), cup(22.0, 4.0, 9), cup(20.0, 2.0, 5))).single().best.grind, 0.0)
    }

    @Test fun tooLittleSaysNothing() {
        assertTrue(BestGrind.results(listOf(cup(22.0, 4.0), cup(24.0, 3.0))).isEmpty())
        assertTrue(BestGrind.results(listOf(cup(22.0, 4.0), cup(22.0, 3.0), cup(22.0, 5.0))).isEmpty())
        // Not rated, or without a number for the grind.
        assertTrue(BestGrind.results(listOf(cup(22.0, 4.0), cup(24.0, 3.0), cup(26.0, 0.0), cup(null, 5.0))).isEmpty())
    }

    @Test fun everyGrinderAndUnitCountsForItself() {
        val microns = GrinderSpec(unit = GrindUnit.MICRONS)
        val c40 = listOf(cup(20.0, 3.0), cup(22.0, 4.0), cup(24.0, 3.0))
        val ode = listOf(cup(4.0, 3.0, grinder = "Ode"), cup(5.0, 5.0, grinder = "Ode"), cup(6.0, 3.0, grinder = "Ode"), cup(6.0, 3.0, grinder = "Ode"))
        val other = listOf(cup(600.0, 5.0, spec = microns))
        assertEquals(listOf("Ode" to 5.0, "C40" to 22.0), BestGrind.results(c40 + ode + other).map { it.grinderName to it.best.grind })
    }
}
