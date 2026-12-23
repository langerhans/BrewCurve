package com.brewlog.app.domain

import kotlin.math.roundToLong

/** What the voice prompts say during a brew, so you don't need to look at the screen while pouring. Port of StepAnnouncement.swift. */
object StepAnnouncement {
    /** Seconds before a step when it is announced ahead. */
    const val LEAD_TIME = 5.0

    /** Set by the voice: whether it can speak a language. Without a voice for the app's language it all is said in English. */
    var hasVoice: (language: String) -> Boolean = { true }

    val inEnglish: Boolean get() = Lang.language != "en" && !hasVoice(Lang.language)

    /** Like the app's tr, but in English when there is no voice for its language. */
    private fun tr(key: String, vararg args: Pair<String, Any>): String =
        if (inEnglish) args.fold(key) { text, (name, value) -> text.replace("{$name}", "$value") }
        else com.brewlog.app.domain.tr(key, *args)

    val FINISHED: String get() = tr("Brew time reached.")

    /** Spoken at the start of a step, e.g. "Pour to 150 grams." */
    fun text(step: RecipeStep): String {
        val target = step.target?.roundToLong()
        val sentence = when (step.kind) {
            StepKind.BLOOM -> if (target == null) tr("Bloom.") else tr("Bloom to {grams}.", "grams" to grams(target))
            StepKind.POUR -> if (target == null) tr("Pour.") else tr("Pour to {grams}.", "grams" to grams(target))
            StepKind.EXTRACT -> if (target == null) tr("Extract.") else tr("Extract to {grams}.", "grams" to grams(target))
            StepKind.SWIRL -> tr("Swirl gently.")
            StepKind.STIR -> tr("Stir.")
            StepKind.CLOSE_VALVE -> tr("Close the valve.")
            StepKind.OPEN_VALVE -> tr("Open the valve.")
            StepKind.REMOVE -> tr("Remove the dripper.")
            StepKind.PREINFUSE -> tr("Pre-infusion.")
        }
        return spokenNote(step)?.let { "$sentence $it" } ?: sentence
    }

    /** Spoken a few seconds before a step, e.g. "Next, pour to 250 grams." */
    fun preview(step: RecipeStep): String {
        val target = step.target?.roundToLong()
        return when (step.kind) {
            StepKind.BLOOM -> if (target == null) tr("Next, bloom.") else tr("Next, bloom to {grams}.", "grams" to grams(target))
            StepKind.POUR -> if (target == null) tr("Next, pour.") else tr("Next, pour to {grams}.", "grams" to grams(target))
            StepKind.EXTRACT -> if (target == null) tr("Next, extract.") else tr("Next, extract to {grams}.", "grams" to grams(target))
            StepKind.SWIRL -> tr("Next, swirl gently.")
            StepKind.STIR -> tr("Next, stir.")
            StepKind.CLOSE_VALVE -> tr("Next, close the valve.")
            StepKind.OPEN_VALVE -> tr("Next, open the valve.")
            StepKind.REMOVE -> tr("Next, remove the dripper.")
            StepKind.PREINFUSE -> tr("Next, pre-infusion.")
        }
    }

    fun grams(value: Double): String = grams(value.roundToLong())

    private fun grams(value: Long): String = tr(if (value == 1L) "{n} gram" else "{n} grams", "n" to value)

    fun mentionsGrams(note: String): Boolean = AMOUNT.containsMatchIn(note)

    private val AMOUNT = Regex("\\d\\s?(g|gramm?s?|ml)\\b", RegexOption.IGNORE_CASE)

    /** Short notes are read out, long ones would run into the next step. */
    private fun spokenNote(step: RecipeStep): String? {
        val note = if (inEnglish) step.note else step.note?.let { step.shownNote }
        val trimmed = note?.trim()
        if (trimmed.isNullOrEmpty() || trimmed.length > 80) return null
        // "Pour to 190 g" in a note is for the recipe's own dose: the sentence above already says today's amount.
        if (mentionsGrams(trimmed)) return null
        return if (trimmed.endsWith(".") || trimmed.endsWith("!")) trimmed else "$trimmed."
    }
}
