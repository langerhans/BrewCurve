package com.brewlog.app

import com.brewlog.app.analysis.BestCup
import com.brewlog.app.analysis.QuickRatio
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.WeightSample
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class BestCupTest {
    private fun cup(id: String, rating: Int, date: Long, recipe: String = "v60", bean: String? = "bean", water: Double = 250.0,
                    scale: Boolean = true) =
        Brew(id = id, date = date, recipeId = recipe, beanId = bean, rating = rating, targetWater = water, usedScale = scale)

    private fun pick(brews: List<Brew>, excluding: String? = null) = BestCup.pick(brews, "v60", "bean", 250.0, excluding)?.id

    @Test fun theHighestRatingWinsThenTheMostRecent() {
        val brews = listOf(cup("old", 5, 1), cup("good", 4, 9), cup("recent", 5, 5))
        assertEquals("recent", pick(brews))
        assertEquals("old", pick(brews, excluding = "recent"))
    }

    @Test fun onlyComparableGoodCupsCount() = assertNull(
        pick(listOf(cup("a", 3, 1), cup("b", 5, 1, recipe = "switch"), cup("c", 5, 1, bean = "other"),
            cup("d", 5, 1, water = 500.0), cup("e", 5, 1, scale = false))),
    )

    @Test fun theCurveIsThinnedAndScaledToTodaysWater() {
        val samples = (0..1000).map { WeightSample(it / 5.0, it / 4.0) }
        val curve = BestCup.curve(samples, 250.0, 300.0)
        assertTrue(curve.size <= BestCup.MAX_POINTS + 1)
        assertEquals(200.0, curve.last().t, 0.001)
        assertEquals(300.0, curve.last().w, 0.001)
        assertTrue(BestCup.curve(samples.take(5), 250.0, 250.0).isEmpty())
    }

    @Test fun quickRatio() {
        assertEquals("1:16.0", QuickRatio.text(288.0, 18.0))
        assertNull(QuickRatio.text(0.4, 18.0))
        assertNull(QuickRatio.text(200.0, 0.0))
        assertEquals(18.0, QuickRatio.dose(18.04)!!, 0.0001)
        assertNull(QuickRatio.dose(1.0))
        assertNull(QuickRatio.dose(400.0))
    }
}
