package com.brewlog.app

import com.brewlog.app.brewing.BrewSession
import com.brewlog.app.domain.AppData
import com.brewlog.app.domain.AppSettings
import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.WeightSample
import com.brewlog.app.domain.WidgetSnapshot
import com.brewlog.app.tools.BeanPhoto
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Collections
import java.util.IdentityHashMap

/** Work the app must not do more often than needed. */
class PerformanceTest {
    @Test fun liveChartsFollowFiveTimesASecond() {
        val recipe = bundledRecipes().first { it.id == "everyday-3-pour" }
        var now = 0L
        val session = BrewSession(recipe, FakeScale(), { AppSettings() }, {}, clock = { now })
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
