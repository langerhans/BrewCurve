package com.brewlog.app

import com.brewlog.app.analysis.AnalysisInput
import com.brewlog.app.analysis.BrewAnalyzer
import com.brewlog.app.brewing.BeanDosing
import com.brewlog.app.brewing.BrewCue
import com.brewlog.app.brewing.BrewPhase
import com.brewlog.app.brewing.BrewSession
import com.brewlog.app.domain.AppSettings
import com.brewlog.app.domain.BrewMethod
import com.brewlog.app.domain.FilterFlow
import com.brewlog.app.domain.Recipe
import com.brewlog.app.domain.RecipeFilter
import com.brewlog.app.domain.RecipeLibrary
import com.brewlog.app.domain.RoastLevel
import com.brewlog.app.domain.TasteFeedback
import com.brewlog.app.scale.ScaleCommands
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Same scenarios as DosingAndAdviceTests.swift and web/tests/dosing.test.ts. */
class DosingAndAdviceTest {
    init { loadAdvice() }

    private val presets by lazy { RecipeLibrary.parse(File("../../Shared/recipes.json").readText()) }
    private fun preset(id: String) = presets.first { it.id == id }

    // MARK: Weighing the beans

    @Test fun doseStatus() {
        assertEquals(BeanDosing.Status.EMPTY, BeanDosing.status(0.2, 15.0))
        assertEquals(BeanDosing.Status.UNDER, BeanDosing.status(12.0, 15.0))
        assertEquals(BeanDosing.Status.ON_TARGET, BeanDosing.status(14.8, 15.0))
        assertEquals(BeanDosing.Status.ON_TARGET, BeanDosing.status(15.2, 15.0))
        assertEquals(BeanDosing.Status.OVER, BeanDosing.status(15.5, 15.0))
        assertEquals(BeanDosing.Status.EMPTY, BeanDosing.status(Double.NaN, 15.0))
    }

    @Test fun doseProgressIsClamped() {
        assertEquals(0.5, BeanDosing.progress(7.5, 15.0), 0.001)
        assertEquals(1.0, BeanDosing.progress(20.0, 15.0), 0.0)
        assertEquals(0.0, BeanDosing.progress(-2.0, 15.0), 0.0)
        assertEquals(0.0, BeanDosing.progress(5.0, 0.0), 0.0)
    }

    @Test fun acceptedDoseUsesTheReadingOrFallsBack() {
        assertEquals(15.3, BeanDosing.acceptedDose(15.26, 15.0), 0.0001)
        assertEquals(15.0, BeanDosing.acceptedDose(0.1, 15.0), 0.0)
        assertEquals(15.0, BeanDosing.acceptedDose(900.0, 15.0), 0.0)
        assertEquals(15.0, BeanDosing.acceptedDose(Double.POSITIVE_INFINITY, 15.0), 0.0)
    }

    private class FakeScale(override var isReady: Boolean = true) : ScaleCommands {
        val commands = mutableListOf<String>()
        override fun tare() { commands += "tare" }
        override fun prepareForBrew(recipe: Recipe) { commands += "prepare" }
        override fun prepareForDosing(dose: Double) { commands += "dose" }
        override fun dosingFinished() { commands += "doseDone" }
        override fun brewStarted() { commands += "start" }
        override fun brewFinished() { commands += "stop" }
    }

    @Test fun startsByWeighingPingsOnceAndSavesTheWeighedDose() {
        val recipe = preset("everyday-3-pour")
        val scale = FakeScale()
        val cues = mutableListOf<BrewCue>()
        var now = 0L
        val session = BrewSession(recipe, scale, { AppSettings(rinsePaper = false) }, { cues += it }, clock = { now })
        session.prepare()
        session.prepare()
        assertEquals(BrewPhase.DOSING, session.phase)
        assertEquals(listOf("dose"), scale.commands)
        var grams = 0.0
        while (grams <= recipe.dose + 0.1) {
            now += 100
            session.ingest(grams, now)
            grams += 0.5
        }
        // Settles at 0.1 g over the plan, then the cup is lifted off.
        repeat(12) { now += 100; session.ingest(recipe.dose + 0.1, now) }
        repeat(5) { now += 100; session.ingest(0.0, now) }
        assertEquals(listOf(BrewCue.TARGET), cues)
        // Ready straight from weighing keeps the settled dose; under 0.5 g off the recipe stays.
        session.ready()
        assertEquals(BrewPhase.ARMED, session.phase)
        assertEquals(recipe.dose + 0.1, session.dose, 0.0001)
        assertEquals(recipe, session.recipe)
        assertEquals(listOf("dose", "doseDone", "prepare"), scale.commands)
    }

