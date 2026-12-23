import Foundation

// Rule-based (no AI) brew analysis. Pure Swift, no UI or persistence dependencies, so it can be ported 1:1 to Kotlin.
// The order of the tips comes from Shared/advice.json (AdviceNet.swift).
//
// Background:
//  • Under-extraction → sour, salty, thin, short finish. Causes: grind too coarse, water too cool, short contact time,
//    too little agitation, small/short bloom, very fresh beans (CO₂), too fast filter paper.
//  • Over-extraction → bitter, harsh, dry. Causes: grind too fine, water too hot (esp. darker roasts), long contact
//    time / slow drawdown (fines, clogging, slow paper), excessive agitation.
//  • Uneven extraction (channeling) → sour AND bitter/astringent at the same time. Causes: aggressive/fast or
//    off-centre pours, uneven bed, too many fines, poor bloom.
//  • Strength (weak/strong) is mostly brew ratio; extraction (sour/bitter) is mostly grind, temperature and time.

struct GrinderContext {
    var name: String
    var spec: GrinderSpec
    var currentValue: Double?
}

/// A previous brew of the same bean (and grinder), used to bracket the grind setting.
struct PastBrew {
    var date: Date
    var recipeID: String
    var grindValue: Double?
    /// Half stars, 0 = not rated.
    var rating: Double
    var feedback: Set<TasteFeedback>
    var totalTime: Double
    var waterTemp: Double = 0
    /// Water per gram of coffee.
    var ratio: Double = 0
}

struct AnalysisInput {
    var recipe: Recipe
    var samples: [WeightSample]
    var usedScale: Bool
    var totalTime: Double
    var finalWeight: Double
    var dose: Double
    var waterTemp: Double
    var roastLevel: RoastLevel?
    var daysOffRoast: Int?
    var filterName: String
    var filterFlow: FilterFlow?
    var filterIdealRoast: RoastLevel?
    var grinder: GrinderContext?
    var feedback: Set<TasteFeedback>
    /// Earlier brews with the same bean and grinder, newest first (excluding the analysed brew).
    var history: [PastBrew]
    /// Espresso: pressure, temperature and flow recorded from the machine.
    var machine: [MachineSample] = []
    /// Recipes BrewCurve may point to (built-in list); the brewed recipe itself is never suggested.
    var alternatives: [Recipe] = []
    /// Exact stars, 0 = not rated.
    var score: Double = 0
    var tasteScores: [TasteAspect: Double] = [:]
    var process: ProcessMethod?
    /// Measured extraction and strength in %.
    var extraction: Double?
    var tds: Double?
    /// The brewing water was chosen.
    var waterLogged = false
    /// What the last brews with other beans tasted like.
    var elsewhere: [Set<TasteFeedback>] = []
}

enum FindingLevel: Int {
    case good, info, warning
}

struct Finding: Identifiable {
    let id = UUID()
    var level: FindingLevel
    var title: String
    var detail: String

    /// The words at `path` in Shared/lang.
    init(_ level: FindingLevel, _ path: String, _ args: [String: CustomStringConvertible] = [:]) {
        self.level = level
        title = tr("\(path).title", args)
        detail = tr("\(path).detail", args)
    }
}

struct Suggestion: Identifiable {
    let id = UUID()
    var key: String
    var title: String
    var detail: String
    var priority: Int
    /// What in the brew data triggered this suggestion (empty = general advice).
    var evidence: [String]
    var grindTarget: Double?
    /// Water temperature to brew with next time.
    var waterTemp: Double?
}

struct PourResult: Identifiable {
    var id: Int { stepIndex }
    var number: Int
    var stepIndex: Int
    var step: RecipeStep
    var target: Double
    var actualStart: Double?
    var actualEnd: Double?
    var reached: Double?
    var averageFlow: Double?

    var startDelta: Double? { actualStart.map { $0 - step.time } }
    var weightDelta: Double? { reached.map { $0 - target } }
    var detected: Bool { actualStart != nil }
}

