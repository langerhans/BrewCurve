package com.brewlog.app

import com.brewlog.app.ui.components.ShownUnasked
import org.junit.Assert.assertEquals
import org.junit.Test

/** What the right half of an unfolded phone shows while nothing was tapped in the list. */
class ShownUnaskedTest {
    private val all = setOf("new", "older", "oldest")
    private fun next(last: ShownUnasked?, basis: String, choice: String?, exists: Set<String> = all) =
        ShownUnasked.next(last, basis, choice) { it in exists }

    @Test fun ratingABrewDoesNotSwapItForTheNextOneToReview() {
        val before = next(null, "to review", "new")
        assertEquals("new", before.id)
        // Rated: it drops out of the filter, so the first one left is another brew.
        assertEquals("new", next(before, "to review", "older").id)
    }

    @Test fun anotherFilterOrANewBrewChoosesAgain() {
        val before = next(null, "to review", "older")
        assertEquals("new", next(before, "all", "new").id)
    }

    @Test fun aDeletedItemMakesRoomForTheNextOne() {
        val before = next(null, "all", "new")
        assertEquals("older", next(before, "all", "older", exists = setOf("older", "oldest")).id)
    }

    @Test fun fillsUpOnceThereIsSomethingToShow() {
        assertEquals("new", next(next(null, "all", null), "all", "new").id)
    }
}
