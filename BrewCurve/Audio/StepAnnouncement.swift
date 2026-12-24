import Foundation

/// What the voice prompts say during a brew (see `VoicePrompter`), so you don't need to look at the screen while pouring.
enum StepAnnouncement {
    /// Seconds before a step when it is announced ahead.
    static let leadTime = 5.0

    /// Spoken at the start of a step, e.g. "Pour to 150 grams."
    static func text(for step: RecipeStep) -> String {
        let amount = step.target.map(grams)
        var sentence: String
        switch step.kind {
        case .bloom: sentence = amount.map { tr("Bloom to {amount}.", ["amount": $0]) } ?? tr("Bloom.")
        case .pour: sentence = amount.map { tr("Pour to {amount}.", ["amount": $0]) } ?? tr("Pour.")
        case .extract: sentence = amount.map { tr("Extract to {amount}.", ["amount": $0]) } ?? tr("Extract.")
        case .swirl: sentence = tr("Swirl gently.")
        case .stir: sentence = tr("Stir.")
        case .closeValve: sentence = tr("Close the valve.")
        case .openValve: sentence = tr("Open the valve.")
        case .remove: sentence = tr("Remove the dripper.")
        case .preinfuse: sentence = tr("Pre-infusion.")
        }
        if let note = spokenNote(step) { sentence += " " + note }
        return sentence
    }

    /// Spoken a few seconds before a step, e.g. "Next, pour to 250 grams."
    static func preview(for step: RecipeStep) -> String {
        let amount = step.target.map(grams)
        switch step.kind {
        case .bloom: return amount.map { tr("Next, bloom to {amount}.", ["amount": $0]) } ?? tr("Next, bloom.")
        case .pour: return amount.map { tr("Next, pour to {amount}.", ["amount": $0]) } ?? tr("Next, pour.")
        case .extract: return amount.map { tr("Next, extract to {amount}.", ["amount": $0]) } ?? tr("Next, extract.")
        case .swirl: return tr("Next, swirl gently.")
        case .stir: return tr("Next, stir.")
        case .closeValve: return tr("Next, close the valve.")
        case .openValve: return tr("Next, open the valve.")
        case .remove: return tr("Next, remove the dripper.")
        case .preinfuse: return tr("Next, pre-infusion.")
        }
    }

    static var finished: String { tr("Brew time reached.") }

    static func grams(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return tr(rounded == 1 ? "{n} gram" : "{n} grams", ["n": rounded])
    }

    static func mentionsGrams(_ note: String) -> Bool {
        note.range(of: #"\d\s?(g|grams?|ml)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Short notes are read out, long ones would run into the next step.
    private static func spokenNote(_ step: RecipeStep) -> String? {
        guard let note = step.shownNote?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty, note.count <= 80 else { return nil }
        // "Pour to 190 g" in a note is for the recipe's own dose: the sentence above already says today's amount.
        guard !mentionsGrams(step.note ?? "") else { return nil }
        return note.hasSuffix(".") || note.hasSuffix("!") ? note : note + "."
    }
}