struct BrewMetrics {
    var timeDelta: Double
    var timeTolerance: Double
    var drawdown: Double?
    var expectedDrawdown: Double?
    var averageFlow: Double?
    var peakFlow: Double?
    var bloomRatio: Double?
    var bloomDuration: Double?
    var ratio: Double
}

enum ExtractionLean: String {
    case under, balanced, over, uneven, unknown

    var title: String { tr("lean.\(rawValue)") }
}

struct BrewAnalysis {
    var pours: [PourResult]
    var metrics: BrewMetrics
    var findings: [Finding]
    var suggestions: [Suggestion]
    var lean: ExtractionLean
    var headline: String
    /// Grind to use next time (pre-filled in the brew setup for this bean and grinder).
    var suggestedGrind: Double?
}

enum BrewAnalyzer {

    // MARK: - Pour detection

    struct Segment {
        var start: Double
        var end: Double
        var startWeight: Double
        var endWeight: Double
        var duration: Double { max(end - start, 0.1) }
        var poured: Double { endWeight - startWeight }
    }

    /// Smoothed flow (g/s) for each sample using a ~1 s backward window.
    static func flows(_ samples: [WeightSample]) -> [Double] {
        var result: [Double] = []
        result.reserveCapacity(samples.count)
        var j = 0
        for i in samples.indices {
            while j < i && samples[i].t - samples[j].t > 1.0 { j += 1 }
            let dt = samples[i].t - samples[j].t
            result.append(dt > 0.3 ? (samples[i].w - samples[j].w) / dt : 0)
        }
        return result
    }

    /// Flow (g/s) centred on each sample (±half the window). Lines up with the weight curve, so it's used for charts.
    /// At the start and end of the data the window is one-sided.
    static func centeredFlows(_ samples: [WeightSample], window: Double = 1.0) -> [Double] {
        guard samples.count > 1 else { return Array(repeating: 0, count: samples.count) }
        let half = window / 2
        var result = [Double](repeating: 0, count: samples.count)
        var lo = 0
        var hi = 0
        for i in samples.indices {
            let t = samples[i].t
            while lo < i && samples[lo].t < t - half { lo += 1 }
            if hi < i { hi = i }
            while hi + 1 < samples.count && samples[hi + 1].t <= t + half { hi += 1 }
            let dt = samples[hi].t - samples[lo].t
            result[i] = dt >= 0.3 ? (samples[hi].w - samples[lo].w) / dt : 0
        }
        return result
    }

    /// Splits the weight curve into pour segments (periods where weight rises).
    static func detectSegments(_ samples: [WeightSample]) -> [Segment] {
        guard samples.count > 5 else { return [] }
        let flow = flows(samples)
        var raw: [(Int, Int)] = []
        var inPour = false
        var startIndex = 0
        var lowSince: Int?

        for i in samples.indices {
            if !inPour {
                if flow[i] > 1.0 {
                    inPour = true
                    lowSince = nil
                    // Walk back to where the weight actually started rising.
                    var k = i
                    let windowStart = samples.lastIndex(where: { $0.t <= samples[i].t - 1.0 }) ?? 0
                    let base = samples[windowStart].w
                    while k > windowStart && samples[k - 1].w > base + 0.3 { k -= 1 }
                    startIndex = max(k - 1, 0)
                }
            } else if flow[i] < 0.4 {
                if lowSince == nil { lowSince = i }
                if let low = lowSince, samples[i].t - samples[low].t >= 0.8 {
                    raw.append((startIndex, i))
                    inPour = false
                    lowSince = nil
                }
            } else {
                lowSince = nil
            }
        }
        if inPour { raw.append((startIndex, samples.count - 1)) }

        var segments: [Segment] = raw.map { range in
            let slice = samples[range.0...range.1]
            let peak = slice.map(\.w).max() ?? samples[range.1].w
            let endIndex = slice.firstIndex(where: { $0.w >= peak - 0.3 }) ?? range.1
            return Segment(start: samples[range.0].t, end: samples[endIndex].t,
                           startWeight: samples[range.0].w, endWeight: peak)
        }

        // Merge segments separated by tiny pauses.
        var merged: [Segment] = []
        for segment in segments {
            if var last = merged.last, segment.start - last.end < 1.5 {
                last.end = segment.end
                last.endWeight = max(last.endWeight, segment.endWeight)
                merged[merged.count - 1] = last
            } else {
                merged.append(segment)
            }
        }
        segments = merged.filter { $0.poured >= 2 }
        return segments
    }

