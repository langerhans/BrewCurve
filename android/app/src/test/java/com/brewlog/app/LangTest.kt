package com.brewlog.app

import com.brewlog.app.analysis.AnalysisInput
import com.brewlog.app.analysis.BrewAnalyzer
import com.brewlog.app.analysis.GrinderContext
import com.brewlog.app.domain.GrindUnit
import com.brewlog.app.domain.GrinderSpec
import com.brewlog.app.domain.Lang
import com.brewlog.app.domain.RecipeLibrary
import com.brewlog.app.domain.RoastLevel
import com.brewlog.app.domain.TasteFeedback
import com.brewlog.app.domain.num
import com.brewlog.app.domain.tr
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File

/** Shared/lang on Android. web/tests/lang.test.ts checks that the files are complete. */
class LangTest {
    init { loadAdvice() }

    @After fun backToEnglish() = loadLanguage("en")

    @Test fun speaksEnglishWhenItDoesNotKnowTheLanguage() {
        loadLanguage("fr")
        assertEquals("en", Lang.language)
        assertEquals("3 clicks", tr("{n} clicks", "n" to 3))
    }

    @Test fun fillsInValuesAndFallsBackToTheEnglishText() {
        loadLanguage("de")
        assertEquals("3 Klicks", tr("{n} clicks", "n" to 3))
        assertEquals("Not translated yet: 3", tr("Not translated yet: {n}", "n" to 3))
        assertEquals("Light", tr("Light|not translated"))
        assertEquals("15,7", num("15.7"))
        val dial = GrinderSpec(GrindUnit.DIAL, 0.1, 0.2)
        assertEquals(listOf("7,5", "7.5"), listOf(dial.format(7.5), dial.plain(7.5)))
        assertEquals("24 clicks", GrinderSpec().plain(24.0))
    }

    @Test fun analysesABrewInGerman() {
        loadLanguage("de")
        val recipe = RecipeLibrary.parse(File("../../Shared/recipes.json").readText()).first { it.id == "everyday-3-pour" }
        val a = BrewAnalyzer.analyze(AnalysisInput(
            recipe = recipe, samples = emptyList(), usedScale = false, totalTime = 205.0, finalWeight = 250.0, dose = recipe.dose, waterTemp = 94.0,
            roastLevel = RoastLevel.LIGHT, daysOffRoast = 14, filterName = "Paper", filterFlow = null, filterIdealRoast = null,
            grinder = GrinderContext("C40", GrinderSpec(GrindUnit.CLICKS, 1.0, 2.0), 24.0), feedback = setOf(TasteFeedback.BITTER), history = emptyList(),
        ))
        assertEquals("Gröber mahlen: 28 Klicks", a.suggestions[0].title)
        assertEquals("Stell deine C40 von 24 Klicks auf 28 Klicks. Gröberer Kaffee gibt weniger ab und läuft schneller durch: weniger bitter, weniger harsch.",
            a.suggestions[0].detail)
        assertEquals("Die Brühung dauerte 3:25, 40 s länger als geplant", a.suggestions[0].evidence[0])
        assertEquals("Überextrahiert: Die Brühdaten passen zum bitteren Geschmack.", a.headline)
    }
}
