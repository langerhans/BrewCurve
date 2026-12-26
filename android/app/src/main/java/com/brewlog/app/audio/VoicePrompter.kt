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
class VoicePrompter(private val context: Context, private val settings: () -> AppSettings) {
    private var ready = false
    private var spoken: Locale? = null
    private var tts: TextToSpeech = connect()

    /** Without an engine on the phone [onResult] gets false, and [say] stays silent. */
    private fun connect(onResult: (Boolean) -> Unit = {}) = TextToSpeech(context.applicationContext) { status ->
        ready = status == TextToSpeech.SUCCESS
        if (ready) StepAnnouncement.hasVoice = { tts.isLanguageAvailable(Locale.forLanguageTag(it)) >= TextToSpeech.LANG_AVAILABLE }
        onResult(ready)
    }

    /** The voice of the app's language, or an English one: then [StepAnnouncement] writes English too. */
    private fun useLanguage() {
        val language = if (Lang.language == "en" || StepAnnouncement.inEnglish) Locale.getDefault().takeIf { it.language == "en" } ?: Locale.US
            else appLocale()
        if (language == spoken) return
        tts.language = language
        spoken = language
    }

    /** Speaks right away, replacing anything still being said. */
    fun say(text: String) {
        if (ready && settings().voicePrompts) speak(text)
    }

    /**
     * The test button. Tells [onResult] whether there is an engine that speaks. When there was none, it looks again: one
     * may have been installed or turned on since the app started.
     */
    fun test(text: () -> String, onResult: (Boolean) -> Unit) {
        if (ready && speak(text())) return onResult(true)
        ready = false
        spoken = null
        tts.shutdown()
        tts = connect { found -> onResult(found && speak(text())) }
    }

    private fun speak(text: String): Boolean {
        useLanguage()
        val params = Bundle().apply { putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, settings().soundVolume.toFloat()) }
        return tts.speak(text, TextToSpeech.QUEUE_FLUSH, params, "brewlog") == TextToSpeech.SUCCESS
    }

    fun stop() {
        if (ready) tts.stop()
    }
}