    /// Splits continuous pours that run through an intermediate target (e.g. pouring 0:45→1:45 without pausing).
    static func splitAtTargets(_ segments: [Segment], samples: [WeightSample], recipe: Recipe) -> [Segment] {
        let pours = recipe.pourSteps
        guard pours.count > 1 else { return segments }
        var result: [Segment] = []
        for segment in segments {
            var current = segment
            for (offset, step) in pours.enumerated() where offset < pours.count - 1 {
                guard let target = step.target else { continue }
                let nextTime = pours[offset + 1].time
                guard current.startWeight < target - 5, current.endWeight > target + 5,
                      nextTime > current.start - 10, nextTime < current.end + 10,
                      let crossing = samples.first(where: { $0.t >= current.start && $0.w >= target }) else { continue }
                result.append(Segment(start: current.start, end: crossing.t, startWeight: current.startWeight, endWeight: crossing.w))
                current = Segment(start: crossing.t, end: current.end, startWeight: crossing.w, endWeight: current.endWeight)
            }
            result.append(current)
        }
        return result.filter { $0.poured >= 2 }
    }

    static func matchPours(recipe: Recipe, segments: [Segment]) -> [PourResult] {
        let pourIndices = recipe.steps.indices.filter { recipe.steps[$0].kind.isPour && recipe.steps[$0].target != nil }
        var assigned: [Int: [Segment]] = [:]
        var minPosition = 0
        for segment in segments {
            guard minPosition < pourIndices.count else { break }
            var best = minPosition
            var bestDistance = Double.infinity
            for position in minPosition..<pourIndices.count {
                let distance = abs(segment.start - recipe.steps[pourIndices[position]].time)
                if distance < bestDistance {
                    bestDistance = distance
                    best = position
                }
            }
            assigned[pourIndices[best], default: []].append(segment)
            minPosition = best
        }

        var pourCounter = 0
        return pourIndices.map { index in
            let step = recipe.steps[index]
            // The bloom is "B"; pours after it are numbered 1, 2, 3…
            let number: Int
            if step.kind == .bloom {
                number = 0
            } else {
                pourCounter += 1
                number = pourCounter
            }
            var result = PourResult(number: number, stepIndex: index, step: step, target: step.target ?? 0)
            if let segs = assigned[index], let first = segs.first, let last = segs.last {
                result.actualStart = first.start
                result.actualEnd = last.end
                result.reached = last.endWeight
                let pouredTime = segs.reduce(0) { $0 + $1.duration }
                result.averageFlow = (last.endWeight - first.startWeight) / max(pouredTime, 0.5)
            }
            return result
        }
    }

    // MARK: - Main analysis

