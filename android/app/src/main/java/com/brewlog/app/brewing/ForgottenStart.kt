package com.brewlog.app.brewing

import kotlin.math.abs

/**
 * Notices a brew that was prepared and then forgotten: out of sight for [LIMIT_MS] and nothing happened. Without an end it would
 * keep the app and the scale connection busy, and the next cup put on the scale would be brewed and saved.
 */
class ForgottenStart {
    private var since: Long? = null
    private var phase = BrewPhase.PREPARING
    private var weight = 0.0

    fun isOver(nowMs: Long, inFront: Boolean, phase: BrewPhase, weight: Double): Boolean {
        val since = since
        if (since == null || inFront || phase != this.phase || abs(weight - this.weight) >= MIN_CHANGE) {
            this.since = nowMs
            this.phase = phase
            this.weight = weight
            return false
        }
        return phase != BrewPhase.BREWING && nowMs - since >= LIMIT_MS
    }

    companion object {
        const val LIMIT_MS = 15 * 60_000L
        /** Grams. Less is a scale that drifts, not somebody at it. */
        private const val MIN_CHANGE = 5.0
    }
}
