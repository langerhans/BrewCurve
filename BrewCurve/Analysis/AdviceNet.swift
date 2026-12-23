import Foundation

/// The brew tips as one small network: signals (0 to 1) in, points per tip out. The weights are Shared/advice.json, the
/// same for AdviceNet.kt and web/src/analysis/advice.ts. About 200 multiplications per brew. scripts/advice-cases.json
/// holds brews on which all three have to agree.
enum AdviceNet {
    private struct Tip: Decodable {
        var tip: String
        var key: String?
        var weights: [String: Double]
    }

    private struct Weights: Decodable {
        var show: Double
        var filter: [Tip]
        var espresso: [Tip]
    }

    private static let table: Weights = {
        guard let url = Bundle.main.url(forResource: "advice", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let table = try? JSONDecoder().decode(Weights.self, from: data) else {
            assertionFailure("advice.json missing or broken")
            return Weights(show: 0, filter: [], espresso: [])
        }
        return table
    }()

    struct Ranked {
        var tip: String
        var key: String
        var score: Double
        /// The signals behind it, strongest first.
        var because: [String]
    }

    /// Sums don't depend on the order they were added in.
    private static func even(_ x: Double) -> Double { (x * 1e6 + 0.5).rounded(.down) / 1e6 }

    /// All tips worth showing, best first, one per key.
    static func rank(espresso: Bool, _ signals: [String: Double]) -> [Ranked] {
        var best: [Ranked] = []
        for tip in espresso ? table.espresso : table.filter {
            var sum = 0.0
            var parts: [String: Double] = [:]
            for (condition, weight) in tip.weights {
                let terms = condition.split(separator: " ")
                var on = 1.0
                for term in terms {
                    on *= term.hasPrefix("-") ? 1 - (signals[String(term.dropFirst())] ?? 0) : signals[String(term)] ?? 0
                }
                sum += on * weight
                if on * weight > 0 {
                    for term in terms where !term.hasPrefix("-") { parts[String(term), default: 0] += on * weight }
                }
            }
            let score = even(sum)
            let key = tip.key ?? tip.tip
            let index = best.firstIndex { $0.key == key }
            var toBeat = 0.0
            if let index { toBeat = best[index].score }
            if score < table.show || score <= toBeat { continue }
            let strongest = parts.mapValues(even).sorted { a, b -> Bool in
                if a.value != b.value { return a.value > b.value }
                return a.key < b.key
            }
            let ranked = Ranked(tip: tip.tip, key: key, score: score, because: strongest.map { $0.key })
            if let index { best[index] = ranked } else { best.append(ranked) }
        }
        for index in best.indices { best[index].score = min(best[index].score, 100) }
        // Equal points keep the order of the table.
        let ordered = best.enumerated().sorted { a, b -> Bool in
            if a.element.score != b.element.score { return a.element.score > b.element.score }
            return a.offset < b.offset
        }
        return ordered.map { $0.element }
    }

    /// The words of one tip.
    struct Words {
        var title: String
        var detail: String
        var evidence: [String] = []
        var grindTarget: Double?
        var waterTemp: Double?

        init(_ title: String, _ detail: String, evidence: [String] = [], grindTarget: Double? = nil, waterTemp: Double? = nil) {
            self.title = title
            self.detail = detail
            self.evidence = evidence
            self.grindTarget = grindTarget
            self.waterTemp = waterTemp
        }
    }

    /// Turns the ranking into suggestions: the words come from the analyzers, the reasons from the signals behind each tip.
    static func suggestions(_ ranked: [Ranked], signals: [String: Double], reasons: [String: String], better: PastBrew?,
                            words: (String) -> Words?) -> [Suggestion] {
        let list = ranked.compactMap { tip -> Suggestion? in
            guard let text = words(tip.tip) else { return nil }
            var evidence: [String] = []
            for name in tip.because where (signals[name] ?? 0) >= 0.5 {
                if let reason = reasons[name], !evidence.contains(reason) { evidence.append(reason) }
            }
            return Suggestion(key: tip.key, title: text.title, detail: text.detail, priority: Int(tip.score.rounded()),
                              evidence: Array((evidence + text.evidence).prefix(3)), grindTarget: text.grindTarget, waterTemp: text.waterTemp)
        }
        // The grind tip leads to the best brew already.
        guard let known = better?.grindValue, list.contains(where: { $0.grindTarget == known }) else { return list }
        return list.filter { $0.key != "history" }
    }

    /// The setting to change next time (grind or water temperature). One change at a time shows what helped.
    static func nextSetting(_ suggestions: [Suggestion]) -> Suggestion? {
        suggestions.first { $0.grindTarget != nil || $0.waterTemp != nil }
    }
}

/// How far a value is on the way from `from` (0) to `to` (1).
func ramp(_ value: Double, _ from: Double, _ to: Double) -> Double { min(max((value - from) / (to - from), 0), 1) }

/// How much a coffee's age speaks for resting it (until two weeks) or for fresher beans (from six weeks on).
func ageSignals(_ days: Int) -> (fresh: Double, stale: Double) {
    let toRest = Double(BeanAge.restDays - days)
    let prime = Double(BeanAge.primeDays)
    return (ramp(toRest, 0, 8), ramp(Double(days), prime - 6, prime + 14))
}

func fmt1(_ value: Double) -> String { String(format: "%.1f", value) }

extension Bool {
    var signal: Double { self ? 1 : 0 }
}

extension Suggestion {
    var symbol: String {
        switch key {
        case "grind": return "dial.medium"
        case "temp-up", "heat": return "thermometer.high"
        case "temp-down": return "thermometer.low"
        case "bloom": return "sparkles"
        case "evenness", "puck": return "circle.dashed"
        case "walls": return "scope"
        case "fines": return "aqi.medium"
        case "ratio", "ratio-strength", "ratio-longer", "strength": return "drop.fill"
        case "dose-up": return "plus.circle"
        case "paper": return "doc.fill"
        case "drawdown": return "hourglass.bottomhalf.filled"
        case "steep", "timing", "preinfusion": return "timer"
        case "46-sweet", "46-strength": return "slider.horizontal.3"
        case "agitation-up", "clean": return "arrow.triangle.2.circlepath"
        case "gentle", "rinse": return "drop"
        case "water": return "drop.triangle"
        case "rest", "fresh": return "calendar"
        case "clarity": return "sparkle.magnifyingglass"
        case "history": return "star.fill"
        case "repeat": return "checkmark.seal.fill"
        default: return "cup.and.saucer.fill"
        }
    }
}

extension AnalysisInput {
    /// What was tasted: the words tapped, and where none was tapped what the stars and the parts of the taste tell.
    func tasteSignals() -> [String: Double] {
        func word(_ name: TasteFeedback, _ otherwise: Double = 0) -> Double {
            feedback.contains(name) ? 1 : feedback.isEmpty ? otherwise : 0
        }
        func part(_ aspect: TasteAspect) -> Double { tasteScores[aspect] ?? 0 }
        /// 1 at "barely there", 0 from 2.5 on.
        func low(_ aspect: TasteAspect) -> Double { part(aspect) > 0 ? ramp(2.5 - part(aspect), 0, 1) : 0 }
        let notSweet = low(.sweetness)
        let sour = word(.sour, min(ramp(part(.acidity), 3.5, 4.5), notSweet))
        let bitter = word(.bitter)
        let astringent = word(.astringent)
        let weak = word(.weak, low(.body))
        let strong = word(.strong)
        let flat = word(.flat, min(low(.aroma), notSweet))
        let tasted = max(sour, bitter, astringent, weak, strong, flat, notSweet)
        let wordless = feedback.isEmpty && tasted == 0
        let quiet: Double = wordless && score > 0 ? ramp(4 - score, 0, 1) : 0
        let untasted: Double = wordless && score == 0 ? 1 : 0
        let harsh: Double = max(bitter, astringent)
        var sameElsewhere = 0.0
        if elsewhere.count >= 3 {
            let alike = elsewhere.filter { !$0.isDisjoint(with: feedback) }.count
            sameElsewhere = ramp(Double(alike) / Double(elsewhere.count), 0.3, 0.7)
        }
        return [
            "sour": sour, "bitter": bitter, "astringent": astringent, "weak": weak, "strong": strong, "flat": flat, "notSweet": notSweet,
            "uneven": min(sour, harsh),
            "quiet": quiet,
            "negative": max(tasted, quiet),
            "untasted": untasted,
            "sameElsewhere": sameElsewhere,
        ]
    }

