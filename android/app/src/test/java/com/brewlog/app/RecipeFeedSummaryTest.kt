package com.brewlog.app

import com.brewlog.app.data.RecipeFeed
import org.junit.Assert.assertEquals
import org.junit.Test

class RecipeFeedSummaryTest {
    private val presets by lazy { bundledRecipes() }

    @Test fun checkNowSaysWhatItFound() {
        val a = presets[0]
        val dak = presets.first { it.id == "dak-coffee-filter" }
        val other = presets[1]
        assertEquals("No new recipes", RecipeFeed.checkSummary(listOf(a), listOf(a)))
        assertEquals("1 new recipe found: DAK Coffee", RecipeFeed.checkSummary(listOf(a), listOf(a, dak)))
        assertEquals("2 new recipes found: DAK Coffee, ${other.name} · 1 recipe updated",
            RecipeFeed.checkSummary(listOf(a), listOf(a.copy(name = "A v2"), dak, other)))
    }
}
