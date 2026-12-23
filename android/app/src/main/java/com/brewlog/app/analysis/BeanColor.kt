package com.brewlog.app.analysis

import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** The color that stands for a bag: the strongest one in its photo. Mirrors BrewCurve/Analysis/BeanColor.swift. */
object BeanColor {
    /**
     * 0xRRGGBB from (A)RGB pixels, null for a photo without real color (a white, grey or black bag).
     * The middle counts more than the rim, where the table is. Kept bright enough for both appearances.
     */
    fun prominent(pixels: IntArray, width: Int, height: Int): Int? {
        if (width <= 0 || height <= 0 || pixels.size < width * height) return null
        val bins = 24
        val weights = DoubleArray(bins)
        val sums = Array(bins) { DoubleArray(3) }
        for (y in 0 until height) for (x in 0 until width) {
            val pixel = pixels[y * width + x]
            val color = hsv((pixel shr 16 and 255) / 255.0, (pixel shr 8 and 255) / 255.0, (pixel and 255) / 255.0)
            if (color[1] < 0.25 || color[2] < 0.15) continue
            val dx = (x + 0.5) / width * 2 - 1
            val dy = (y + 0.5) / height * 2 - 1
            val middle = max(0.1, 1 - (dx * dx + dy * dy) * 0.6)
            val weight = color[1] * color[1] * color[2] * middle
            val bin = min((color[0] * bins).toInt(), bins - 1)
            weights[bin] += weight
            for (i in 0..2) sums[bin][i] += color[i] * weight
        }
        if (weights.sum() / (width * height) < 0.015) return null
        // Neighbouring hues belong together: a red bag lies on both sides of a border.
        val best = (0 until bins).filter { weights[it] > 0 }
            .maxByOrNull { weights[it] + 0.5 * (weights[(it + 1) % bins] + weights[(it + bins - 1) % bins]) } ?: return null
        val (h, s, v) = sums[best].map { it / weights[best] }
        return hex(h, s.coerceIn(0.45, 0.85), v.coerceIn(0.62, 0.92))
    }

    private fun hsv(r: Double, g: Double, b: Double): DoubleArray {
        val high = max(r, max(g, b))
        val span = high - min(r, min(g, b))
        if (span <= 0) return doubleArrayOf(0.0, 0.0, high)
        var hue = when (high) {
            r -> (g - b) / span
            g -> (b - r) / span + 2
            else -> (r - g) / span + 4
        }
        if (hue < 0) hue += 6
        return doubleArrayOf(hue / 6, span / high, high)
    }

    private fun hex(h: Double, s: Double, v: Double): Int {
        fun channel(offset: Int): Int {
            val k = (offset + h * 6) % 6
            return ((v - v * s * max(0.0, min(k, min(4 - k, 1.0)))) * 255).roundToInt()
        }
        return (channel(5) shl 16) or (channel(3) shl 8) or channel(1)
    }
}
