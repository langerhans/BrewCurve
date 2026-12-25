package com.brewlog.app

import com.brewlog.app.analysis.BeanCost
import com.brewlog.app.analysis.BrewStats
import com.brewlog.app.analysis.statsEntry
import com.brewlog.app.domain.AppData
import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.currencySymbol
import com.brewlog.app.domain.money
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.util.Locale

/** Same scenarios as BeanCostTests.swift. */
class BeanCostTest {
    @Test fun aCupCostsItsShareOfTheBag() {
        assertEquals(0.9, BeanCost.of(15.0, 15.0, 250.0)!!, 1e-9)
        assertEquals(0.9, BeanCost.of(15.0, Bean(price = 15.0))!!, 1e-9)
        assertNull(BeanCost.of(15.0, Bean()))
        assertNull(BeanCost.of(15.0, null))
        assertNull(BeanCost.of(15.0, 15.0, 0.0))
        assertNull(BeanCost.of(0.0, 15.0, 250.0))
        assertNull(BeanCost.of(15.0, -2.0, 250.0))
    }

    @Test fun statisticsCountOnlyBrewsWithAPrice() {
        fun entry(cost: Double?) = Brew(date = 1_000, dose = 15.0).statsEntry(cost = cost)
        val summary = BrewStats.summary(listOf(entry(1.0), entry(0.5), entry(null)), espresso = false, since = null, now = 2_000)
        assertEquals(0.75, summary.averageCost!!, 1e-9)
        assertEquals(1.5, summary.totalCost, 1e-9)
        assertEquals(2, summary.costCount)
        assertNull(BrewStats.summary(listOf(entry(null)), espresso = false, since = null, now = 2_000).averageCost)
    }

    @Test fun thePriceIsInTheBackupAndOldOnesHaveNone() {
        val json = Json { ignoreUnknownKeys = true }
        val data = AppData(beans = listOf(Bean(name = "Guji", price = 12.5)))
        assertEquals(12.5, json.decodeFromString<AppData>(json.encodeToString(AppData.serializer(), data)).beans.single().price!!, 0.0)
        assertNull(json.decodeFromString<AppData>("""{"beans":[{"name":"Guji"}]}""").beans.single().price)
    }

    @Test fun moneyInTheCurrencyOfTheRegion() {
        assertEquals("0,90 €", money(0.9, Locale.GERMANY).replace('\u00A0', ' '))
        assertEquals("$0.90", money(0.9, Locale.US))
        assertEquals("€", currencySymbol(Locale.GERMANY))
        // A device without a region: no wrong currency.
        assertEquals("0.90", money(0.9, Locale.ENGLISH))
        assertEquals("", currencySymbol(Locale.ENGLISH))
    }
}
