import AVFoundation
import UIKit

enum BrewCue: CaseIterable {
    /// Short, high, soft "ding" just before the pour target is reached.
    case target
    /// Gentle two-note chime: time for the next step.
    case nextStep
    /// Calm three-note phrase: target brew time reached.
    case finish
    /// Very soft tick for the 3-2-1 countdown.
    case tick
}

/// How the brew cues sound (Settings → Sound, haptics & voice).
enum SoundTheme: String, CaseIterable, Identifiable {
    case chime, marimba, bowl, soft, digital

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chime: return tr("Chime")
        case .marimba: return tr("Marimba")
        case .bowl: return tr("Singing bowl")
        case .soft: return tr("Soft")
        case .digital: return tr("Digital")
        }
    }

    struct Partial {
        let ratio: Double
        let gain: Double
        let extraDecay: Double
    }

    /// The tone of the theme, on top of each cue's notes. Same numbers on Android and the web.
    struct Voice {
        let partials: [Partial]
        let pitch: Double
        let decay: Double
        let attack: Double
        let level: Double
    }

    var voice: Voice {
        switch self {
        case .chime:
            return Voice(partials: [Partial(ratio: 1, gain: 1, extraDecay: 0), Partial(ratio: 2, gain: 0.3, extraDecay: 0.8),
                                    Partial(ratio: 3.01, gain: 0.1, extraDecay: 1.6)],
                         pitch: 1, decay: 1, attack: 0.008, level: 0.32)
        case .marimba:
            return Voice(partials: [Partial(ratio: 1, gain: 1, extraDecay: 0), Partial(ratio: 3.93, gain: 0.35, extraDecay: 3),
                                    Partial(ratio: 9.2, gain: 0.08, extraDecay: 6)],
                         pitch: 0.5, decay: 1.8, attack: 0.003, level: 0.4)
        case .bowl:
            return Voice(partials: [Partial(ratio: 1, gain: 1, extraDecay: 0), Partial(ratio: 2.71, gain: 0.45, extraDecay: 0.4),
                                    Partial(ratio: 5.15, gain: 0.18, extraDecay: 1)],
                         pitch: 0.5, decay: 0.5, attack: 0.02, level: 0.24)
        case .soft:
            return Voice(partials: [Partial(ratio: 1, gain: 1, extraDecay: 0), Partial(ratio: 2, gain: 0.08, extraDecay: 0)],
                         pitch: 0.5, decay: 0.9, attack: 0.03, level: 0.4)
        case .digital:
            return Voice(partials: [Partial(ratio: 1, gain: 0.8, extraDecay: 0), Partial(ratio: 3, gain: 0.25, extraDecay: 0),
                                    Partial(ratio: 5, gain: 0.12, extraDecay: 0)],
                         pitch: 1, decay: 1.3, attack: 0.004, level: 0.26)
        }
    }
}

/// Synthesizes soft bell-like cues at runtime (no audio assets needed) and plays them with low latency.
final class SoundPlayer {
    static let shared = SoundPlayer()

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let sampleRate: Double = 44_100
    private lazy var format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
    private var buffers: [BrewCue: AVAudioPCMBuffer] = [:]
    /// The theme the buffers were rendered with.
    private var renderedTheme: SoundTheme?
    private var isConfigured = false

    private init() {}

    func prepare() {
        let session = AVAudioSession.sharedInstance()
        let category: AVAudioSession.Category = AppSettings.silentModeSound ? .playback : .ambient
        try? session.setCategory(category, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)

        if !isConfigured {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            isConfigured = true
        }
        if renderedTheme != AppSettings.soundTheme { renderAll(AppSettings.soundTheme) }
        if !engine.isRunning {
            do { try engine.start() } catch { print("Audio engine failed: \(error)") }
        }
    }

    /// Stops the audio engine so the app can suspend in the background. `play` starts it again when needed.
    func stop() {
        guard engine.isRunning else { return }
        player.stop()
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Plays the sound (if enabled) and the matching haptic (if enabled).
    func cue(_ cue: BrewCue) {
        if AppSettings.soundEnabled { play(cue) }
        if AppSettings.hapticsEnabled { Haptics.play(cue) }
    }

    func play(_ cue: BrewCue) {
        if !engine.isRunning { prepare() }
        // iOS can refuse to start the engine (e.g. during a call), and a player on a stopped engine raises an exception.
        // Skip the sound then; the next one tries again.
        guard engine.isRunning, let buffer = buffers[cue] else { return }
        player.volume = Float(AppSettings.soundVolume)
        player.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        if !player.isPlaying { player.play() }
    }

    // MARK: Synthesis

    private struct Note {
        let frequency: Double
        let delay: Double
        let gain: Double
    }

    private func renderAll(_ theme: SoundTheme) {
        let voice = theme.voice
        renderedTheme = theme
        // E6 – single, short, soft ping
        buffers[.target] = render(voice, notes: [Note(frequency: 1318.5, delay: 0, gain: 0.9)], decay: 9, duration: 0.55)
        // A5 → E6 rising chime
        buffers[.nextStep] = render(voice, notes: [Note(frequency: 880, delay: 0, gain: 0.8),
                                            Note(frequency: 1318.5, delay: 0.13, gain: 0.7)],
                                    decay: 5, duration: 1.3)
        // C6 → G5 → E5 calm, descending
        buffers[.finish] = render(voice, notes: [Note(frequency: 1046.5, delay: 0, gain: 0.7),
                                          Note(frequency: 784, delay: 0.2, gain: 0.7),
                                          Note(frequency: 659.3, delay: 0.4, gain: 0.8)],
                                  decay: 3.5, duration: 2.0)
        // The countdown tick stays short in every theme.
        buffers[.tick] = render(voice, notes: [Note(frequency: 1760, delay: 0, gain: 0.35)], decay: 35, duration: 0.12, stretch: false)
    }

    /// Bell/marimba-like tone: a fundamental with quickly decaying partials, a soft attack and an exponential decay.
    private func render(_ voice: SoundTheme.Voice, notes: [Note], decay: Double, duration: Double, stretch: Bool = true) -> AVAudioPCMBuffer? {
        let fade = stretch ? decay * voice.decay : decay
        let length = stretch ? duration * max(1, 1 / voice.decay) : duration
        let frameCount = AVAudioFrameCount(length * sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frameCount
        let fadeOutFrames = Int(0.03 * sampleRate)

        for i in 0..<Int(frameCount) {
            let t = Double(i) / sampleRate
            var sample = 0.0
            for note in notes where t >= note.delay {
                let lt = t - note.delay
                let attack = min(1, lt / voice.attack)
                let envelope = attack * exp(-lt * fade)
                let w = 2 * Double.pi * note.frequency * voice.pitch * lt
                for partial in voice.partials {
                    let strength = note.gain * envelope * partial.gain * exp(-lt * fade * partial.extraDecay)
                    sample += strength * sin(partial.ratio * w)
                }
            }
            var value = sample * voice.level
            let remaining = Int(frameCount) - i
            if remaining < fadeOutFrames { value *= Double(remaining) / Double(fadeOutFrames) }
            channel[i] = Float(value)
        }
        return buffer
    }
}

enum Haptics {
    static func play(_ cue: BrewCue) {
        switch cue {
        case .target:
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.9)
        case .nextStep:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .finish:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .tick:
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.5)
        }
    }

    static func tap() {
        guard AppSettings.hapticsEnabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
