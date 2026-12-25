package com.brewlog.app

import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.Equipment
import com.brewlog.app.domain.EquipmentType
import com.brewlog.app.domain.FilterFlow
import com.brewlog.app.domain.GrinderSpec
import com.brewlog.app.domain.PickerDate
import com.brewlog.app.domain.RoastLevel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZoneOffset

/** Editing a saved brew: its gear and its date. */
class BrewEditingTest {
    private val spec = GrinderSpec(step = 0.5)
    private val brew = Brew(
        brewerId = "b", brewerName = "V60", grinderId = "g", grinderName = "Old grinder", grinderSpec = spec,
        filterId = "f", filterName = "Abaca", filterFlow = FilterFlow.FAST, filterIdealRoast = RoastLevel.LIGHT,
    )

    @Test fun noneRemovesTheGearWithItsDetails() {
        val none = brew.withGear(brewerId = null, grinderId = null, filterId = null, gear = emptyList())
        assertEquals(listOf("", "", ""), listOf(none.brewerName, none.grinderName, none.filterName))
        listOf(none.brewerId, none.grinderId, none.grinderSpec, none.filterId, none.filterFlow, none.filterIdealRoast).forEach { assertNull(it) }
    }

    @Test fun anotherFilterBringsItsOwnDetails() {
        val plain = Equipment(id = "f2", name = "Plain", type = EquipmentType.FILTER)
        val changed = brew.withGear("b", "g", "f2", listOf(plain))
        assertEquals("Plain", changed.filterName)
        assertNull(changed.filterIdealRoast)
    }

    @Test fun unchangedGearStaysEvenWhenItWasDeleted() {
        assertEquals(brew, brew.withGear("b", "g", "f", emptyList()))
    }

    /** The picker works in UTC days: neither the time of the brew nor, west of Greenwich, the day may change. */
    @Test fun thePickedDayKeepsTheTimeOfTheBrew() {
        for (zone in listOf("Europe/Berlin", "America/Los_Angeles", "Pacific/Auckland").map(ZoneId::of)) {
            fun local(day: Int) = LocalDateTime.of(2026, 6, day, 7, 45).atZone(zone).toInstant().toEpochMilli()
            fun utc(day: Int) = LocalDateTime.of(2026, 6, day, 0, 0).toInstant(ZoneOffset.UTC).toEpochMilli()
            assertEquals(utc(20), PickerDate.toPicker(local(20), zone))
            assertEquals(local(18), PickerDate.fromPicker(utc(18), keepTimeOf = local(20), zone = zone))
        }
    }
}
