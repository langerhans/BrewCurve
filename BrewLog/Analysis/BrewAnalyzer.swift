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

enum ExtractionLean {
    case under, balanced, over, uneven, unknown

    var title: String {
        switch self {
        case .under: return "Leaning under-extracted"
        case .balanced: return "Balanced extraction"
        case .over: return "Leaning over-extracted"
        case .uneven: return "Uneven extraction"
        case .unknown: return "Mixed signals"
        }
    }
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
        let tooFresh = input.daysOffRoast.map { $0 < 4 } ?? false
        let stale = input.daysOffRoast.map { $0 > 45 } ?? false
        let filterSlowish = input.filterFlow == .slow || input.filterFlow == .medium
        let filterFast = input.filterFlow == .fast

        // MARK: Findings
        var findings: [Finding] = []

        if drawdownMissing {
            findings.append(Finding(level: .info, title: "Drawdown not recorded",
                                    detail: "Finish was tapped right after the last pour. Tap Finish when the bed is dry so total time and drawdown can be analysed."))
        } else if abs(timeDelta) <= tolerance {
            findings.append(Finding(level: .good, title: "Brew time on target",
                                    detail: "\(input.totalTime.mmss) vs \(recipe.targetTime.mmss) planned."))
        } else {
            findings.append(Finding(level: .warning,
                                    title: timeLong ? "Brew ran long (+\(Int(timeDelta)) s)" : "Brew finished fast (−\(Int(-timeDelta)) s)",
                                    detail: "\(input.totalTime.mmss) vs \(recipe.targetTime.mmss) planned. Contact time is one of the biggest extraction levers."))
        }

        if let drawdown, let expectedDrawdown {
            if drawdownSlow {
                findings.append(Finding(level: .warning, title: "Slow drawdown",
                                        detail: "\(drawdown.mmss) after the last pour (expected about \(expectedDrawdown.mmss)). Usually caused by a fine grind, lots of fines, a slow paper or too much agitation at the end."))
            } else if drawdownFast {
                findings.append(Finding(level: .info, title: "Fast drawdown",
                                        detail: "\(drawdown.mmss) after the last pour (expected about \(expectedDrawdown.mmss)). The water passed through quickly, so there was less contact time."))
            }
        }

        if let bloomRatio {
            if bloomSmall {
                findings.append(Finding(level: .warning, title: "Small bloom (\(String(format: "%.1f", bloomRatio))× dose)",
                                        detail: "Aim for 2–3× the coffee weight so that all grounds are wet and degas evenly."))
            } else {
                findings.append(Finding(level: .good, title: "Bloom \(String(format: "%.1f", bloomRatio))× dose", detail: "Enough water to saturate the bed."))
            }
        }
        if let bloomDuration, bloomShort {
            findings.append(Finding(level: .info, title: "Short bloom (\(Int(bloomDuration)) s)",
                                    detail: "30–45 s gives CO₂ time to escape so water can extract evenly."))
        }

        for pour in pours {
            let label = pour.step.kind == .bloom ? "Bloom" : "Pour \(pour.number)"
            guard pour.detected else {
                findings.append(Finding(level: .info, title: "\(label) not detected",
                                        detail: "No clear pour around \(pour.step.time.mmss)."))
                continue
            }
            if let delta = pour.startDelta, abs(delta) > 5, pour.step.time > 0 {
                findings.append(Finding(level: .info,
                                        title: "\(label) started \(Int(abs(delta).rounded())) s \(delta > 0 ? "late" : "early")",
                                        detail: "Planned at \(pour.step.time.mmss), started at \((pour.actualStart ?? 0).mmss)."))
            }
            if let delta = pour.weightDelta {
                let tolerance = max(3, pour.target * 0.04)
                if delta > tolerance {
                    findings.append(Finding(level: .warning, title: "\(label) overpoured by \(Int(delta.rounded())) g",
                                            detail: "Reached \(Int((pour.reached ?? 0).rounded())) g, target \(Int(pour.target)) g. Try a bigger ping buffer in Settings."))
                } else if delta < -tolerance {
                    findings.append(Finding(level: .info, title: "\(label) underpoured by \(Int(abs(delta).rounded())) g",
                                            detail: "Reached \(Int((pour.reached ?? 0).rounded())) g, target \(Int(pour.target)) g."))
                }
            }
        }

