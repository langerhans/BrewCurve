import Foundation

/// Which grind of a coffee tasted best so far, from its rated brews: one result per grinder, pour-over and espresso
/// apart. Pure, so it is tested without SwiftData. Same rules as `BestGrind` on Android.
enum BestGrind {
    /// Fewer rated cups, or all at one setting, say nothing about the grind.
    static let minCups = 3
    static let minSettings = 2

    struct Cup {
        let date: Date
        /// The grinder's id, else its name.
        let grinder: String
        let grinderName: String
        let spec: GrinderSpec
        let espresso: Bool
        let grind: Double
        let score: Double
    }

    /// All rated cups at one setting.
    struct Setting: Equatable {
        let grind: Double
        let score: Double
        let cups: Int
    }

    struct Result: Identifiable {
        let id: String
        let grinderName: String
        let spec: GrinderSpec
        let espresso: Bool
        /// From the lowest to the highest number on the grinder.
        let settings: [Setting]
        let best: Setting
        var cups: Int { settings.reduce(0) { $0 + $1.cups } }
    }

    /// The grinder with the most rated cups first.
    static func results(_ cups: [Cup]) -> [Result] {
        let rated = cups.filter { $0.score > 0 }.sorted { $0.date > $1.date }
        let groups = Dictionary(grouping: rated) { "\($0.grinder)|\($0.spec.unit.rawValue)|\($0.espresso)" }
        return groups
            .compactMap { key, cups in result(key, cups) }
            .sorted { $0.cups != $1.cups ? $0.cups > $1.cups : $0.id < $1.id }
    }

    /// `cups` of one grinder, newest first.
    private static func result(_ id: String, _ cups: [Cup]) -> Result? {
        // In the order they were used, the last one first.
        var order: [Double] = []
        var scores: [Double: [Double]] = [:]
        for cup in cups {
            let grind = (cup.grind * 100).rounded() / 100
            if scores[grind] == nil { order.append(grind) }
            scores[grind, default: []].append(cup.score)
        }
        guard cups.count >= minCups, order.count >= minSettings else { return nil }
        let settings = order.map { grind -> Setting in
            let all = scores[grind] ?? []
            return Setting(grind: grind, score: all.reduce(0, +) / Double(all.count), cups: all.count)
        }
        // The best average, then the setting confirmed by more cups, then the one used last.
        var best = settings[0]
        for setting in settings.dropFirst() {
            let a = (setting.score * 10).rounded(), b = (best.score * 10).rounded()
            if a > b || (a == b && setting.cups > best.cups) { best = setting }
        }
        return Result(id: id, grinderName: cups[0].grinderName, spec: cups[0].spec, espresso: cups[0].espresso,
                      settings: settings.sorted { $0.grind < $1.grind }, best: best)
    }
}
