package com.brewlog.app

import com.brewlog.app.brewing.BrewPhase
import com.brewlog.app.brewing.BrewSnapshot
import com.brewlog.app.brewing.isPreparing
import com.brewlog.app.brewing.notificationText
import com.brewlog.app.brewing.prepareTitle
import com.brewlog.app.domain.Recipe
import com.brewlog.app.domain.RecipeStep
import com.brewlog.app.domain.StepKind
import org.junit.Assert.assertEquals
import org.junit.Test

/** The notification is there from "Start brew" on: it says what to do and with which brewer, then follows the brew. */
class BrewStatusTextTest {
    private val recipe = Recipe(id = "t", name = "Test", steps = listOf(RecipeStep(StepKind.BLOOM, 0.0, 40.0), RecipeStep(StepKind.POUR, 30.0, 120.0)))

    private fun text(phase: BrewPhase, weight: Double = 0.0, scale: Boolean = true, step: Int? = null) = notificationText(
        recipe, BrewSnapshot(phase = phase, weight = weight, usesScale = scale, currentStepIndex = step),
        prepareTitle(phase, espresso = false, followsMachine = false, scaleReady = scale), "Hario Switch 02", 15.0,
    )

    @Test fun everyStepOfAPourOver() {
        assertEquals("Rinse the paper · Hario Switch 02", text(BrewPhase.RINSING))
        assertEquals("Pour in the beans · 9.4 of 15.0 g", text(BrewPhase.DOSING, weight = 9.4))
        assertEquals("Put it on the scale · Hario Switch 02", text(BrewPhase.PREPARING))
        assertEquals("Add the coffee · Hario Switch 02", text(BrewPhase.PREPARING, scale = false))
        assertEquals("Start pouring · Bloom to 40 g", text(BrewPhase.ARMED))
        assertEquals("Pour to 120 g · 87 g", text(BrewPhase.BREWING, weight = 87.6, step = 1))
        assertEquals("Pour to 120 g", text(BrewPhase.BREWING, scale = false, step = 1))
    }

    @Test fun preparingEndsWithReady() {
        assertEquals(listOf(BrewPhase.PREPARING, BrewPhase.RINSING, BrewPhase.DOSING).sorted(), BrewPhase.entries.filter { it.isPreparing }.sorted())
    }
}
