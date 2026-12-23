import Foundation

/// How the water goes on the bed: in circles, or straight down in the middle.
enum PourStyle: String, Codable, Hashable, CaseIterable {
    case circular, straight

    var label: String { tr(self == .circular ? "In circles" : "Straight, in the middle") }
}

extension RecipeStep {
    /// The step's own setting, otherwise what its note says; in circles when the recipe says nothing.
    var pourStyle: PourStyle { pour ?? Self.pourStyle(note: note) }

    static func pourStyle(note: String?) -> PourStyle {
        guard let note else { return .circular }
        func mentions(_ pattern: String) -> Bool { note.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        if mentions("circ|spiral|kreis") { return .circular }
        return mentions("\\b(cent(er|re|ral)|middle|mitt(e|ig)|zentr|straight(?! (away|after)))") ? .straight : .circular
    }
}

extension Recipe {
    /// Without a scale: whether the recipe has water running at this moment, from 3 seconds before a pour starts.
    func isPourTime(_ elapsed: TimeInterval) -> Bool {
        let curve = targetCurve()
        return zip(curve, curve.dropFirst()).contains { start, end in
            end.weight > start.weight && elapsed >= start.time - 3 && elapsed < end.time
        }
    }

    /// Three start lights before every step and the end of the brew: one more is on with each of the last three seconds,
    /// then all are green for a moment.
    func startLights(_ elapsed: TimeInterval) -> StartLightState {
        let times = (steps.map(\.time) + [targetTime]).filter { $0 > 0 }
        if times.contains(where: { elapsed >= $0 && elapsed - $0 < 0.9 }) { return StartLightState(on: 3, go: true) }
        guard let next = times.filter({ $0 > elapsed }).min(), next - elapsed <= 3 else { return StartLightState() }
        return StartLightState(on: 4 - Int((next - elapsed).rounded(.up)))
    }
}

struct StartLightState: Equatable {
    var on = 0
    var go = false

    /// The number to show: 3, 2, 1, nil when nothing is counted.
    var count: Int? { on > 0 && !go ? 4 - on : nil }
}
