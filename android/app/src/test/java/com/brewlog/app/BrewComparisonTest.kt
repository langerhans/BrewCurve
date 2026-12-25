package com.brewlog.app

import com.brewlog.app.analysis.BrewComparison
import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.Brew
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Same scenarios as BrewComparisonTests.swift. */
class BrewComparisonTest {
    private fun brew(id: String, date: Long = 0, bean: String? = "guji", recipe: String = "v60", stars: Double = 0.0, grind: String = "",
                     dose: Double = 15.0, water: Double = 250.0, time: Double = 180.0) =
        Brew(id = id, date = date, beanId = bean, recipeId = recipe, recipeName = recipe, grindSetting = grind, dose = dose,
            finalWeight = water, totalTime = time, waterTemp = 94.0).withScore(stars)

    private val now = brew("now", 9)

    private fun partner(vararg others: Brew) = BrewComparison.partner(now, others.toList() + now)?.id

    @Test fun theBestCupOfTheSameBeansAndRecipeComesFirst() {
        assertEquals("best", partner(brew("last", 8), brew("best", 1, stars = 4.5), brew("other", 7, recipe = "switch", stars = 5.0)))
    }

    @Test fun elseTheLastOfTheSameBeansThenOfTheSameRecipe() {
        assertEquals("beans", partner(brew("beans", 2, recipe = "switch"), brew("recipe", 8, bean = null)))
        assertEquals("recipe", partner(brew("recipe", 2, bean = null), brew("any", 8, bean = null, recipe = "switch")))
        assertEquals("any", partner(brew("any", 8, bean = null, recipe = "switch")))
        assertNull(partner())
    }

    @Test fun brewsWithoutBeansAreNotOfTheSameBeans() {
        val plain = brew("plain", bean = null)
        val others = listOf(brew("a", 1, bean = null), brew("b", 2, bean = "guji"))
        assertEquals(listOf("b", "a"), BrewComparison.candidates(plain, others).map { it.id })
    }

    @Test fun rowsShowWhatDiffers() {
        val rows = BrewComparison.rows(
            brew("a", stars = 4.5, grind = "fine", time = 180.0, water = 250.0), Bean(name = "Guji"),
            brew("b", grind = "coarse", time = 182.0, water = 260.0), Bean(name = "Guji"),
        ).associateBy { it.title }
        assertEquals(BrewComparison.Row("Rating", "4.5 ★", "", true), rows["Rating"])
        assertEquals(BrewComparison.Row("Grind", "fine", "coarse", true), rows["Grind"])
        assertEquals(BrewComparison.Row("Beans", "Guji", "Guji", false), rows["Beans"])
        assertEquals(BrewComparison.Row("Water", "250 g", "260 g", true), rows["Water"])
        // Two seconds are nothing, and what neither brew has is left out.
        assertEquals(BrewComparison.Row("Time", "3:00", "3:02", false), rows["Time"])
        assertNull(rows["Taste"])
        assertNull(rows["Extraction"])
    }
}
