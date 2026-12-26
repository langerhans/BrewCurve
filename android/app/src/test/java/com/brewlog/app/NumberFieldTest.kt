package com.brewlog.app

import com.brewlog.app.ui.screens.numberText
import com.brewlog.app.ui.screens.parseNumber
import org.junit.Assert.assertEquals
import org.junit.Test

/** Typing into a number field: the text is only rewritten when the value behind it changes to another number. */
class NumberFieldTest {
    /** The text after typing [keys] one by one into an emptied field, as NumberField does it. */
    private fun type(keys: String, decimals: Int = 1, range: ClosedFloatingPointRange<Double> = 0.0..1000.0) =
        keys.fold("") { text, key -> (text + key).let { numberText(it, parseNumber(it)?.coerceIn(range), decimals, range.start) } }

    @Test fun decimalsCanBeTyped() {
        assertEquals("18.5", type("18.5"))
        assertEquals("18,5", type("18,5"))
        assertEquals("7.25", type("7.25", decimals = 2))
        assertEquals("0.05", type("0.05", decimals = 2))
    }

    @Test fun aNumberMayStartBelowTheRange() {
        assertEquals("0.25", type("0.25", decimals = 2, range = 0.01..100.0))
        assertEquals("250", type("250", decimals = 0, range = 10.0..3000.0))
        // Left like that, it becomes the smallest one allowed; too much is cut right away.
        assertEquals("10", numberText("2", 10.0, 0))
        assertEquals("100", type("250", range = 0.0..100.0))
    }

    @Test fun aValueFromOutsideReplacesTheText() {
        assertEquals("20", numberText("18.", 20.0, 1))
        assertEquals("7.25", numberText("", 7.25, 2))
        assertEquals("", numberText("18", null, 1))
    }
}