        if let averageFlow {
            let range = "\(Int(recipe.flowMin))–\(Int(recipe.flowMax)) g/s"
            if flowFast {
                findings.append(Finding(level: .warning, title: "Fast pours (\(String(format: "%.1f", averageFlow)) g/s)",
                                        detail: "The recipe suggests \(range). Fast, high pours add agitation and can dig channels."))
            } else if flowSlow {
                findings.append(Finding(level: .info, title: "Slow pours (\(String(format: "%.1f", averageFlow)) g/s)",
                                        detail: "The recipe suggests \(range). Very gentle pours add little agitation and the slurry cools down."))
            } else {
                findings.append(Finding(level: .good, title: "Pour rate on point (\(String(format: "%.1f", averageFlow)) g/s)",
                                        detail: "Within the recipe's \(range)."))
            }
        }

        if input.usedScale {
            let delta = input.finalWeight - recipe.water
            if abs(delta) > max(4, recipe.water * 0.02) {
                findings.append(Finding(level: .warning,
                                        title: "Total water \(delta > 0 ? "over" : "under") by \(Int(abs(delta).rounded())) g",
                                        detail: "Brewed at 1:\(String(format: "%.1f", ratio)) instead of \(recipe.ratioText). More water = weaker but more extracted. Less water = stronger."))
            } else {
                findings.append(Finding(level: .good, title: "Ratio 1:\(String(format: "%.1f", ratio))", detail: "Right on the recipe's \(recipe.ratioText)."))
            }
        }

        if input.waterTemp > 0 {
            if let roastIndex, roastIndex <= 1, input.waterTemp < 92 {
                findings.append(Finding(level: .warning, title: "Cool water for a light roast",
                                        detail: "Light roasts are dense and extract best at 93–100 °C. You used \(Int(input.waterTemp)) °C."))
            } else if let roastIndex, roastIndex >= 3, input.waterTemp > 93 {
                findings.append(Finding(level: .warning, title: "Hot water for a dark roast",
                                        detail: "Dark roasts extract easily. 83–90 °C keeps bitterness down. You used \(Int(input.waterTemp)) °C."))
            } else if abs(input.waterTemp - recipe.temperature) > 2.5 {
                findings.append(Finding(level: .info, title: "Water \(Int(input.waterTemp)) °C (recipe \(Int(recipe.temperature)) °C)",
                                        detail: "Hotter water extracts more. Cooler water extracts less."))
            }
        }

        if let days = input.daysOffRoast {
            if tooFresh {
                findings.append(Finding(level: .info, title: "Very fresh beans (\(days) days)",
                                        detail: "Trapped CO₂ pushes water away and causes uneven extraction. Light roasts often peak 7–21 days after roasting."))
            } else if stale {
                findings.append(Finding(level: .info, title: "Beans are \(days) days off roast",
                                        detail: "Aromatics fade over time, so cups get flatter and more papery."))
            }
        }

        if let ideal = input.filterIdealRoast, let roastIndex {
            if ideal == .dark && roastIndex <= 1 {
                findings.append(Finding(level: .info, title: "Dark-roast paper with a light roast",
                                        detail: "\(input.filterName) is tuned for dark roasts at about 83 °C. With light roasts, a T-92 or T-90 usually extracts better."))
            } else if ideal == .light && roastIndex >= 3 {
                findings.append(Finding(level: .info, title: "Light-roast paper with a dark roast",
                                        detail: "\(input.filterName) is tuned for light roasts. A T-83 or T-90 brings more body and less harshness to darker roasts."))
            }
        }

        if input.grinder == nil {
            findings.append(Finding(level: .info, title: "No grinder selected",
                                    detail: "Add your grinder in Gear and log the setting so suggestions can say exactly how many clicks to change."))
        } else if input.grinder?.currentValue == nil {
            findings.append(Finding(level: .info, title: "Grind setting not logged",
                                    detail: "Log the grind setting so suggestions can give you an exact number."))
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
            signals["fresh"] = ramp(6 - Double(days), 0, 4)
            signals["stale"] = ramp(Double(days), 30, 60)
        }
        signals["filterFast"] = filterFast.signal
        signals["filterSlow"] = input.filterFlow == .slow ? 1 : input.filterFlow == .medium ? 0.5 : 0
        signals["paperForDark"] = (input.filterIdealRoast == .dark).signal
        signals["paperForLight"] = (input.filterIdealRoast == .light).signal
        signals["waterLogged"] = input.waterLogged.signal
        signals["fourSix"] = recipe.id.hasPrefix("kasuya-46").signal
        signals["immersion"] = recipe.steps.contains { $0.valve == .closed }.signal
        signals["betterBefore"] = better?.by ?? 0