    /// What the earlier brews of this bean teach: where a setting moved from one brew to the next, did the stars go up?
    /// Same recipe only, so another recipe doesn't count as a finer grind.
    func learnedSignals() -> [String: Double] {
        let now = PastBrew(date: .distantFuture, recipeID: recipe.id, grindValue: grinder?.currentValue, rating: score, feedback: feedback,
                           totalTime: totalTime, waterTemp: waterTemp, ratio: dose > 0 ? finalWeight / dose : 0)
        let brews = ([now] + history).filter { $0.recipeID == recipe.id && $0.rating > 0 }
        var signals: [String: Double] = [:]
        func learn(_ up: String, _ down: String, least: Double, _ value: (PastBrew) -> Double?) {
            var steps: [Double] = []
            for (newer, older) in zip(brews, brews.dropFirst()) {
                guard let a = value(older), let b = value(newer), a != 0, b != 0, abs(b - a) >= least else { continue }
                let gained: Double = newer.rating - older.rating
                steps.append(b > a ? gained : -gained)
            }
            let sum: Double = steps.reduce(0, +)
            let gain: Double = steps.isEmpty ? 0 : sum / Double(steps.count) / 1.5
            signals[up] = ramp(gain, 0, 1)
            signals[down] = ramp(-gain, 0, 1)
        }
        let finerIsLower = grinder?.spec.finerIsLower ?? true
        learn(finerIsLower ? "helpedCoarser" : "helpedFiner", finerIsLower ? "helpedFiner" : "helpedCoarser", least: 1e-6) { $0.grindValue }
        learn("helpedHotter", "helpedCooler", least: 1) { $0.waterTemp }
        learn("helpedLonger", "helpedShorter", least: recipe.method.isEspresso ? 0.15 : 0.4) { $0.ratio }
        return signals
    }

