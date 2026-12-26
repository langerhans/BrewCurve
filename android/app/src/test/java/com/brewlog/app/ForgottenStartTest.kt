package com.brewlog.app

import com.brewlog.app.brewing.BrewPhase
import com.brewlog.app.brewing.ForgottenStart
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ForgottenStartTest {
    private val limit = ForgottenStart.LIMIT_MS
    private val watch = ForgottenStart()
    private fun isOver(at: Long, inFront: Boolean = false, phase: BrewPhase = BrewPhase.ARMED, weight: Double = 0.0) =
        watch.isOver(at, inFront, phase, weight)

    @Test
    fun `ends after the limit out of sight`() {
        assertFalse(isOver(0, inFront = true))
        assertFalse(isOver(limit - 1))
        assertTrue(isOver(limit))
    }

    @Test
    fun `counts from the last look, the last step and the last change on the scale`() {
        assertFalse(isOver(0))
        assertFalse(isOver(limit, inFront = true))
        assertFalse(isOver(2 * limit - 1))
        assertFalse(isOver(2 * limit, phase = BrewPhase.DOSING))
        assertFalse(isOver(3 * limit, phase = BrewPhase.DOSING, weight = 15.0))
        assertTrue(isOver(4 * limit, phase = BrewPhase.DOSING, weight = 15.0))
    }

    @Test
    fun `a drifting scale is nobody at the scale`() {
        assertFalse(isOver(0))
        assertFalse(isOver(limit / 2, weight = 1.2))
        assertTrue(isOver(limit, weight = 2.4))
    }

    @Test
    fun `a running brew is never forgotten`() {
        assertFalse(isOver(0, phase = BrewPhase.BREWING))
        assertFalse(isOver(3 * limit, phase = BrewPhase.BREWING))
    }
}