    @Test fun recipeIsScaledFromHalfAGramOff() {
        val recipe = preset("everyday-3-pour")
        val scale = FakeScale()
        var now = 0L
        val session = BrewSession(recipe, scale, { AppSettings(rinsePaper = false) }, {}, clock = { now })
        session.prepare()
        session.tareDose()
        assertEquals(listOf("dose", "tare"), scale.commands)
        repeat(12) { now += 100; session.ingest(recipe.dose + 1.0, now) }
        session.ready()
        assertEquals(recipe.dose + 1.0, session.recipe.dose, 0.0001)
        assertEquals(Math.round(recipe.water * (recipe.dose + 1) / recipe.dose).toDouble(), session.recipe.water, 0.0001)
        assertEquals(recipe.steps.map { it.time }, session.recipe.steps.map { it.time })
        assertEquals(recipe, session.plannedRecipe)
        assertEquals(recipe, BeanDosing.recipe(recipe, recipe.dose + 0.4))
    }

    // MARK: Tare

    /** A cup put on the scale and tared while waiting for the pour: the weight from before must not start the timer. */
    @Test fun tareWhileWaitingForThePourWaitsForZeroAgain() {
        val scale = FakeScale()
        var now = 0L
        val session = BrewSession(preset("everyday-3-pour"), scale, { AppSettings(rinsePaper = false, weighBeansFirst = false) }, {}, clock = { now })
        session.prepare()
        session.ready()
        assertEquals(BrewPhase.ARMED, session.phase)
        // The screen reads the snapshot that tick() publishes; ingest() alone doesn't.
        repeat(5) { now += 100; session.ingest(0.0, now) }
        session.tick()
        assertTrue(session.state.value.zeroConfirmed)

        session.tare()
        assertEquals("tare", scale.commands.last())
        assertFalse(session.state.value.zeroConfirmed)
        repeat(3) { now += 100; session.ingest(180.0, now) }
        session.tick()
        assertEquals(BrewPhase.ARMED, session.phase)
        assertFalse(session.state.value.zeroConfirmed)
        repeat(5) { now += 100; session.ingest(0.0, now) }
        session.tick()
        assertTrue(session.state.value.zeroConfirmed)
    }

    @Test fun noTareWhileBrewing() {
        val scale = FakeScale()
        var now = 0L
        val session = BrewSession(preset("everyday-3-pour"), scale, { AppSettings(rinsePaper = false, weighBeansFirst = false) }, {}, clock = { now })
        session.prepare()
        session.ready()
        repeat(5) { now += 100; session.ingest(0.0, now) }
        repeat(3) { now += 100; session.ingest(5.0 + it, now) }
        assertEquals(BrewPhase.BREWING, session.phase)
        val before = scale.commands.size
        session.tare()
        assertEquals(before, scale.commands.size)
    }

    @Test fun tareBeforeTheBrewNeedsAScale() {
        val scale = FakeScale(isReady = false)
        val session = BrewSession(preset("everyday-3-pour"), scale, { AppSettings(rinsePaper = false, weighBeansFirst = false) }, {})
        session.prepare()
        session.tare()
        assertTrue(scale.commands.isEmpty())
    }

    @Test fun settledWeightIgnoresLifting() {
        val steady = (0 until 10).map { (it * 100L) to (if (it % 2 == 0) 15.15 else 15.05) }
        assertEquals(15.1, BeanDosing.stableWeight(steady, 900)!!, 0.01)
        val lifting = (0 until 10).map { (it * 100L) to 15.0 - it * 1.5 }
        assertNull(BeanDosing.stableWeight(lifting, 900))
        assertNull(BeanDosing.stableWeight(steady.take(3), 200))
    }

    @Test fun startsWithRinsingWhenSwitchedOnThenWeighs() {
        val scale = FakeScale()
        val session = BrewSession(preset("everyday-3-pour"), scale, { AppSettings() }, {})
        session.prepare()
        assertEquals(BrewPhase.RINSING, session.phase)
        assertEquals(emptyList<String>(), scale.commands)
        session.rinseDone()
        assertEquals(BrewPhase.DOSING, session.phase)
        assertEquals(listOf("dose"), scale.commands)
        // Espresso has no paper to rinse.
        val shot = BrewSession(preset("espresso-classic"), FakeScale(), { AppSettings() }, {})
        shot.prepare()
        assertEquals(BrewPhase.DOSING, shot.phase)
        // Rinsing without weighing goes straight to Ready.
        val plain = BrewSession(preset("everyday-3-pour"), FakeScale(), { AppSettings(weighBeansFirst = false) }, {})
        plain.prepare()
        plain.rinseDone()
        assertEquals(BrewPhase.PREPARING, plain.phase)
    }