        let took = "Brew took \(input.totalTime.mmss), \(Int(abs(timeDelta))) s \(timeDelta > 0 ? "longer" : "faster") than planned"
        var reasons = input.commonReasons()
        reasons["timeShort"] = took
        reasons["timeLong"] = took
        if let drawdown, let expectedDrawdown {
            let text = "Drawdown \(drawdown.mmss), about \(expectedDrawdown.mmss) expected"
            reasons["drawdownFast"] = text
            reasons["drawdownSlow"] = text
        }
        reasons["flowFast"] = "Average pour rate \(fmt1(flow)) g/s"
        reasons["flowSlow"] = reasons["flowFast"]
        reasons["pourTiming"] = "Pours started \(Int(offPlan.rounded())) s off the plan on average"
        reasons["bloomPoor"] = bloomSmall || !bloomShort ? "Bloom was \(fmt1(bloomRatio ?? 0))× dose" : "Bloom lasted \(Int(bloomDuration ?? 0)) s"
        reasons["tempLow"] = "Water was \(Int(temp)) °C"
        reasons["tempHigh"] = reasons["tempLow"]
        reasons["ratioLow"] = "Brewed at 1:\(fmt1(ratio))"
        reasons["ratioHigh"] = reasons["ratioLow"]
        reasons["filterFast"] = "\(input.filterName) drains fast"

        func words(_ tip: String) -> AdviceNet.Words? {
            switch tip {
            case "grind-finer":
                return input.grindWords(coarser: false, steps: timeVeryOff ? 2 : 1, why: "Finer coffee gives more away and slows the water: sweeter, less sour.")
            case "grind-coarser":
                return input.grindWords(coarser: true, steps: timeVeryOff ? 2 : 1, why: "Coarser coffee gives less away and drains faster: less bitter, less harsh.")
            case "temp-up":
                let least: Double = light > 0 && temp < 92 ? 94 : 0
                let target: Double = min(max(temp + 3, least), 100).rounded(.down)
                return .init("Use hotter water: \(Int(target)) °C", "Heat dissolves more sweetness and aroma, without changing the flow.", waterTemp: target)
            case "temp-down":
                let most: Double = dark > 0 && temp > 93 ? 90 : 100
                let target: Double = max(min(temp - 3, most), 80).rounded(.down)
                return .init("Use cooler water: \(Int(target)) °C",
                             dark > 0 ? "Dark roasts dissolve easily and turn harsh when the water is too hot." : "Cooler water leaves more of the bitter part behind.",
                             waterTemp: target)
            case "evenness":
                let detail: String
                if unevenTaste {
                    detail = "Sour and bitter together: water rushes past some of the coffee and stays too long in the rest. Pour gently in the centre, and swirl after the bloom and the last pour so the bed is flat."
                } else if timeLong {
                    detail = "Slow but still sour: the water found a channel or the paper clogged, so a finer grind won't help. Pour gently in the centre and swirl so the bed is flat."
                } else {
                    detail = "Quick but still bitter: usually a channel, or water too hot for this roast. Pour gently in the centre."
                }
                return .init("Even out the extraction", detail)
            case "drawdown":
                return .init("Speed up the drawdown", "Swirl gently instead of stirring at the end, and stay off the paper walls."
                             + (filterSlowish ? " A faster paper (CAFEC Abaca+, T-92, Hario tabbed or Sibarist FAST) helps too." : ""))
            case "fines": return .init("Reduce fines",
                "Coffee dust clogs the paper and over-extracts. Go a little coarser, or sift the dust out.")
            case "bloom": return .init("Bloom longer and bigger",
                "Use 2–3× the dose in water for 40–45 s, and swirl so nothing stays dry.")
            case "ratio-more": return .init("Use all of the water",
                "You stopped short of \(Int(recipe.water)) g. Less water makes the cup stronger and extracts less.")
            case "ratio-less": return .init("Stop at \(Int(recipe.water)) g",
                "More water than planned dilutes the cup and keeps pulling out the late, bitter part.")
            case "dose-up": return .init("Use a bit more coffee",
                "Strength is mostly the ratio. Try 1 g more (about 1:\(fmt1(max(targetRatio - 1, 12.0)))) with the same water.")
            case "ratio-longer": return .init("Use a longer ratio",
                "Try about 1:\(fmt1(targetRatio + 1)): the same coffee with more water, or 1 g less coffee.")
            case "steep-longer": return .init("Steep longer",
                "Open the valve 20–30 s later: stronger, and more extracted.")
            case "steep-shorter": return .init("Steep shorter",
                "Open the valve 20–30 s earlier: lighter, and less bitter.")
            case "46-sweet": return .init("Shift the 4:6 balance toward sweetness",
                "The first 40 % set the balance. Make the first pour smaller and the second larger (e.g. 50 g, then 70 g).")
            case "46-more": return .init("Split the last 60 % into more pours",
                "In 4:6 the number of pours after the first two sets the strength. One more makes it stronger.")
            case "46-fewer": return .init("Use fewer pours for the last 60 %",
                "In 4:6 two larger pours instead of three give a lighter cup.")
            case "agitation-up": return .init("Add a little agitation",
                "Pour a bit faster, or swirl gently after the bloom and the last pour.")
            case "gentle": return .init("Pour more gently",
                "Lower the kettle and keep a thin, steady stream. Hard pours stir up the bed and pull out bitter, drying compounds.")
            case "walls": return .init("Pour in the centre and flatten the bed",
                "Water poured onto the paper runs past the coffee. Finish with a gentle swirl.")
            case "rinse": return .init("Rinse the paper well",
                "Plenty of hot water takes the paper taste away and heats the brewer.")
            case "timing": return .init("Stay closer to the pour times",
                "Early or late pours change the contact time, so cups differ even at the same grind. Let the sounds call out the next pour.")
            case "filter-slower": return .init("Try a slower paper",
                "CAFEC T-90 or the Hario standard paper keep the water in contact longer.")
            case "paper-dark": return .init("Use a dark-roast paper",
                "CAFEC T-83 (or T-90) gives dark roasts more body and less harshness.")
            case "paper-light": return .init("Use a light-roast paper",
                "\(input.filterName) is made for dark roasts. CAFEC T-92 or T-90 gets more out of light ones.")
            case "fresh": return .init("Use fresher beans",
                "Aroma and sweetness fade with time, so cups turn flat and bitterness stands out.")
            case "rest": return .init("Let the beans rest",
                "Fresh beans release gas that pushes the water away. Give them a few more days.")
            case "water": return .init("Check your water",
                "Very soft water tastes flat or sour, very hard water dulls the acidity. Aim for about 50–100 ppm hardness.")
            case "clean": return .init("Clean grinder and brewer",
                "Old coffee oils taste bitter and dry, whatever the bean.")
            case "clarity": return clarityAdvice(recipe: recipe, input: input).map { .init($0.title, $0.detail) }
            case "history": return better.flatMap { input.historyWords($0.brew, cup: "brew") }
            default: return nil
            }
        }

