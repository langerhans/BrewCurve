package com.brewlog.app.audio

import android.content.Context
import android.os.Bundle
import android.speech.tts.TextToSpeech
import com.brewlog.app.domain.AppSettings
import com.brewlog.app.domain.Lang
import com.brewlog.app.domain.StepAnnouncement
import com.brewlog.app.domain.appLocale
import java.util.Locale

/** Reads the brew steps out loud with the system text-to-speech engine (on the device). Port of VoicePrompter.swift. */
class VoicePrompter(context: Context, private val settings: () -> AppSettings) {
    private var ready = false
    private val tts: TextToSpeech = TextToSpeech(context.applicationContext) { status ->
        ready = status == TextToSpeech.SUCCESS
        if (ready) StepAnnouncement.hasVoice = { tts.isLanguageAvailable(Locale.forLanguageTag(it)) >= TextToSpeech.LANG_AVAILABLE }
    }
    private var spoken: Locale? = null

    /** The voice of the app's language, or an English one: then [StepAnnouncement] writes English too. */
    private fun useLanguage() {
        val language = if (Lang.language == "en" || StepAnnouncement.inEnglish) Locale.getDefault().takeIf { it.language == "en" } ?: Locale.US
            else appLocale()
        if (language == spoken) return
        tts.language = language
        spoken = language
    }

    /** Speaks right away, replacing anything still being said. [force] ignores the setting (test button). */
    fun say(text: String, force: Boolean = false) {
        if (!ready || (!force && !settings().voicePrompts)) return
        useLanguage()
        val params = Bundle().apply { putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, settings().soundVolume.toFloat()) }
        tts.speak(text, TextToSpeech.QUEUE_FLUSH, params, "brewlog")
    }

    fun stop() {
        if (ready) tts.stop()
    }
}
