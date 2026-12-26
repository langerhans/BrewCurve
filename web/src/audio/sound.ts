import type { BrewCue } from '../brewing/brewSession'
import type { AppSettings, SoundTheme } from '../domain/models'

interface Note { frequency: number; delay: number; gain: number }

const CUES: Record<BrewCue, { notes: Note[]; decay: number; duration: number }> = {
  // E6: single, short, soft ping
  target: { notes: [{ frequency: 1318.5, delay: 0, gain: 0.9 }], decay: 9, duration: 0.55 },
  // A5 → E6 rising chime
  nextStep: { notes: [{ frequency: 880, delay: 0, gain: 0.8 }, { frequency: 1318.5, delay: 0.13, gain: 0.7 }], decay: 5, duration: 1.3 },
  // C6 → G5 → E5 calm, descending
  finish: {
    notes: [{ frequency: 1046.5, delay: 0, gain: 0.7 }, { frequency: 784, delay: 0.2, gain: 0.7 }, { frequency: 659.3, delay: 0.4, gain: 0.8 }],
    decay: 3.5, duration: 2,
  },
  tick: { notes: [{ frequency: 1760, delay: 0, gain: 0.35 }], decay: 35, duration: 0.12 },
}

/** The tone of a theme: [frequency ratio, gain, extra decay] per partial, on top of the notes above. Same on iOS and Android. */
const VOICES: Record<SoundTheme, { partials: [number, number, number][]; pitch: number; decay: number; attack: number; level: number }> = {
  chime: { partials: [[1, 1, 0], [2, 0.3, 0.8], [3.01, 0.1, 1.6]], pitch: 1, decay: 1, attack: 0.008, level: 0.32 },
  marimba: { partials: [[1, 1, 0], [3.93, 0.35, 3], [9.2, 0.08, 6]], pitch: 0.5, decay: 1.8, attack: 0.003, level: 0.4 },
  bowl: { partials: [[1, 1, 0], [2.71, 0.45, 0.4], [5.15, 0.18, 1]], pitch: 0.5, decay: 0.5, attack: 0.02, level: 0.24 },
  soft: { partials: [[1, 1, 0], [2, 0.08, 0]], pitch: 0.5, decay: 0.9, attack: 0.03, level: 0.4 },
  digital: { partials: [[1, 0.8, 0], [3, 0.25, 0], [5, 0.12, 0]], pitch: 1, decay: 1.3, attack: 0.004, level: 0.26 },
}

const VIBRATION: Record<BrewCue, number | number[]> = { target: 20, tick: 10, nextStep: [30, 60, 30], finish: [40, 80, 40] }

/**
 * Synthesizes soft bell-like cues with Web Audio (same synthesis as iOS/Android: a fundamental with quickly
 * decaying partials, soft attack, exponential decay). Browsers only allow audio after a user gesture, so
 * [unlock] is called on every tap.
 */
export class SoundPlayer {
  private context: AudioContext | null = null
  private buffers = new Map<string, AudioBuffer>()

  constructor(private readonly settings: () => AppSettings) {}

  unlock(): void {
    try {
      // iOS 17+: play even when the ring/silent switch is set to silent.
      const session = (navigator as Navigator & { audioSession?: { type: string } }).audioSession
      if (session) session.type = this.settings().silentModeSound ? 'playback' : 'ambient'
      if (!this.context) {
        const Context = window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext
        if (!Context) return
        this.context = new Context()
      }
      this.resume()
    } catch {
      // Audio unavailable: cues are silent.
    }
  }

  /** Audio stops while the app is in the background; iPhone calls that 'interrupted' instead of 'suspended'. */
  resume(): void {
    if (this.context && this.context.state !== 'running') this.context.resume().catch(() => undefined)
  }

  cue(cue: BrewCue): void {
    const s = this.settings()
    if (s.soundEnabled) this.play(cue)
    if (s.hapticsEnabled && 'vibrate' in navigator) {
      try {
        navigator.vibrate(VIBRATION[cue])
      } catch {
        // ignore
      }
    }
  }

  private play(cue: BrewCue): void {
    this.unlock()
    const context = this.context
    if (!context) return
    const theme = this.settings().soundTheme
    const key = `${theme}.${cue}`
    const buffer = this.buffers.get(key) ?? this.render(context, cue, theme)
    this.buffers.set(key, buffer)
    const source = context.createBufferSource()
    const gain = context.createGain()
    gain.gain.value = this.settings().soundVolume
    source.buffer = buffer
    source.connect(gain).connect(context.destination)
    source.start()
  }

  private render(context: AudioContext, cue: BrewCue, theme: SoundTheme): AudioBuffer {
    const voice = VOICES[theme]
    const { notes } = CUES[cue]
    // The countdown tick stays short in every theme.
    const decay = CUES[cue].decay * (cue === 'tick' ? 1 : voice.decay)
    const duration = CUES[cue].duration * (cue === 'tick' ? 1 : Math.max(1, 1 / voice.decay))
    const rate = context.sampleRate
    const frames = Math.floor(duration * rate)
    const fadeOut = Math.floor(0.03 * rate)
    const buffer = context.createBuffer(1, frames, rate)
    const channel = buffer.getChannelData(0)
    for (let i = 0; i < frames; i++) {
      const t = i / rate
      let sample = 0
      for (const note of notes) {
        if (t < note.delay) continue
        const lt = t - note.delay
        const envelope = Math.min(1, lt / voice.attack) * Math.exp(-lt * decay)
        const w = 2 * Math.PI * note.frequency * voice.pitch * lt
        for (const [ratio, gain, extra] of voice.partials) {
          sample += note.gain * envelope * gain * Math.exp(-lt * decay * extra) * Math.sin(ratio * w)
        }
      }
      let value = sample * voice.level
      const remaining = frames - i
      if (remaining < fadeOut) value *= remaining / fadeOut
      channel[i] = value
    }
    return buffer
  }
}

/** Keeps the screen on while brewing (Screen Wake Lock API). */
export class WakeLock {
  private lock: WakeLockSentinel | null = null
  private wanted = false

  constructor() {
    document.addEventListener('visibilitychange', () => {
      if (this.wanted && document.visibilityState === 'visible') void this.acquire()
    })
  }

  async request(): Promise<void> {
    this.wanted = true
    await this.acquire()
  }

  release(): void {
    this.wanted = false
    void this.lock?.release().catch(() => undefined)
    this.lock = null
  }

  private async acquire(): Promise<void> {
    try {
      if ('wakeLock' in navigator && !this.lock) {
        this.lock = await navigator.wakeLock.request('screen')
        this.lock.addEventListener('release', () => {
          this.lock = null
        })
      }
    } catch {
      // Not supported or denied: the screen may dim.
    }
  }
}