    static func analyze(_ input: AnalysisInput) -> BrewAnalysis {
        if input.recipe.method.isEspresso { return EspressoAnalyzer.analyze(input) }
        let recipe = input.recipe
        let samples = input.samples
        let hasCurve = input.usedScale && samples.count > 10

        var segments: [Segment] = []
        var pours: [PourResult] = []
        if hasCurve {
            segments = splitAtTargets(detectSegments(samples), samples: samples, recipe: recipe)
            pours = matchPours(recipe: recipe, segments: segments)
        }

        // Metrics
        let tolerance = max(15, recipe.targetTime * 0.08)
        let timeDelta = input.totalTime - recipe.targetTime
        let ratio = input.dose > 0 ? input.finalWeight / input.dose : 0

        let totalPoured = segments.reduce(0) { $0 + $1.poured }
        let totalPourTime = segments.reduce(0) { $0 + $1.duration }
        let averageFlow: Double? = totalPourTime > 2 ? totalPoured / totalPourTime : nil
        let peakFlow: Double? = hasCurve ? flows(samples).max() : nil

        let valveRecipe = recipe.steps.contains { $0.kind == .openValve || $0.valve == .closed }
        var drawdown: Double?
        var expectedDrawdown: Double?
        /// Finish was tapped (almost) right after the last pour, so the total time doesn't include the drawdown.
        var drawdownMissing = false
        if valveRecipe {
            if let open = recipe.steps.last(where: { $0.kind == .openValve }) {
                drawdown = input.totalTime - open.time
                expectedDrawdown = recipe.targetTime - open.time
            }
        } else if let lastSegment = segments.last, input.totalTime - lastSegment.end < 5 {
            drawdownMissing = true
        } else if let lastSegment = segments.last {
            drawdown = input.totalTime - lastSegment.end
            let planned = recipe.pourSteps
            if let last = planned.last, let lastTarget = last.target {
                let previousTarget = planned.count > 1 ? (planned[planned.count - 2].target ?? 0) : 0
                let idealFlow = max((recipe.flowMin + recipe.flowMax) / 2, 1)
                expectedDrawdown = max(recipe.targetTime - (last.time + (lastTarget - previousTarget) / idealFlow), 20)
            }
        }

        let bloomStep = recipe.steps.first { $0.kind == .bloom }
        var bloomRatio: Double?
        var bloomDuration: Double?
        if let bloomStep, let planned = bloomStep.target, input.dose > 0 {
            let actual = pours.first?.reached ?? planned
            bloomRatio = actual / input.dose
            if pours.count > 1 {
                bloomDuration = pours[1].actualStart ?? pours[1].step.time
            } else if recipe.pourSteps.count > 1 {
                bloomDuration = recipe.pourSteps[1].time
            }
        }

        let metrics = BrewMetrics(timeDelta: timeDelta, timeTolerance: tolerance, drawdown: drawdown,
                                  expectedDrawdown: expectedDrawdown, averageFlow: averageFlow, peakFlow: peakFlow,
                                  bloomRatio: bloomRatio, bloomDuration: bloomDuration, ratio: ratio)

        // Signals (total time is only trusted when the drawdown was recorded)
        let timeLong = !drawdownMissing && timeDelta > tolerance
        let timeShort = !drawdownMissing && timeDelta < -tolerance
        let timeVeryOff = !drawdownMissing && abs(timeDelta) > tolerance * 2
        let drawdownSlow = (drawdown != nil && expectedDrawdown != nil) ? drawdown! > expectedDrawdown! + 25 : false
        let drawdownFast = (drawdown != nil && expectedDrawdown != nil) ? drawdown! < expectedDrawdown! - 25 : false
        let flowFast = averageFlow.map { $0 > recipe.flowMax * 1.15 } ?? false
        let flowSlow = averageFlow.map { $0 < recipe.flowMin * 0.85 } ?? false
        let roastIndex = input.roastLevel?.index
        let tempLow = input.waterTemp > 0 && (input.waterTemp < recipe.temperature - 2.5 || (roastIndex ?? 2) <= 1 && input.waterTemp < 92)
        let tempHigh = input.waterTemp > 0 && (input.waterTemp > recipe.temperature + 2.5 || (roastIndex ?? 0) >= 3 && input.waterTemp > 93)
        let ratioLow = ratio > 0 && ratio < recipe.ratio - 0.7
        let ratioHigh = ratio > 0 && ratio > recipe.ratio + 0.7
        let bloomSmall = bloomRatio.map { $0 < 1.8 } ?? false
        let bloomShort = bloomDuration.map { $0 < 25 } ?? false
        let filterSlowish = input.filterFlow == .slow || input.filterFlow == .medium
        let filterFast = input.filterFlow == .fast

        // MARK: Findings
        var findings: [Finding] = []
        func find(_ level: FindingLevel, _ key: String, _ args: [String: CustomStringConvertible] = [:]) {
            findings.append(Finding(level, "findings.\(key)", args))
        }

        let times: [String: CustomStringConvertible] = ["time": input.totalTime.mmss, "planned": recipe.targetTime.mmss,
                                                        "seconds": Int(abs(timeDelta))]
        if drawdownMissing {
            find(.info, "drawdown-missing")
        } else if abs(timeDelta) <= tolerance {
            find(.good, "time-good", times)
        } else {
            find(.warning, timeLong ? "time-long" : "time-short", times)
        }

        if let drawdown, let expectedDrawdown {
            let drained = ["time": drawdown.mmss, "expected": expectedDrawdown.mmss]
            if drawdownSlow {
                find(.warning, "drawdown-slow", drained)
            } else if drawdownFast {
                find(.info, "drawdown-fast", drained)
            }
        }

        if let bloomRatio {
            find(bloomSmall ? .warning : .good, bloomSmall ? "bloom-small" : "bloom-good", ["ratio": num1(bloomRatio)])
        }
        if let bloomDuration, bloomShort { find(.info, "bloom-short", ["seconds": Int(bloomDuration)]) }

        for pour in pours {
            let name = pour.step.kind == .bloom ? tr("findings.bloom-name") : tr("findings.pour-name", ["number": pour.number])
            guard let start = pour.actualStart else {
                find(.info, "pour-missing", ["pour": name, "time": pour.step.time.mmss])
                continue
            }
            if let delta = pour.startDelta, abs(delta) > 5, pour.step.time > 0 {
                find(.info, delta > 0 ? "pour-late" : "pour-early",
                     ["pour": name, "seconds": Int(abs(delta).rounded()), "planned": pour.step.time.mmss, "time": start.mmss])
            }
            if let delta = pour.weightDelta {
                let tolerance = max(3, pour.target * 0.04)
                let amounts: [String: CustomStringConvertible] = ["pour": name, "grams": Int(abs(delta).rounded()),
                                                                  "reached": Int((pour.reached ?? 0).rounded()), "target": Int(pour.target)]
                if delta > tolerance {
                    find(.warning, "pour-over", amounts)
                } else if delta < -tolerance {
                    find(.info, "pour-under", amounts)
                }
            }
        }

        if let averageFlow {
            find(flowFast ? .warning : flowSlow ? .info : .good, flowFast ? "flow-fast" : flowSlow ? "flow-slow" : "flow-good",
                 ["flow": num1(averageFlow), "range": "\(Int(recipe.flowMin))–\(Int(recipe.flowMax)) g/s"])
        }

        if input.usedScale {
            let delta = input.finalWeight - recipe.water
            let amounts: [String: CustomStringConvertible] = ["grams": Int(abs(delta).rounded()), "ratio": num1(ratio), "planned": recipe.ratioText]
            if abs(delta) > max(4, recipe.water * 0.02) {
                find(.warning, delta > 0 ? "water-over" : "water-under", amounts)
            } else {
                find(.good, "ratio-good", amounts)
            }
        }

        if input.waterTemp > 0 {
            let temps = ["temp": Int(input.waterTemp), "planned": Int(recipe.temperature)]
            if let roastIndex, roastIndex <= 1, input.waterTemp < 92 {
                find(.warning, "temp-cool-light", temps)
            } else if let roastIndex, roastIndex >= 3, input.waterTemp > 93 {
                find(.warning, "temp-hot-dark", temps)
            } else if abs(input.waterTemp - recipe.temperature) > 2.5 {
                find(.info, "temp-off", temps)
            }
        }

        if let days = input.daysOffRoast {
            switch BeanAge.phase(days) {
            case .resting: find(.info, "beans-resting", ["days": days])
            case .prime: break
            case .old: find(.info, "beans-old", ["days": days])
            }
        }

        if let ideal = input.filterIdealRoast, let roastIndex {
            if ideal == .dark && roastIndex <= 1 {
                find(.info, "paper-for-dark", ["paper": input.filterName])
            } else if ideal == .light && roastIndex >= 3 {
                find(.info, "paper-for-light", ["paper": input.filterName])
            }
        }

        if input.grinder == nil {
            find(.info, "no-grinder")
        } else if input.grinder?.currentValue == nil {
            find(.info, "grind-not-logged")
        }

        // MARK: Extraction lean (data only)
        var overScore = 0.0, underScore = 0.0
        if timeLong { overScore += 1 }
        if timeShort { underScore += 1 }
        if drawdownSlow { overScore += 0.5 }
        if drawdownFast { underScore += 0.5 }
        if tempHigh { overScore += 0.5 }
        if tempLow { underScore += 0.5 }
        if ratioHigh { overScore += 0.5 }
        if ratioLow { underScore += 0.5 }
        if bloomSmall || bloomShort { underScore += 0.3 }
        if flowFast { overScore += 0.3 }

        var lean: ExtractionLean
        if overScore - underScore >= 1 { lean = .over }
        else if underScore - overScore >= 1 { lean = .under }
        else if overScore < 0.5 && underScore < 0.5 { lean = .balanced }
        else { lean = .unknown }

        let feedback = input.feedback
        let taste = input.tasteSignals()
        let unevenTaste = taste["uneven", default: 0] >= 0.5
        if unevenTaste { lean = .uneven }

        // MARK: Suggestions: every number as a signal, 0.5 where it starts to stand out (Shared/advice.json has the weights)
        let starts = pours.filter { $0.step.time > 0 }.compactMap(\.startDelta)
        var offPlan = 0.0
        for start in starts { offPlan += abs(start) }
        if !starts.isEmpty { offPlan /= Double(starts.count) }
        let roast = roastIndex ?? 2
        let light: Double = roast == 0 ? 1 : roast == 1 ? 0.7 : 0
        let dark: Double = roast == 4 ? 1 : roast == 3 ? 0.7 : 0
        let temp = input.waterTemp
        let targetRatio = recipe.ratio
        let flow = averageFlow ?? 0
        let better = input.betterBefore()
        var signals = taste.merging(input.learnedSignals()) { $1 }
        if !drawdownMissing {
            signals["timeShort"] = ramp(-timeDelta, tolerance * 0.5, tolerance * 1.5)
            signals["timeLong"] = ramp(timeDelta, tolerance * 0.5, tolerance * 1.5)
        }
        if let drawdown, let expectedDrawdown {
            signals["drawdownFast"] = ramp(expectedDrawdown - drawdown, 10, 40)
            signals["drawdownSlow"] = ramp(drawdown - expectedDrawdown, 10, 40)
        }
        if averageFlow != nil {
            signals["flowFast"] = ramp(flow / recipe.flowMax, 1, 1.3)
            signals["flowSlow"] = ramp(1 - flow / recipe.flowMin, 0, 0.3)
        }
        signals["pourTiming"] = ramp(offPlan, 3, 11)
        var smallBloom = 0.0, shortBloom = 0.0
        if let bloomRatio { smallBloom = ramp(2.1 - bloomRatio, 0, 0.6) }
        if let bloomDuration { shortBloom = ramp(30 - bloomDuration, 0, 10) }
        signals["bloomPoor"] = max(smallBloom, shortBloom)
        if temp > 0 {
            let coolForRoast: Double = roast <= 1 ? ramp(94 - temp, 0, 4) : 0
            let hotForRoast: Double = roast >= 3 ? ramp(temp, 91, 95) : 0
            signals["tempLow"] = max(ramp(recipe.temperature - temp, 1, 4), coolForRoast)
            signals["tempHigh"] = max(ramp(temp - recipe.temperature, 1, 4), hotForRoast)
        }
        signals["hotWater"] = temp > 0 ? ramp(temp, 97, 99) : 1
        signals["coolWater"] = temp > 0 ? ramp(90 - temp, 0, 4) : 1
        if ratio > 0 {
            signals["ratioLow"] = ramp(targetRatio - ratio, 0.2, 1.2)
            signals["ratioHigh"] = ramp(ratio - targetRatio, 0.2, 1.2)
        }
        if let extraction = input.extraction {
            signals["yieldLow"] = ramp(19 - extraction, 0, 2)
            signals["yieldHigh"] = ramp(extraction - 21, 0, 2)
        }
        if let tds = input.tds {
            signals["strengthLow"] = ramp(1.25 - tds, 0, 0.2)
            signals["strengthHigh"] = ramp(tds - 1.4, 0, 0.2)
        }
        signals["light"] = light
        signals["dark"] = dark
        signals["natural"] = (input.process == .natural || input.process == .anaerobic).signal
        if let days = input.daysOffRoast {
            let age = ageSignals(days)
            signals["fresh"] = age.fresh
            signals["stale"] = age.stale
        }
        signals["filterFast"] = filterFast.signal
        signals["filterSlow"] = input.filterFlow == .slow ? 1 : input.filterFlow == .medium ? 0.5 : 0
        signals["paperForDark"] = (input.filterIdealRoast == .dark).signal
        signals["paperForLight"] = (input.filterIdealRoast == .light).signal
        signals["waterLogged"] = input.waterLogged.signal
        signals["fourSix"] = recipe.id.hasPrefix("kasuya-46").signal
        signals["immersion"] = recipe.steps.contains { $0.valve == .closed }.signal
        signals["betterBefore"] = better?.by ?? 0

        let took = tr(timeDelta > 0 ? "why.brew-longer" : "why.brew-faster", times)
        var reasons = input.commonReasons()
        reasons["timeShort"] = took
        reasons["timeLong"] = took
        if let drawdown, let expectedDrawdown {
            let text = tr("why.drawdown", ["time": drawdown.mmss, "expected": expectedDrawdown.mmss])
            reasons["drawdownFast"] = text
            reasons["drawdownSlow"] = text
        }
        reasons["flowFast"] = tr("why.flow", ["flow": num1(flow)])
        reasons["flowSlow"] = reasons["flowFast"]
        reasons["pourTiming"] = tr("why.pourTiming", ["seconds": Int(offPlan.rounded())])
        reasons["bloomPoor"] = bloomSmall || !bloomShort ? tr("why.bloom-ratio", ["ratio": num1(bloomRatio ?? 0)])
            : tr("why.bloom-time", ["seconds": Int(bloomDuration ?? 0)])
        reasons["tempLow"] = tr("why.water-temp", ["temp": Int(temp)])
        reasons["tempHigh"] = reasons["tempLow"]
        reasons["ratioLow"] = tr("why.ratio", ["ratio": num1(ratio)])
        reasons["ratioHigh"] = reasons["ratioLow"]
        reasons["filterFast"] = tr("why.filterFast", ["paper": input.filterName])

        // The words are in Shared/lang. Here is only what a tip needs beyond them: its numbers, and which detail fits.
        func words(_ tip: String) -> AdviceNet.Words? {
            let path = "tips.\(tip)"
            switch tip {
            case "grind-finer", "grind-coarser":
                return input.grindWords(coarser: tip == "grind-coarser", steps: timeVeryOff ? 2 : 1, why: tr("\(path).why"))
            case "temp-up":
                let least: Double = light > 0 && temp < 92 ? 94 : 0
                let target: Double = min(max(temp + 3, least), 100).rounded(.down)
                return .init(path, ["temp": Int(target)], waterTemp: target)
            case "temp-down":
                let most: Double = dark > 0 && temp > 93 ? 90 : 100
                let target: Double = max(min(temp - 3, most), 80).rounded(.down)
                return .init(path, ["temp": Int(target)], detail: dark > 0 ? "detail-dark" : "detail", waterTemp: target)
            case "evenness": return .init(path, detail: unevenTaste ? "detail-uneven" : timeLong ? "detail-slow" : "detail")
            case "drawdown": return .init(path, detail: filterSlowish ? "detail-slow-paper" : "detail")
            case "dose-up": return .init(path, ["ratio": num1(max(targetRatio - 1, 12))])
            case "ratio-longer": return .init(path, ["ratio": num1(targetRatio + 1)])
            case "clarity": return clarityAdvice(recipe: recipe, input: input)
            case "history": return better.flatMap { input.historyWords($0.brew, section: "tips") }
            default: return .init(path, ["water": Int(recipe.water), "paper": input.filterName])
            }
        }

        let perfect = feedback.contains(.perfect)
        let sorted = perfect ? [input.repeatTip(section: "tips")]
            : AdviceNet.suggestions(AdviceNet.rank(espresso: false, signals), signals: signals, reasons: reasons, better: better?.brew, words: words)
        let suggestedGrind = perfect ? input.grinder?.currentValue : AdviceNet.nextSetting(sorted)?.grindTarget
        let sour = taste["sour", default: 0] >= 0.5
        let bitter = taste["bitter", default: 0] >= 0.5

        // Headline
        let headline: String
        if taste["quiet", default: 0] > 0 {
            headline = "quiet"
        } else if taste["untasted", default: 0] > 0 {
            headline = lean == .balanced || lean == .over || lean == .under ? "untasted-\(lean.rawValue)" : "untasted"
        } else if perfect {
            headline = "perfect"
        } else if lean == .uneven {
            headline = "uneven"
        } else if sour && lean == .under {
            headline = "sour-under"
        } else if bitter && lean == .over {
            headline = "bitter-over"
        } else {
            headline = sour || bitter ? "change" : "tweaks"
        }

        return BrewAnalysis(pours: pours, metrics: metrics,
                            findings: findings.sorted { $0.level.rawValue > $1.level.rawValue },
                            suggestions: sorted, lean: lean, headline: tr("headline.\(headline)"), suggestedGrind: suggestedGrind)
    }