    /// The best earlier brew of this bean and recipe at another grind, and by how much it was better (0 to 1).
    func betterBefore() -> (brew: PastBrew, by: Double)? {
        guard let grinder else { return nil }
        var top: PastBrew?
        for past in history where past.recipeID == recipe.id && past.grindValue != nil && (past.rating >= 4 || past.feedback.contains(.perfect)) {
            if top.map({ past.rating > $0.rating }) ?? true { top = past }
        }
        guard let best = top, best.grindValue != grinder.currentValue else { return nil }
        guard score > 0 else { return (best, 1) }
        let stars: Double = best.rating > 0 ? best.rating : 5
        return (best, ramp(stars - score, 0, 0.8))
    }

    /// The grind that lands on the planned time, read off this bean's brews at other grinds (nil: not enough to tell).
    func grindForTime(coarser: Bool) -> (target: Double, secondsPerStep: Double)? {
        guard let spec = grinder?.spec, let value = grinder?.currentValue, totalTime > 0 else { return nil }
        var points: [(grind: Double, time: Double)] = []
        for past in history where past.recipeID == recipe.id && past.totalTime > 0 && points.count < 8 {
            if let grind = past.grindValue { points.append((grind, past.totalTime)) }
        }
        points.append((value, totalTime))
        var x = 0.0, y = 0.0, spread = 0.0, slope = 0.0
        for point in points {
            x += point.grind
            y += point.time
        }
        x /= Double(points.count)
        y /= Double(points.count)
        for point in points {
            let away = point.grind - x
            spread += away * away
            slope += away * (point.time - y)
        }
        guard spread >= 1e-6 else { return nil }
        slope /= spread
        let secondsPerStep: Double = (spec.finerIsLower ? -slope : slope) * spec.adjustStep
        // Finer has to be slower, by a believable amount.
        guard secondsPerStep >= 1, secondsPerStep <= 40 else { return nil }
        let needed = (recipe.targetTime - totalTime) / secondsPerStep
        let steps = min(abs(needed), 3)
        guard steps >= 0.5, (needed > 0) != coarser else { return nil }
        let move: Double = steps * spec.adjustStep
        let raw: Double = coarser == spec.finerIsLower ? value + move : value - move
        let target: Double = max(0, (raw / spec.step).rounded() * spec.step)
        guard target != value else { return nil }
        return (target, secondsPerStep)
    }

