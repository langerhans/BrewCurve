package com.brewlog.app

import com.brewlog.app.data.BrewCurveBackup
import com.brewlog.app.data.BrewRepository
import com.brewlog.app.data.DataImporter
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.MachineSample
import com.brewlog.app.domain.WeightSample
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.util.Base64

/** The wrapped backup from iOS / web (docs/data-formats.md, "BrewCurve backup") with weight and pressure curves. */
class BrewCurveBackupTest {
    @get:Rule val tempFolder = TemporaryFolder()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)

    private val iosBackup = """
        {
          "app": "BrewLog", "format": 1, "exportedAt": "2026-10-17T08:00:00.000Z",
          "data": {
            "version": 1,
            "beans": [{ "id": "b1", "name": "Ethiopia Guji", "roaster": "Test", "bagWeight": 250, "remaining": 200,
                        "photoIgnoredByAndroid": true }],
            "equipment": [],
            "brews": [
              { "id": "brew-a", "date": 1792000000000, "recipeId": "espresso-classic", "recipeName": "Classic", "dose": 18,
                "targetWater": 36, "finalWeight": 36.4, "totalTime": 28, "tds": 9.1, "rating": 4, "feedback": ["sour"] },
              { "id": "brew-b", "date": 1792000100000, "recipeId": "rao-v60", "recipeName": "Rao V60", "dose": 15, "targetWater": 250 }
            ],
            "customRecipes": []
          },
          "samples": {
            "brew-a": [[0, 0], [5.5, 2.1], [28, 36.4]],
            "brew-b": [{ "t": 0, "w": 0 }, { "t": 30, "w": 60 }, [-5, 10], ["x", 1], [99999, 1]]
          },
          "machine": { "brew-a": [{ "t": 0, "p": 1.5, "c": 92.5, "f": 2.1 }, { "t": 1, "p": 8.8 }, { "t": 2, "p": 999 }] },
          "photos": { "b1": "AAAA" }
        }
    """.trimIndent()

    @Test fun importsTheWrappedBackupWithCurvesOnce() {
        val repo = BrewRepository(tempFolder.newFolder("repo"), scope)
        val summary = DataImporter.importData(iosBackup.toByteArray(), repo, emptyList())
        assertEquals(1, summary.beans)
        assertEquals(2, summary.brews)
        assertEquals(listOf(WeightSample(0.0, 0.0), WeightSample(5.5, 2.1), WeightSample(28.0, 36.4)), repo.samples("brew-a"))
        // {t, w} objects are read, negative / out-of-range / non-numeric points are dropped.
        assertEquals(listOf(WeightSample(0.0, 0.0), WeightSample(30.0, 60.0)), repo.samples("brew-b"))
        assertEquals(listOf(MachineSample(0.0, 1.5, 92.5, 2.1), MachineSample(1.0, 8.8)), repo.machineSamples("brew-a"))
        // Importing the same file again adds nothing.
        val again = DataImporter.importData(iosBackup.toByteArray(), repo, emptyList())
        assertEquals(0, again.brews)
        assertEquals(2, again.skippedBrews)
        assertEquals(2, repo.data.value.brews.size)
    }

    @Test fun exportIsTheWrappedFormatAndRoundTrips() {
        val repo = BrewRepository(tempFolder.newFolder("source"), scope)
        repo.saveNewBrew(
            Brew(id = "shot-1", date = 1792000000000L, recipeId = "espresso-classic", recipeName = "Classic", dose = 18.0, targetWater = 36.0),
            listOf(WeightSample(0.0, 0.0), WeightSample(25.0, 36.0)),
            listOf(MachineSample(0.0, 2.0), MachineSample(0.2, 6.5, 93.0)),
        )
        val text = DataImporter.exportBackup(repo)
        val root = Json.parseToJsonElement(text).jsonObject
        assertEquals("BrewLog", root["app"]!!.jsonPrimitive.content)
        assertEquals(1, root["format"]!!.jsonPrimitive.content.toInt())
        assertTrue(root["data"] is JsonObject)
        assertTrue("machine samples omit missing values", !text.contains("\"c\": null"))

        val target = BrewRepository(tempFolder.newFolder("target"), scope)
        val summary = DataImporter.importData(text.toByteArray(), target, emptyList())
        assertEquals(1, summary.brews)
        assertEquals(listOf(WeightSample(0.0, 0.0), WeightSample(25.0, 36.0)), target.samples("shot-1"))
        assertEquals(listOf(MachineSample(0.0, 2.0), MachineSample(0.2, 6.5, 93.0)), target.machineSamples("shot-1"))
    }

    /** Set on iPhone only: a sync from Android writes them back instead of dropping them from the shared file. */
    @Test fun keepsMilkAndFavoritesFromIphone() {
        val text = """
            { "app": "BrewLog", "format": 1, "data": {
              "equipment": [{ "id": "g1", "name": "Niche Zero", "type": "grinder", "isFavorite": true }],
              "brews": [{ "id": "b1", "date": 1792000000000, "dose": 18, "targetWater": 36, "milkWeight": 140 }] } }
        """.trimIndent()
        val backup = BrewCurveBackup.parse(Json.parseToJsonElement(text) as JsonObject)
        val fresh = BrewRepository(tempFolder.newFolder(), scope)
        DataImporter.importBackup(backup, fresh, emptyList())
        // A phone that synced with an older version has both without these fields.
        val older = BrewRepository(tempFolder.newFolder(), scope)
        older.update { backup.data.copy(brews = backup.data.brews.map { it.copy(milkWeight = null) }, equipment = backup.data.equipment.map { it.copy(isFavorite = null) }) }
        DataImporter.importBackup(backup, older, emptyList())
        for (repo in listOf(fresh, older)) {
            val written = BrewCurveBackup.parse(Json.parseToJsonElement(DataImporter.exportBackup(repo)) as JsonObject).data
            assertEquals(140.0, written.brews.single().milkWeight!!, 0.0)
            assertEquals(true, written.equipment.single().isFavorite)
        }
    }

    @Test fun backupKeepsOnlyRealPhotos() {
        val jpeg = byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 0xFF.toByte(), 0xE0.toByte(), 1, 2, 3, 4, 5, 6)
        assertTrue(BrewCurveBackup.isPhoto(jpeg))
        assertFalse(BrewCurveBackup.isPhoto("not an image at all".toByteArray()))
        val b64 = Base64.getEncoder().encodeToString(jpeg)
        val text = """{"app":"BrewLog","format":1,"data":{"beans":[{"id":"b1","name":"Gesha"}]},
            "photos":{"b1":"$b64","b2":"bm90IGFuIGltYWdl","b3":42}}"""
        val backup = BrewCurveBackup.parse(Json.parseToJsonElement(text) as JsonObject)
        assertEquals(setOf("b1"), backup.photos.keys)
        val again = BrewCurveBackup.parse(Json.parseToJsonElement(BrewCurveBackup.encode(backup)) as JsonObject)
        assertTrue(again.photos["b1"]!!.contentEquals(jpeg))
    }
}
