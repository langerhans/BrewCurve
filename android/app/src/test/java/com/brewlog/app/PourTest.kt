package com.brewlog.app

import com.brewlog.app.domain.PourStyle
import com.brewlog.app.domain.Recipe
import com.brewlog.app.domain.RecipeStep
import com.brewlog.app.domain.StartLightState
import com.brewlog.app.domain.StepKind
import com.brewlog.app.domain.isPourTime
import com.brewlog.app.domain.pourStyle
import com.brewlog.app.domain.pourStyleOf
import com.brewlog.app.domain.startLights
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** How to pour (from the recipe), and the lights before a step. Same cases as on iOS and the web. */
class PourTest {
    private val recipe = Recipe(
        id = "t", name = "Test", water = 220.0, targetTime = 135.0, flowMin = 6.0, flowMax = 10.0,
        steps = listOf(
            RecipeStep(StepKind.BLOOM, 0.0, 40.0), RecipeStep(StepKind.POUR, 30.0, 120.0),
            RecipeStep(StepKind.POUR, 60.0, 220.0, pour = PourStyle.STRAIGHT),
        ),
    )

    @Test fun circlesUnlessTheRecipeSaysOtherwise() {
        listOf(null, "", "Gentle pour.", "Pour to 60 % of the water.", "Pour in concentric circles from center out.",
            "Kreisend von der Mitte nach außen.", "Pour straight away.").forEach { assertEquals(it, PourStyle.CIRCULAR, pourStyleOf(it)) }
    }

    @Test fun straightFromTheNote() {
        listOf("Pour central stream to 250 g.", "Final pour: 65 g center pour.", "Gentle 40 g bloom in the centre.", "Straight pour.",
            "In die Mitte gießen.").forEach { assertEquals(it, PourStyle.STRAIGHT, pourStyleOf(it)) }
    }

    @Test fun theStepsOwnSettingComesFirst() {
        assertEquals(PourStyle.STRAIGHT, RecipeStep(StepKind.POUR, 30.0, 120.0, note = "Slow circles", pour = PourStyle.STRAIGHT).pourStyle)
    }

    @Test fun pourTimeWithoutAScale() {
        assertEquals(listOf(true, true, false, false, true, true, false),
            listOf(0.0, 4.0, 6.0, 26.0, 28.0, 39.0, 41.0).map { recipe.isPourTime(it) })
    }

    @Test fun lightsCountTheLastThreeSecondsAndTurnGreen() {
        assertEquals(listOf(0, 1, 1, 2, 3, 3), listOf(26.9, 27.0, 27.9, 28.0, 29.5, 29.99).map { recipe.startLights(it).on })
        assertEquals(2, recipe.startLights(28.0).count)
        assertEquals(StartLightState(3, go = true), recipe.startLights(30.2))
        assertNull(recipe.startLights(30.2).count)
        assertEquals(StartLightState(), recipe.startLights(31.0))
        assertEquals("the start of the brew isn't counted", StartLightState(), recipe.startLights(0.0))
        assertEquals("the end of the brew is", 2, recipe.startLights(133.5).on)
        assertEquals(0, recipe.startLights(140.0).on)
    }
}
