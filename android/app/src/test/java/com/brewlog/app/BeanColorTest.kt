package com.brewlog.app

import com.brewlog.app.analysis.BeanColor
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** The same pictures as BeanColorTests.swift: 20 × 20 pixels, the inner 10 × 10 in another color. */
class BeanColorTest {
    private fun found(middle: Int, rim: Int): Int? = BeanColor.prominent(
        IntArray(400) { if (it % 20 in 5..14 && it / 20 in 5..14) middle else rim }, 20, 20,
    )

    @Test fun theBagBeatsTheTable() {
        assertEquals("a pink bag on a wooden table", 0xE02890, found(0xE02890, 0x9C7A58))
        assertEquals(0x2060D0, found(0x2060D0, 0xFFFFFF))
    }

    @Test fun darkColorsAreBrightened() = assertEquals(0x189E18, found(0x004000, 0x101010))

    @Test fun aBagWithoutColorHasNone() {
        assertNull(found(0xFFFFFF, 0x303030))
        assertNull(BeanColor.prominent(IntArray(0), 0, 0))
    }
}