    /// Reasons that read the same for filter and espresso.
    func commonReasons() -> [String: String] {
        var reasons = [
            "helpedFiner": "Finer got this bean more stars before", "helpedCoarser": "Coarser got this bean more stars before",
            "helpedHotter": "Hotter water got this bean more stars before", "helpedCooler": "Cooler water got this bean more stars before",
            "helpedLonger": "More water got this bean more stars before", "helpedShorter": "Less water got this bean more stars before",
            "sameElsewhere": "Your other beans tasted like this lately",
        ]
        if let days = daysOffRoast {
            reasons["fresh"] = "\(days) days off roast"
            reasons["stale"] = "\(days) days off roast"
        }
        if let extraction {
            reasons["yieldLow"] = "Extraction \(fmt1(extraction)) %"
            reasons["yieldHigh"] = "Extraction \(fmt1(extraction)) %"
        }
        if let tds {
            reasons["strengthLow"] = "Strength \(String(format: "%.2f", tds)) %"
            reasons["strengthHigh"] = "Strength \(String(format: "%.2f", tds)) %"
        }
        return reasons
    }

    /// The next grind in numbers: where this bean was best, else between two brews that were off in opposite ways, else as far
    /// as this bean's own times say, else a step (half a step when the cup was good already).
    func grindWords(coarser: Bool, steps: Double, why: String) -> AdviceNet.Words {
        let direction = coarser ? "coarser" : "finer"
        guard let grinder else {
            return .init("Grind \(direction)", "Make a small step \(direction). \(why) Add your grinder in Gear to get exact numbers.")
        }
        let spec = grinder.spec
        guard let value = grinder.currentValue else {
            return .init("Grind \(direction)",
                         "Move your \(grinder.name) about \(spec.formatDelta(spec.adjustStep * steps)) \(direction). Log the setting next time for exact numbers. \(why)")
        }
        var target: Double
        var evidence: [String] = []
        func isCoarser(_ a: Double) -> Bool { spec.finerIsLower ? a > value : a < value }
        if let known = betterBefore()?.brew.grindValue, known != value, isCoarser(known) == coarser {
            target = known
            evidence = ["Your best cup of this bean was there"]
        } else if let between = BrewAnalyzer.bracketed(coarser: coarser, current: value, grinder: grinder,
                                                       history: history.filter { $0.recipeID == recipe.id }) {
            target = between
            evidence = ["Between two of your brews that were off in opposite ways"]
        } else if let timed = grindForTime(coarser: coarser) {
            target = timed.target
            evidence = ["\(spec.formatDelta(spec.adjustStep)) make about \(Int(timed.secondsPerStep.rounded())) s with this bean"]
        } else {
            let good = score >= 4.3 && steps == 1
            target = spec.adjusted(value, coarser: coarser, multiplier: good ? 0.5 : steps)
        }
        if target == value { target = spec.adjusted(value, coarser: coarser) }
        return .init("Grind \(direction): \(spec.format(target))",
                     "Go from \(spec.format(value)) to \(spec.format(target)) on your \(grinder.name). \(why)",
                     evidence: evidence, grindTarget: target)
    }

    func historyWords(_ best: PastBrew, cup: String) -> AdviceNet.Words? {
        guard let grinder, let value = best.grindValue else { return nil }
        let grind = grinder.spec.format(value)
        let day = best.date.formatted(date: .abbreviated, time: .omitted)
        return .init("Your best \(cup) of this bean: \(grind)", "On \(day) it got \(StarScore.text(best.rating))★ at \(grind) (\(best.totalTime.mmss)).")
    }

    func repeatTip(cup: String) -> Suggestion {
        let at = grinder.flatMap { g in g.currentValue.map { " at \(g.spec.format($0))" } } ?? ""
        return Suggestion(key: "repeat", title: "Repeat it",
                          detail: "This \(cup) is saved as your reference\(at). BrewCurve will suggest the same settings next time you use this bean.",
                          priority: 100, evidence: [])
    }
}
