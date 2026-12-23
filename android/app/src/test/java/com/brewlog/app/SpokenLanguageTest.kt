package com.brewlog.app

import com.brewlog.app.domain.RecipeStep
import com.brewlog.app.domain.StepAnnouncement
import com.brewlog.app.domain.StepKind
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Test

/** The voice prompts speak the app's language, or English when the phone has no voice for it. */
class SpokenLanguageTest {
    private val pour = RecipeStep(StepKind.POUR, 45.0, 150.0)

    @After fun reset() {
        StepAnnouncement.hasVoice = { true }
        loadLanguage("en")
    }

    @Test fun speaksGerman() {
        loadLanguage("de")
        assertEquals("Bis 150 Gramm aufgießen.", StepAnnouncement.text(pour))
        assertEquals("Als Nächstes: bis 150 Gramm aufgießen.", StepAnnouncement.preview(pour))
    }

    @Test fun speaksEnglishWithoutAGermanVoice() {
        loadLanguage("de")
        StepAnnouncement.hasVoice = { false }
        assertEquals("Pour to 150 grams.", StepAnnouncement.text(pour))
        assertEquals("Next, pour to 150 grams.", StepAnnouncement.preview(pour))
        assertEquals("Brew time reached.", StepAnnouncement.FINISHED)
    }
}
