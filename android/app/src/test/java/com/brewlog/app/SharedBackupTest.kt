package com.brewlog.app

import com.brewlog.app.data.BrewRepository
import com.brewlog.app.data.DataImporter
import com.brewlog.app.domain.BeanconquerorBackup
import com.brewlog.app.domain.EquipmentType
import com.brewlog.app.domain.RecipeFile
import com.brewlog.app.domain.TasteFeedback
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

/** samples/backups is read by the tests of all three apps: what one writes, the others have to understand. */
class SharedBackupTest {
    @get:Rule val tmp = TemporaryFolder()
    private fun repo() = BrewRepository(tmp.newFolder(), CoroutineScope(Dispatchers.Unconfined))
    private fun file(name: String) = File("../../samples/backups/$name").readBytes()

    /** Every value of [expected] is in [actual]; more is fine. */
    private fun assertKept(expected: JsonElement, actual: JsonElement?, path: String) {
        when (expected) {
            is JsonObject -> expected.forEach { (key, value) -> assertKept(value, (actual as? JsonObject)?.get(key), "$path.$key") }
            is JsonArray -> {
                assertEquals("$path: entries", expected.size, (actual as? JsonArray)?.size)
                expected.forEachIndexed { i, value -> assertKept(value, (actual as JsonArray)[i], "$path[$i]") }
            }
            is JsonPrimitive -> {
                val number = expected.doubleOrNull?.takeIf { !expected.isString }
                if (number != null) assertEquals(path, number, (actual as? JsonPrimitive)?.doubleOrNull ?: Double.NaN, 1e-9)
                else assertEquals(path, expected, actual)
            }
        }
    }

    @Test fun keepsEveryFieldOnTheWayThroughThisApp() {
        val repo = repo()
        DataImporter.importData(file("everything.json"), repo, emptyList())
        val original = Json.parseToJsonElement(file("everything.json").decodeToString()) as JsonObject
        val written = Json.parseToJsonElement(DataImporter.exportBackup(repo)) as JsonObject
        for (part in listOf("data", "samples", "machine")) assertKept(original.getValue(part), written[part], part)
    }

    @Test fun readsWhatItCanFromAMessyOne() {
        val repo = repo()
        val summary = DataImporter.importData(file("messy.json"), repo, emptyList())
        val data = repo.data.value
        assertEquals(listOf("House blend"), data.beans.map { it.name })
        assertEquals(250.0, data.beans[0].bagWeight, 0.0)
        assertEquals(listOf("V60", "Kettle", "Soft"), data.equipment.map { it.name })
        assertEquals(listOf(EquipmentType.BREWER, EquipmentType.BREWER, EquipmentType.WATER), data.equipment.map { it.type })
        assertEquals(60.0, data.equipment[2].waterHardness!!, 0.0)
        assertEquals(2, summary.brews)
        val (brew, future) = data.brews
        assertEquals("bean-a", brew.beanId)
        assertEquals(214.0, brew.beverageWeight!!, 0.0)
        assertEquals(setOf(TasteFeedback.SOUR, TasteFeedback.WEAK), brew.feedback)
        assertEquals("", brew.waterName)
        assertEquals(2, repo.samples(brew.id).size)
        assertEquals(150.0, future.dose, 0.0)
        assertEquals(0.0, future.waterTemp, 0.0)
        assertNull(future.recipe)
        assertEquals(mapOf("aroma" to 4.0), future.tasteScores)
        val recipe = data.customRecipes.single()
        assertEquals("Only a name and steps", recipe.name)
        assertEquals(listOf(300.0, 94.0, 105.0, 3.0, 8.0), listOf(recipe.water, recipe.temperature, recipe.targetTime, recipe.flowMin, recipe.flowMax))
    }

    @Test fun aBackupNeverReplacesYourOwnRecipe() {
        val repo = repo()
        DataImporter.importData(file("everything.json"), repo, emptyList())
        repo.update { data -> data.copy(customRecipes = data.customRecipes.map { it.copy(name = "newer edit") }) }
        val again = DataImporter.importData(file("everything.json"), repo, emptyList())
        assertEquals(listOf("newer edit", "newer edit"), repo.data.value.customRecipes.map { it.name })
        assertEquals(0, again.recipesAdded + again.recipesUpdated)
    }

    @Test fun somethingElseIsAnErrorAndNoUntitledRecipe() {
        val repo = repo()
        for (text in listOf("{}", """{"app": "BrewLog", "format": 1}""", """{"shopping": ["milk"]}""", "[]", "not json")) {
            assertThrows(text, IllegalArgumentException::class.java) { DataImporter.importData(text.toByteArray(), repo, emptyList()) }
        }
        assertTrue(repo.data.value.customRecipes.isEmpty())
    }

    @Test fun aRecipeFromANewerVersionLeavesTheOthers() {
        val recipes = RecipeFile.decode("""{"recipes": [
            {"name": "Zero gravity", "steps": [{"kind": "levitate", "time": 0}]},
            {"name": "Known", "steps": [{"kind": "pour", "time": 0, "target": 200}]}]}""")
        assertEquals(listOf("Known"), recipes.map { it.name })
        // What is written is read the same way, here and on the other platforms.
        assertEquals(recipes, RecipeFile.decode(RecipeFile.encode(recipes)))
        assertTrue("\"temperature\"" in RecipeFile.encode(recipes))
    }

    @Test fun beanconquerorNullsStayEmpty() {
        val backup = BeanconquerorBackup.parseJsonObject(Json.parseToJsonElement(
            """{"BEANS": [{"name": "Kenya", "roaster": null, "note": null, "config": {"uuid": "b"}}], "BREWS": []}""") as JsonObject)
        assertEquals("", backup.beans.single().roaster)
    }
}
