package com.brewlog.app.audio

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import com.brewlog.app.brewing.BrewCue
import com.brewlog.app.domain.AppSettings
import com.brewlog.app.domain.SoundTheme
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Synthesizes soft bell-like cues at runtime (no audio assets). Same synthesis as SoundPlayer.swift:
 * a fundamental with quickly decaying partials, a soft attack and an exponential decay.
 */
class SoundPlayer(private val settings: () -> AppSettings) {
    private data class Note(val frequency: Double, val delay: Double, val gain: Double)

    private val sampleRate = 44_100
    private val main = Handler(Looper.getMainLooper())

    /** The tone of a theme, on top of the notes below. Same numbers on iOS and the web. */
    private class Voice(val partials: List<Partial>, val pitch: Double, val decay: Double, val attack: Double, val level: Double)
    private class Partial(val ratio: Double, val gain: Double, val extraDecay: Double)

    private fun voice(theme: SoundTheme): Voice = when (theme) {
        SoundTheme.CHIME -> Voice(listOf(Partial(1.0, 1.0, 0.0), Partial(2.0, 0.3, 0.8), Partial(3.01, 0.1, 1.6)), 1.0, 1.0, 0.008, 0.32)
        SoundTheme.MARIMBA -> Voice(listOf(Partial(1.0, 1.0, 0.0), Partial(3.93, 0.35, 3.0), Partial(9.2, 0.08, 6.0)), 0.5, 1.8, 0.003, 0.4)
        SoundTheme.BOWL -> Voice(listOf(Partial(1.0, 1.0, 0.0), Partial(2.71, 0.45, 0.4), Partial(5.15, 0.18, 1.0)), 0.5, 0.5, 0.02, 0.24)
        SoundTheme.SOFT -> Voice(listOf(Partial(1.0, 1.0, 0.0), Partial(2.0, 0.08, 0.0)), 0.5, 0.9, 0.03, 0.4)
        SoundTheme.DIGITAL -> Voice(listOf(Partial(1.0, 0.8, 0.0), Partial(3.0, 0.25, 0.0), Partial(5.0, 0.12, 0.0)), 1.0, 1.3, 0.004, 0.26)
    }

    private val buffers = mutableMapOf<Pair<SoundTheme, BrewCue>, ShortArray>()

    private fun buffer(theme: SoundTheme, cue: BrewCue): ShortArray = buffers.getOrPut(theme to cue) {
        val voice = voice(theme)
        when (cue) {
            // E6: single, short, soft ping
            BrewCue.TARGET -> render(voice, listOf(Note(1318.5, 0.0, 0.9)), decay = 9.0, duration = 0.55)
            // A5 → E6 rising chime
            BrewCue.NEXT_STEP -> render(voice, listOf(Note(880.0, 0.0, 0.8), Note(1318.5, 0.13, 0.7)), decay = 5.0, duration = 1.3)
            // C6 → G5 → E5 calm, descending
            BrewCue.FINISH -> render(
                voice, listOf(Note(1046.5, 0.0, 0.7), Note(784.0, 0.2, 0.7), Note(659.3, 0.4, 0.8)), decay = 3.5, duration = 2.0,
            )
            // The countdown tick stays short in every theme.
            BrewCue.TICK -> render(voice, listOf(Note(1760.0, 0.0, 0.35)), decay = 35.0, duration = 0.12, stretch = false)
        }
    }

    fun play(cue: BrewCue) {
        val s = settings()
        if (!s.soundEnabled) return
        val pcm = buffer(s.soundTheme, cue)
        // Media plays even when the ringer is silent; sonification follows the ringer.
        val usage = if (s.silentModeSound) AudioAttributes.USAGE_MEDIA else AudioAttributes.USAGE_ASSISTANCE_SONIFICATION
        val track = try {
            AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder().setUsage(usage).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build(),
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(sampleRate)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build(),
                )
                .setTransferMode(AudioTrack.MODE_STATIC)
                .setBufferSizeInBytes(pcm.size * 2)
                .build()
        } catch (e: Exception) {
            return
        }
        track.write(pcm, 0, pcm.size)
        track.setVolume(s.soundVolume.toFloat())
        track.play()
        main.postDelayed({ track.release() }, pcm.size * 1000L / sampleRate + 300)
    }

    private fun render(voice: Voice, notes: List<Note>, decay: Double, duration: Double, stretch: Boolean = true): ShortArray {
        val fade = if (stretch) decay * voice.decay else decay
        val length = if (stretch) duration * max(1.0, 1 / voice.decay) else duration
        val frames = (length * sampleRate).toInt()
        val fadeOut = (0.03 * sampleRate).toInt()
        return ShortArray(frames) { i ->
            val t = i.toDouble() / sampleRate
            var sample = 0.0
            for (note in notes) {
                if (t < note.delay) continue
                val lt = t - note.delay
                val envelope = min(1.0, lt / voice.attack) * exp(-lt * fade)
                val w = 2 * PI * note.frequency * voice.pitch * lt
                for (partial in voice.partials) {
                    sample += note.gain * envelope * partial.gain * exp(-lt * fade * partial.extraDecay) * sin(partial.ratio * w)
                }
            }
            var value = sample * voice.level
            val remaining = frames - i
            if (remaining < fadeOut) value *= remaining.toDouble() / fadeOut
            (value.coerceIn(-1.0, 1.0) * Short.MAX_VALUE).toInt().toShort()
        }
    }
}

class Haptics(context: Context, private val settings: () -> AppSettings) {
    private val vibrator: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
    } else {
        @Suppress("DEPRECATION")
        context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
    }

    fun play(cue: BrewCue) {
        val v = vibrator ?: return
        if (!settings().hapticsEnabled || !v.hasVibrator()) return
        val effect = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            when (cue) {
                BrewCue.TARGET, BrewCue.TICK -> VibrationEffect.createPredefined(VibrationEffect.EFFECT_TICK)
                BrewCue.NEXT_STEP, BrewCue.FINISH -> VibrationEffect.createPredefined(VibrationEffect.EFFECT_DOUBLE_CLICK)
            }
        } else {
            VibrationEffect.createOneShot(if (cue == BrewCue.TARGET || cue == BrewCue.TICK) 20L else 60L, VibrationEffect.DEFAULT_AMPLITUDE)
        }
        v.vibrate(effect)
    }

    fun tap() {
        val v = vibrator ?: return
        if (!settings().hapticsEnabled || !v.hasVibrator()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            v.vibrate(VibrationEffect.createPredefined(VibrationEffect.EFFECT_TICK))
        }
    }
}