        let perfect = feedback.contains(.perfect)
        let sorted = perfect ? [input.repeatTip(cup: "brew")]
            : AdviceNet.suggestions(AdviceNet.rank(espresso: false, signals), signals: signals, reasons: reasons, better: better?.brew, words: words)
        let suggestedGrind = perfect ? input.grinder?.currentValue : AdviceNet.nextSetting(sorted)?.grindTarget
        let sour = taste["sour", default: 0] >= 0.5
        let bitter = taste["bitter", default: 0] >= 0.5

        // Headline
        let headline: String
        if taste["quiet", default: 0] > 0 {
            headline = "Tap what you tasted, then the tips get more exact."
        } else if taste["untasted", default: 0] > 0 {
            switch lean {
            case .balanced: headline = "Everything went to plan. Now taste it and tell BrewCurve how it was."
            case .over: headline = "The data leans over-extracted: watch for bitterness."
            case .under: headline = "The data leans under-extracted: watch for sourness."
            default: headline = "Taste it and tell BrewCurve how it was to get tailored tips."
            }
        } else if perfect {
            headline = "Nailed it. These settings are your reference for this coffee."
        } else if lean == .uneven {
            headline = "Sour and bitter at the same time points to uneven extraction."
        } else if sour && lean == .under {
            headline = "Under-extracted: the brew data agrees with the sourness."
        } else if bitter && lean == .over {
            headline = "Over-extracted: the brew data agrees with the bitterness."
        } else if sour || bitter {
            headline = "Here's what to change next time, most impactful first."
        } else {
            headline = "A few tweaks for next time."
        }

        return BrewAnalysis(pours: pours, metrics: metrics,
                            findings: findings.sorted { $0.level.rawValue > $1.level.rawValue },
                            suggestions: sorted, lean: lean, headline: headline, suggestedGrind: suggestedGrind)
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
    static func clarityAdvice(recipe: Recipe, input: AnalysisInput) -> (title: String, detail: String)? {
        let alternative = RecipeFilter.clearerAlternative(to: recipe, among: input.alternatives)
        let paper = input.filterFlow == .fast ? nil : "A fast paper like CAFEC T-92 or Abaca+ brings out brighter, more defined flavours."
        guard let alternative else {
            return paper.map { ("Try a faster paper", $0) }
        }
        let by = alternative.author.isEmpty ? "" : " by \(alternative.author)"
        let detail = "\(alternative.name)\(by) is cleaner and brighter than \(recipe.name)." + (paper.map { " \($0)" } ?? "")
        return ("Try \(alternative.name) for more clarity", detail)
    }
}
