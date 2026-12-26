package com.brewlog.app

import android.content.SharedPreferences
import com.brewlog.app.data.BrewSetupState
import com.brewlog.app.data.SetupScope
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.BrewMethod
import com.brewlog.app.domain.Equipment
import com.brewlog.app.domain.EquipmentPreset
import com.brewlog.app.domain.EquipmentType
import com.brewlog.app.domain.GrindUnit
import com.brewlog.app.domain.GrinderSpec
import com.brewlog.app.domain.TasteFeedback
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class GrinderSwitchingTest {

    /** Like the real one, an edit only counts once it is applied. */
    private class FakeSharedPreferences : SharedPreferences {
        private val data = mutableMapOf<String, Any?>()

        @Suppress("UNCHECKED_CAST")
        private fun <T> value(key: String, default: T): T = data[key] as T? ?: default

        override fun getAll(): MutableMap<String, *> = data
        override fun getString(key: String, defValue: String?) = value(key, defValue)
        override fun getStringSet(key: String, defValues: Set<String>?) = value(key, defValues)
        override fun getInt(key: String, defValue: Int) = value(key, defValue)
        override fun getLong(key: String, defValue: Long) = value(key, defValue)
        override fun getFloat(key: String, defValue: Float) = value(key, defValue)
        override fun getBoolean(key: String, defValue: Boolean) = value(key, defValue)
        override fun contains(key: String) = key in data
        override fun registerOnSharedPreferenceChangeListener(listener: SharedPreferences.OnSharedPreferenceChangeListener?) = Unit
        override fun unregisterOnSharedPreferenceChangeListener(listener: SharedPreferences.OnSharedPreferenceChangeListener?) = Unit

        override fun edit() = object : SharedPreferences.Editor {
            private val pending = mutableListOf<() -> Unit>()
            private fun later(change: () -> Unit): SharedPreferences.Editor { pending += change; return this }

            override fun putString(key: String, value: String?) = later { data[key] = value }
            override fun putStringSet(key: String, values: Set<String>?) = later { data[key] = values }
            override fun putInt(key: String, value: Int) = later { data[key] = value }
            override fun putLong(key: String, value: Long) = later { data[key] = value }
            override fun putFloat(key: String, value: Float) = later { data[key] = value }
            override fun putBoolean(key: String, value: Boolean) = later { data[key] = value }
            override fun remove(key: String) = later { data.remove(key) }
            override fun clear() = later { data.clear() }
            override fun apply() { pending.forEach { it() }; pending.clear() }
            override fun commit(): Boolean { apply(); return true }
        }
    }

    private fun grinder(id: String, name: String) = Equipment(id = id, name = name, type = EquipmentType.GRINDER,
        grinder = EquipmentPreset.grinders.first { it.name == name }.grinder!!)

    private val presets by lazy { bundledRecipes() }

    @Test
    fun grinderSpecDefaultValuesArePlausible() {
        val comandante = EquipmentPreset.grinders.first { it.name == "Comandante C40" }.makeEquipment()
        val ode = EquipmentPreset.grinders.first { it.name == "Fellow Ode Gen 2" }.makeEquipment()
        val kUltra = EquipmentPreset.grinders.first { it.name == "1Zpresso K-Ultra" }.makeEquipment()
        val timemore = EquipmentPreset.grinders.first { it.name == "Timemore C3" }.makeEquipment()

        assertEquals(24.0, comandante.grinder.defaultStartingValue(), 0.0)
        assertEquals(5.0, ode.grinder.defaultStartingValue(), 0.0)
        assertEquals(7.5, kUltra.grinder.defaultStartingValue(), 0.0)
        assertEquals(16.0, timemore.grinder.defaultStartingValue(), 0.0)
    }

    @Test
    fun defaultStartingValueFallsBackToRangeMidpointOrUnit() {
        val rangeSpec = GrinderSpec(unit = GrindUnit.CLICKS, step = 1.0, rangeNote = "15–25 clicks")
        assertEquals(20.0, rangeSpec.defaultStartingValue(), 0.0)

        val dialSpec = GrinderSpec(unit = GrindUnit.DIAL, step = 0.1)
        assertEquals(5.0, dialSpec.defaultStartingValue(), 0.0)

        val micronSpec = GrinderSpec(unit = GrindUnit.MICRONS, step = 10.0)
        assertEquals(600.0, micronSpec.defaultStartingValue(), 0.0)
    }

    @Test
    fun switchingGrindersDoesNotCarryOverNumber() {
        val prefs = FakeSharedPreferences()
        val setup = BrewSetupState(prefs, presets)

        val comandante = grinder("c40", "Comandante C40")
        val ode = grinder("ode2", "Fellow Ode Gen 2")

        // 1. Select Comandante C40: should default to 24.0 clicks
        setup.selectGrinder(comandante.id, comandante, emptyList())
        assertEquals("c40", setup.grinderId)
        assertEquals(24.0, setup.grindValue!!, 0.0)

        // 2. User adjusts Comandante to 26 clicks
        setup.setGrind(26.0)
        assertEquals(26.0, setup.grindValue!!, 0.0)

        // 3. User switches to Fellow Ode Gen 2: MUST NOT carry over 26 clicks!
        setup.selectGrinder(ode.id, ode, emptyList())
        assertEquals("ode2", setup.grinderId)
        assertEquals(5.0, setup.grindValue!!, 0.0) // Ode's default starting dial

        // 4. User adjusts Ode to dial 6.0
        setup.setGrind(6.0)
        assertEquals(6.0, setup.grindValue!!, 0.0)

        // 5. User switches back to Comandante: should remember 26 clicks, NOT Ode's 6.0!
        setup.selectGrinder(comandante.id, comandante, emptyList())
        assertEquals("c40", setup.grinderId)
        assertEquals(26.0, setup.grindValue!!, 0.0)

        // 6. User switches back to Ode: should remember 6.0, NOT Comandante's 26.0!
        setup.selectGrinder(ode.id, ode, emptyList())
        assertEquals("ode2", setup.grinderId)
        assertEquals(6.0, setup.grindValue!!, 0.0)

        // 7. Switching to null (no grinder) clears the numeric value
        setup.selectGrinder(null, null, emptyList())
        assertNull(setup.grinderId)
        assertNull(setup.grindValue)
    }

    @Test
    fun switchingToGrinderWithHistoryUsesHistoryIfNeverExplicitlySetInSetup() {
        val prefs = FakeSharedPreferences()
        val setup = BrewSetupState(prefs, presets)

        val kUltra = grinder("k-ultra", "1Zpresso K-Ultra")

        val history = listOf(
            Brew(id = "b1", grinderId = "k-ultra", recipeId = setup.recipe.id, grindValue = 7.8,
                rating = 5, feedback = setOf(TasteFeedback.PERFECT), date = System.currentTimeMillis() - 1000)
        )

        // Select K-Ultra: never set in setup yet, but has history with reference rating -> should use 7.8
        setup.selectGrinder(kUltra.id, kUltra, history)
        assertEquals(7.8, setup.grindValue!!, 0.0)

        // User explicitly sets to 8.0
        setup.setGrind(8.0)
        assertEquals(8.0, setup.grindValue!!, 0.0)

        // Switch away and back -> should remember the explicit 8.0
        val c40 = grinder("c40", "Comandante C40")
        setup.selectGrinder(c40.id, c40, history)
        assertEquals(24.0, setup.grindValue!!, 0.0)

        setup.selectGrinder(kUltra.id, kUltra, history)
        assertEquals(8.0, setup.grindValue!!, 0.0)
    }

    @Test
    fun remembersGrindAcrossInstancesViaPreferences() {
        val prefs = FakeSharedPreferences()
        val setup1 = BrewSetupState(prefs, presets)

        val ode = grinder("ode2", "Fellow Ode Gen 2")

        setup1.selectGrinder(ode.id, ode, emptyList())
        setup1.setGrind(5.3)

        // Create a new BrewSetupState instance simulating app restart with the same prefs
        val setup2 = BrewSetupState(prefs, presets)
        assertEquals("ode2", setup2.grinderId)
        assertEquals(5.3, setup2.grindValue!!, 0.01)
    }

    @Test
    fun testTwoIndependentSetupsAndMoveEspressoRecipe() {
        val prefs = FakeSharedPreferences()
        val espressoRecipe = presets.first { it.method == BrewMethod.ESPRESSO }

        val pourOver = BrewSetupState(prefs, presets, SetupScope.POUR_OVER)
        val espresso = BrewSetupState(prefs, presets, SetupScope.ESPRESSO)

        // Put espresso recipe in pour-over setup (simulating legacy state before tab split)
        pourOver.select(espressoRecipe)
        pourOver.dose = 18.5
        pourOver.grinderId = "g1"
        pourOver.pinGrind(3.2)
        pourOver.beanId = "b1"

        assertTrue(pourOver.recipe.method == BrewMethod.ESPRESSO)

        // Move to espresso setup
        val moved = BrewSetupState.moveEspressoRecipe(pourOver, espresso, presets)
        assertTrue(moved)

        // Espresso setup got the espresso recipe and parameters
        assertEquals(espressoRecipe.id, espresso.recipe.id)
        assertEquals(18.5, espresso.dose, 0.01)
        assertEquals("g1", espresso.grinderId)
        assertEquals(3.2, espresso.grindValue!!, 0.01)
        assertEquals("b1", espresso.beanId)

        // Pour-over setup now has a pour-over recipe
        assertTrue(pourOver.recipe.method != BrewMethod.ESPRESSO)

        // Independent keys saved to prefs
        assertEquals(espressoRecipe.id, prefs.getString("espresso.recipeID", null))
        assertEquals("g1", prefs.getString("espresso.grinderID", null))
        assertEquals("b1", prefs.getString("espresso.beanID", null))
        assertEquals(pourOver.recipe.id, prefs.getString("setup.recipeID", null))
    }
}