    // MARK: Weighing next to the rinsing

    private class Rinse(ready: Boolean = true, settings: AppSettings = AppSettings()) {
        val scale = FakeScale(ready)
        val cues = mutableListOf<BrewCue>()
        private var now = 0L
        val session = BrewSession(RecipeLibrary.blankRecipe().copy(dose = 15.0), scale, { settings }, { cues += it }, clock = { now }).also { it.prepare() }
        val shown get() = session.state.value.rinsingDose
        /** [grams] stays on the scale for more than a second. */
        fun hold(grams: Double) {
            repeat(12) { now += 100; session.ingest(grams, now) }
            session.tick()
        }
    }

    @Test fun beansWeighedWhileRinsingAreTheDose() {
        val rinse = Rinse()
        assertEquals(0.0, rinse.shown!!, 0.0)
        rinse.hold(9.0)
        assertEquals(9.0, rinse.shown!!, 0.0)
        rinse.hold(15.1)
        assertEquals(listOf(BrewCue.TARGET), rinse.cues)
        // Cup off, brewer on and zeroed: the dose stays.
        rinse.hold(-80.0)
        assertEquals(15.1, rinse.shown!!, 0.001)
        rinse.hold(400.0)
        rinse.session.tare()
        rinse.hold(0.0)
        assertEquals(15.1, rinse.shown!!, 0.001)
        rinse.session.rinseDone()
        assertEquals(BrewPhase.PREPARING, rinse.session.phase)
        assertEquals(15.1, rinse.session.dose, 0.0)
        assertEquals(listOf("tare"), rinse.scale.commands)
        assertNull(rinse.shown)
    }

    @Test fun otherWeightsWhileRinsingAreNotTheDose() {
        // The brewer and rinse water, half the beans, beans taken out again, and a cup that is zeroed afterwards.
        val brewer = Rinse().apply { hold(400.0) }
        assertNull(brewer.shown)
        val half = Rinse().apply { hold(9.0) }
        val changed = Rinse().apply { hold(15.0); hold(17.0) }
        val cup = Rinse().apply { hold(15.0); session.tare(); hold(0.0) }
        for (rinse in listOf(brewer, half, changed, cup)) {
            rinse.session.rinseDone()
            assertEquals(BrewPhase.DOSING, rinse.session.phase)
            assertEquals(15.0, rinse.session.dose, 0.0)
        }
    }

    @Test fun waterRunningPastTheDoseIsNotWeighed() {
        val rinse = Rinse()
        for (i in 0..100) rinse.session.ingest(i * 1.0, i * 100L)
        assertTrue(rinse.cues.isEmpty())
        rinse.session.rinseDone()
        assertEquals(BrewPhase.DOSING, rinse.session.phase)
    }

    @Test fun rinsingWithoutAScaleShowsNoWeight() = assertNull(Rinse(ready = false).shown)

    @Test fun skipsWeighingWhenSwitchedOffOrWithoutScale() {
        val off = BrewSession(preset("everyday-3-pour"), FakeScale(), { AppSettings(rinsePaper = false, weighBeansFirst = false) }, {})
        off.prepare()
        assertEquals(BrewPhase.PREPARING, off.phase)
        val noScale = BrewSession(preset("everyday-3-pour"), FakeScale(isReady = false), { AppSettings(rinsePaper = false) }, {})
        noScale.prepare()
        assertEquals(BrewPhase.PREPARING, noScale.phase)
        assertEquals(preset("everyday-3-pour").dose, noScale.dose, 0.0)
    }

    // MARK: Started by accident

    @Test fun undoingTheStartKeepsTheDoseAndStartsAgainAtZero() {
        val scale = FakeScale()
        val cues = mutableListOf<BrewCue>()
        var now = 0L
        val session = BrewSession(preset("everyday-3-pour"), scale, { AppSettings(rinsePaper = false) }, { cues += it }, clock = { now })
        fun hold(grams: Double) = repeat(12) { now += 100; session.ingest(grams, now); session.tick() }
        session.prepare()
        hold(16.0)
        session.ready()
        hold(0.0)
        // The scale is bumped.
        hold(60.0)
        assertEquals(BrewPhase.BREWING, session.phase)
        val pings = cues.size
        assertTrue(pings > 0)
        session.undoStart()
        assertEquals(BrewPhase.PREPARING, session.phase)
        assertEquals(16.0, session.dose, 0.0)
        assertEquals(16.0, session.recipe.dose, 0.0)
        assertEquals(0.0, session.elapsed, 0.0)
        assertTrue(session.recordedSamples().isEmpty())
        assertTrue(session.state.value.samples.isEmpty())
        assertEquals("stop", scale.commands.last())
        // Nothing starts by itself until Ready.
        hold(60.0)
        assertEquals(BrewPhase.PREPARING, session.phase)
        session.ready()
        hold(0.0)
        hold(60.0)
        assertEquals(BrewPhase.BREWING, session.phase)
        assertTrue(session.elapsed < 3)
        assertEquals("the pour target pings again", pings * 2, cues.size)
        // Only a running brew can be undone.
        session.finish()
        session.undoStart()
        assertEquals(BrewPhase.FINISHED, session.phase)
    }

