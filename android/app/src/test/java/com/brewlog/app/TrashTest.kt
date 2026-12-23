package com.brewlog.app

import com.brewlog.app.domain.AppData
import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.Trash
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same cases as BrewTrashTests.swift and web/tests/trash.test.ts. */
class TrashTest {
    private val day = 86_400_000L
    private val now = 1_800_000_000_000L
    private val data = AppData(
        beans = listOf(Bean(id = "guji", name = "Guji", remaining = 100.0, createdAt = now)),
        brews = listOf(Brew(id = "b1", date = now, recipeName = "Everyday 3-Pour", dose = 15.0, beanId = "guji").withScore(4.3)),
    )

    @Test fun bringsABrewBackAsItWas() {
        val deleted = Trash.delete(data, "b1", putBack = false, now)
        assertTrue(deleted.brews.isEmpty())
        assertEquals(listOf("Everyday 3-Pour"), deleted.deletedBrews.map { it.brew.recipeName })
        assertEquals(100.0, deleted.beans.first().remaining, 0.0)
        assertEquals(data, Trash.restore(deleted, "b1"))
    }

    @Test fun aDiscardedBrewTakesItsCoffeeAlongAgain() {
        val deleted = Trash.delete(data, "b1", putBack = true, now)
        assertEquals(115.0, deleted.beans.first().remaining, 0.0)
        assertEquals(100.0, Trash.restore(deleted, "b1").beans.first().remaining, 0.0)
        assertNull(Trash.restore(deleted.copy(beans = emptyList()), "b1").brews.first().beanId)
    }

    @Test fun staysForThirtyDaysOverRestarts() {
        val json = Json { ignoreUnknownKeys = true }
        val text = json.encodeToString(AppData.serializer(), Trash.delete(data, "b1", putBack = true, now))
        val deleted = json.decodeFromString(AppData.serializer(), text)
        assertTrue(deleted.deletedBrews.single().putBack)
        assertEquals(1, deleted.deletedBrews.single().daysLeft(now + 29 * day + day / 2))
        assertTrue(Trash.expired(deleted, now + 29 * day).isEmpty())
        assertEquals(listOf("b1"), Trash.expired(deleted, now + 30 * day))
    }
}
