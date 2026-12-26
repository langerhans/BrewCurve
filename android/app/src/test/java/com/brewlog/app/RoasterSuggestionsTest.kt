package com.brewlog.app

import com.brewlog.app.domain.RoasterSuggestions
import org.junit.Assert.assertEquals
import org.junit.Test

class RoasterSuggestionsTest {
    @Test fun eachRoasterOnceMostUsedFirst() =
        assertEquals(listOf("Bonanza", "April", "Fjord"), RoasterSuggestions.all(listOf("Fjord", "  Bonanza ", "bonanza", "", "April", "Bonanza")))

    @Test fun typingFiltersByNameStartFirst() {
        val known = listOf("Coffee Collective", "La Cabra", "Calendar Coffee")
        assertEquals(listOf("Calendar Coffee", "La Cabra"), RoasterSuggestions.matching(known, "ca"))
        assertEquals(listOf("Coffee Collective", "Calendar Coffee"), RoasterSuggestions.matching(known, "COFFEE"))
        assertEquals("nothing when the name is already known", emptyList<String>(), RoasterSuggestions.matching(listOf("La Cabra"), "la cabra"))
        assertEquals("an empty query shows the list", listOf("A", "B"), RoasterSuggestions.matching(listOf("A", "B"), " "))
    }
}