    // MARK: Recipe advice

    @Test fun clearerAlternativeIsNeverTheBrewedRecipe() {
        for (recipe in presets.filter { it.method != BrewMethod.ESPRESSO }) {
            val alternative = RecipeFilter.clearerAlternative(recipe, presets) ?: continue
            assertNotEquals(recipe.id, alternative.id)
            assertNotEquals(recipe.name, alternative.name)
            assertFalse(alternative.id.startsWith("template-"))
            assertTrue(RecipeFilter.matches(alternative, if (recipe.method == BrewMethod.UNIVERSAL) null else recipe.method))
        }
    }

    @Test fun raoPointsToAnotherClearRecipeAndSwitchStaysOnSwitch() {
        val rao = preset("rao-v60")
        val fromRao = RecipeFilter.clearerAlternative(rao, presets)
        assertNotNull(fromRao)
        assertNotEquals(rao.id, fromRao!!.id)
        assertTrue(fromRao.taste.clarity >= rao.taste.clarity)
        val immersion = preset("switch-immersion")
        val fromSwitch = RecipeFilter.clearerAlternative(immersion, presets)!!
        assertTrue(RecipeFilter.matches(fromSwitch, BrewMethod.HYBRID))
        assertTrue(fromSwitch.taste.clarity > immersion.taste.clarity)
    }

    @Test fun copyOfTheSameRecipeIsNotSuggested() {
        assertNull(RecipeFilter.clearerAlternative(preset("rao-v60").copy(id = "custom-rao"), listOf(preset("rao-v60"))))
    }

    private fun flatInput(recipe: Recipe, flow: FilterFlow?, alternatives: List<Recipe> = emptyList()) = AnalysisInput(
        recipe = recipe, samples = emptyList(), usedScale = false, totalTime = recipe.targetTime, finalWeight = recipe.water,
        dose = recipe.dose, waterTemp = recipe.temperature, roastLevel = RoastLevel.LIGHT, daysOffRoast = 14,
        filterName = "Paper", filterFlow = flow, filterIdealRoast = null, grinder = null,
        feedback = setOf(TasteFeedback.FLAT), history = emptyList(), alternatives = alternatives,
    )

    @Test fun flatCupNeverNamesTheBrewedRecipe() {
        val rao = preset("rao-v60")
        val clarity = BrewAnalyzer.analyze(flatInput(rao, FilterFlow.FAST, presets)).suggestions.first { it.key == "clarity" }
        assertFalse(clarity.title.contains(rao.name))
        assertTrue(clarity.detail, clarity.detail.endsWith("than ${rao.name}."))
        assertFalse(clarity.detail.contains("CAFEC"))
    }

    @Test fun withoutAlternativesOnlyThePaperIsSuggested() {
        assertEquals("Try a faster paper", BrewAnalyzer.clarityAdvice(preset("rao-v60"), flatInput(preset("rao-v60"), FilterFlow.SLOW))?.first)
        assertNull(BrewAnalyzer.clarityAdvice(preset("rao-v60"), flatInput(preset("rao-v60"), FilterFlow.FAST)))
    }

    /** "Start shot" right after Ready: the scale still shows the cup until the tare lands. That must not stop the shot. */
    @Test fun theCupBeforeTheTareDoesNotStopTheShot() {
        val recipe = preset("espresso-classic")
        val scale = FakeScale()
        var now = 0L
        val session = BrewSession(recipe, scale, { AppSettings(weighBeansFirst = false, rinsePaper = false, autoStopShot = true) }, {}, clock = { now })
        session.prepare()
        session.ready()
        session.startManually()
        assertEquals(BrewPhase.BREWING, session.phase)
        now += 200; session.ingest(210.0, now)
        now += 300; session.ingest(210.0, now)
        assertFalse(session.stopRequested)
        now += 400; session.ingest(0.0, now)
        now += 7_000; session.ingest(10.0, now)
        assertFalse(session.stopRequested)
        now += 17_000; session.ingest(recipe.water + 1, now)
        assertTrue(session.stopRequested)
    }
}