    /// If an earlier brew at a setting in the requested direction went too far the other way,
    /// split the difference instead of jumping a full step.
    static func bracketed(coarser: Bool, current: Double, grinder: GrinderContext, history: [PastBrew]) -> Double? {
        let spec = grinder.spec
        func isCoarser(_ a: Double, than b: Double) -> Bool { spec.finerIsLower ? a > b : a < b }
        let candidates = history.compactMap { past -> Double? in
            guard let value = past.grindValue, value != current else { return nil }
            if coarser {
                // We want coarser; an earlier coarser brew that was sour/weak overshot.
                return isCoarser(value, than: current) && (past.feedback.contains(.sour) || past.feedback.contains(.weak)) ? value : nil
            } else {
                return !isCoarser(value, than: current) && (past.feedback.contains(.bitter) || past.feedback.contains(.astringent)) ? value : nil
            }
        }
        guard let nearest = candidates.min(by: { abs($0 - current) < abs($1 - current) }) else { return nil }
        let mid = ((current + nearest) / 2 / spec.step).rounded() * spec.step
        return mid == current || mid == nearest ? nil : mid
    }
}

extension BrewAnalyzer {
    /// "Flat" cup: point to a clearer recipe for the same brewer (never the one just brewed) and/or a fast paper.
    static func clarityAdvice(recipe: Recipe, input: AnalysisInput) -> AdviceNet.Words? {
        let alternative = RecipeFilter.clearerAlternative(to: recipe, among: input.alternatives)
        let paper = input.filterFlow == .fast ? nil : tr("tips.clarity.paper")
        guard let alternative else {
            return paper == nil ? nil : .init("tips.clarity", title: "title-paper", detail: "paper")
        }
        var words = AdviceNet.Words("tips.clarity", ["recipe": alternative.name, "author": alternative.author, "brewed": recipe.name],
                                    detail: alternative.author.isEmpty ? "detail" : "detail-author")
        if let paper { words.detail += " \(paper)" }
        return words
    }
}
