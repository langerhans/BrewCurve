package com.brewlog.app

import com.brewlog.app.analysis.WeightCleanup
import com.brewlog.app.brewing.BrewSession
import com.brewlog.app.domain.AppData
import com.brewlog.app.domain.AppSettings
import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.Recipe
import com.brewlog.app.domain.RecipeLibrary
import com.brewlog.app.domain.WeightSample
import com.brewlog.app.domain.WidgetSnapshot
import com.brewlog.app.scale.ScaleCommands
import com.brewlog.app.tools.BeanPhoto
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.util.Collections
import java.util.IdentityHashMap

/** Work the app must not do more often than needed. */
class PerformanceTest {
    private object Scale : ScaleCommands {
        override val isReady = true
        override fun tare() = Unit
        override fun prepareForBrew(recipe: Recipe) = Unit
        override fun prepareForDosing(dose: Double) = Unit
        override fun dosingFinished() = Unit
        override fun brewStarted() = Unit
        override fun brewFinished() = Unit
    }

    @Test fun liveChartsFollowFiveTimesASecond() {
        val recipe = RecipeLibrary.parse(File("../../Shared/recipes.json").readText()).first { it.id == "everyday-3-pour" }
        var now = 0L
        val session = BrewSession(recipe, Scale, { AppSettings() }, {}, clock = { now })
        session.ready()
        session.ingest(0.0, 0)
        session.startManually()
        // The charts are drawn again whenever they get another list.
        val drawn = Collections.newSetFromMap(IdentityHashMap<List<WeightSample>, Boolean>())
        for (step in 1..200) {
            now = step * 50L
            if (step % 2 == 0) session.ingest(step * 0.25, now)
            session.tick()
            val shown = session.state.value
            drawn += shown.samples
            assertTrue("the chart is at most a moment behind", shown.elapsed - shown.chartTime < BrewSession.CHART_INTERVAL + 0.001)
        }
        assertTrue("${drawn.size} charts in 10 s", drawn.size in 40..51)

        now += 30
        session.finish()
        assertEquals("a finished brew shows everything", session.recordedSamples(), session.state.value.samples)
        assertEquals(session.elapsed, session.state.value.chartTime, 0.0)
    }

    @Test fun flowOfTheCleanedCurveIsTheSame() {
        val samples = List(300) { WeightSample(it * 0.1, if (it == 90) 400.0 else minOf(it * 0.8, 180.0)) }
        assertEquals(WeightCleanup.smoothedFlows(samples), WeightCleanup.flowsOfDespiked(WeightCleanup.despiked(samples)))
    }

    @Test fun widgetsAreOnlyRedrawnForSomethingNew() {
        val data = AppData(beans = listOf(Bean(id = "a", name = "Guji", remaining = 160.0)))
        val before = WidgetSnapshot.from(data, "a", now = 1_000)
        assertTrue(WidgetSnapshot.from(data, "a", now = 9_000).showsSameAs(before))
        val less = data.copy(beans = data.beans.map { it.copy(remaining = 145.0) })
        assertFalse(WidgetSnapshot.from(less, "a", now = 9_000).showsSameAs(before))
        assertFalse(before.showsSameAs(null))
    }

    @Test fun photosInListsAreDecodedSmall() {
        assertEquals(4, BeanPhoto.sampleSize(1024, 768, 180))
        assertEquals("never smaller than shown", 1, BeanPhoto.sampleSize(300, 300, 180))
        assertEquals("the whole photo", 1, BeanPhoto.sampleSize(1024, 768, 0))
        assertEquals("unreadable", 1, BeanPhoto.sampleSize(-1, -1, 180))
    }
}
