import AVFoundation

/// Reads the brew steps out loud with the system voice (on the device, no network).
final class VoicePrompter {
    static let shared = VoicePrompter()

    private let synthesizer = AVSpeechSynthesizer()
    /// By language, nil without a voice for it.
    private var voices: [String: AVSpeechSynthesisVoice?] = [:]

    /// A voice for the language of the app, in the user's preferred region if there is one.
    private func voice(_ language: String) -> AVSpeechSynthesisVoice? {
        if let known = voices[language] { return known }
        let preferred = Locale.preferredLanguages.first { $0.hasPrefix(language) }
        let voice = preferred.flatMap { AVSpeechSynthesisVoice(language: $0) }
            ?? AVSpeechSynthesisVoice(language: language == "en" ? "en-US" : "\(language)-\(language.uppercased())")
        voices.updateValue(voice, forKey: language)
        return voice
    }

    private init() {
        // Shares the session set up by `SoundPlayer` (plays in silent mode if that's enabled, mixes with music).
        synthesizer.usesApplicationAudioSession = true
    }

    /// Speaks after the chime has started, replacing anything still being said.
    /// The text is made here: without a voice for the app's language it is made and spoken in English.
    func say(_ text: @autoclosure () -> String, delay: TimeInterval = 0.35) {
        guard AppSettings.voicePrompts else { return }
        let language = Lang.current
        let voice = voice(language)
        if voice == nil { Lang.current = "en" }
        let utterance = AVSpeechUtterance(string: text())
        Lang.current = language
        utterance.voice = voice ?? self.voice("en")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        utterance.volume = Float(AppSettings.soundVolume)
        utterance.preUtteranceDelay = delay
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        synthesizer.speak(utterance)
    }

    func stop() {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
    }
}
