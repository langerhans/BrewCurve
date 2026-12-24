import Foundation

// Rule-based espresso analysis (no AI). Same output as `BrewAnalyzer`, with espresso rules (weights in Shared/advice.json):
//  • Shot time is mostly grind: fast + sour → grind finer, slow + bitter → grind coarser.
//  • At a good shot time the ratio does the fine-tuning: sour → let it run longer, bitter → stop earlier.
//  • Temperature is the third lever: hotter for sour or light roasts, cooler for bitter or dark roasts.
//  • Sour and bitter together, very early first drops or a sudden pressure drop → channeling → puck prep.
//  • Weak / strong is the ratio or the dose.

enum EspressoAnalyzer {
    /// A shot within ±3 s of the target time counts as on time.
    static let timeTolerance: Double = 3
    /// Ratio within ±0.2 of the recipe (e.g. 1:1.8–1:2.2 for 1:2) counts as on target.
    static let ratioTolerance: Double = 0.2

    /// Time of the first gram in the cup.
    static func firstDrops(_ samples: [WeightSample]) -> Double? {
        samples.first { $0.w >= 1 }?.t
    }

    struct PressureSummary: Equatable {
        var peak: Double
        /// Largest fall within 2 s while the pump was still pushing (not the ramp-down at the end).
        var suddenDrop: Double
        var dropTime: Double?
        var averageTemperature: Double?
    }

    static func pressureSummary(_ machine: [MachineSample]) -> PressureSummary? {
        guard machine.count >= 4, let peakSample = machine.max(by: { $0.p < $1.p }), peakSample.p >= 1 else { return nil }
        let end = machine.last?.t ?? 0
        var drop = 0.0
        var dropTime: Double?
        // Only between the peak and 3 s before the end, so the normal ramp-down at the end doesn't count.
        let window = machine.filter { $0.t >= peakSample.t && $0.t <= end - 3 }
        for (i, sample) in window.enumerated() {
            for later in window[(i + 1)...] where later.t - sample.t <= 2 {
                if sample.p - later.p > drop {
                    drop = sample.p - later.p
                    dropTime = later.t
                }
            }
        }
        let temperatures = machine.compactMap(\.c)
        let average = temperatures.isEmpty ? nil : temperatures.reduce(0, +) / Double(temperatures.count)
        return PressureSummary(peak: peakSample.p, suddenDrop: drop, dropTime: dropTime, averageTemperature: average)
    }

    static func analyze(_ input: AnalysisInput) -> BrewAnalysis {
        let recipe = input.recipe
        let feedback = input.feedback
        let hasCurve = input.usedScale && input.samples.count > 5
        let ratio = input.dose > 0 ? input.finalWeight / input.dose : 0
        let targetRatio = recipe.ratio
        let timeDelta = input.totalTime - recipe.targetTime
        let timeShort = timeDelta < -timeTolerance
        let timeLong = timeDelta > timeTolerance
        let timeVeryOff = abs(timeDelta) > 8
        let ratioLow = ratio > 0 && ratio < targetRatio - ratioTolerance
        let ratioHigh = ratio > targetRatio + ratioTolerance
        let drops = hasCurve ? firstDrops(input.samples) : nil
        let cupFlow: Double? = drops.flatMap { start in
            input.totalTime - start > 3 ? input.finalWeight / (input.totalTime - start) : nil
        }
        let pressure = pressureSummary(input.machine)
        let targetPressure = recipe.pressure ?? 9
        let pressureLow = pressure.map { $0.peak < targetPressure - 2 } ?? false
        let channelSign = (pressure.map { $0.suddenDrop >= 2 } ?? false) || (drops.map { $0 < 3 } ?? false)
        let roastIndex = input.roastLevel?.index

        // MARK: Findings

        var findings: [Finding] = []
        func find(_ level: FindingLevel, _ key: String, _ args: [String: CustomStringConvertible] = [:]) {
            findings.append(Finding(level, "espresso-findings.\(key)", args))
        }

        let times: [String: CustomStringConvertible] = ["time": input.totalTime.mmss, "planned": recipe.targetTime.mmss,
                                                        "seconds": Int(abs(timeDelta)), "tolerance": Int(timeTolerance)]
        if !timeShort && !timeLong {
            find(.good, "time-good", times)
        } else {
            find(.warning, timeShort ? "time-short" : "time-long", times)
        }

        if ratio > 0 {
            let off = ratioLow || ratioHigh
            find(off ? .info : .good, off ? "ratio-off" : "ratio-good",
                 ["ratio": num1(ratio), "planned": recipe.ratioText, "actual": input.finalWeight.grams, "target": recipe.water.grams,
                  "dose": num1(input.dose)])
        }

        if let drops {
            if drops < 3 {
                find(.warning, "drops-early", ["time": drops.mmss])
            } else if drops > 12 {
                find(.info, "drops-late", ["time": drops.mmss])
            } else {
                find(.good, "drops-good", ["time": drops.mmss])
            }
        }

        if let cupFlow {
            find(cupFlow >= recipe.flowMin && cupFlow <= recipe.flowMax ? .good : .info, "flow",
                 ["flow": num1(cupFlow), "min": num1(recipe.flowMin), "max": num1(recipe.flowMax)])
        }

        if let pressure {
            find(pressureLow ? .warning : .good, pressureLow ? "pressure-low" : "pressure-good",
                 ["bar": num1(pressure.peak), "planned": String(format: "%.0f", targetPressure)])
            if pressure.suddenDrop >= 2, let time = pressure.dropTime {
                find(.warning, "pressure-fell", ["bar": num1(pressure.suddenDrop), "time": time.mmss])
            }
            if let temperature = pressure.averageTemperature, abs(temperature - input.waterTemp) > 2 {
                find(.info, "temp-off", ["temp": num1(temperature), "planned": Int(input.waterTemp)])
            }
        }

        if let days = input.daysOffRoast {
            switch BeanAge.phase(days) {
            case .resting: find(.info, "beans-resting", ["days": days])
            case .prime: break
            case .old: find(.info, "beans-old", ["days": days])
            }
        }

        // MARK: Lean

        let taste = input.tasteSignals()
        let sour = taste["sour", default: 0] >= 0.5
        let bitter = max(taste["bitter", default: 0], taste["astringent", default: 0]) >= 0.5
        let lean: ExtractionLean
        if (sour && bitter) || (channelSign && !timeLong) {
            lean = .uneven
        } else if timeShort || pressureLow {
            lean = .under
        } else if timeLong {
            lean = .over
        } else if sour {
            lean = .under
        } else if bitter {
            lean = .over
        } else {
            lean = .balanced
        }

        // MARK: Suggestions: every number as a signal, 0.5 where it starts to stand out (Shared/advice.json has the weights)
        let temp = input.waterTemp
        let measured = pressure?.averageTemperature
        let heat = measured ?? temp
        let roast = roastIndex ?? 2
        let light: Double = roast == 0 ? 1 : roast == 1 ? 0.7 : 0
        let dark: Double = roast == 4 ? 1 : roast == 3 ? 0.7 : 0
        let better = input.betterBefore()
        let fast = ramp(-timeDelta, 1, 2 * timeTolerance - 1)
        var lowPressure = 0.0
        if let pressure { lowPressure = ramp(targetPressure - pressure.peak, 1, 3) }
        var signals = taste.merging(input.learnedSignals()) { $1 }
        signals["timeShort"] = fast
        signals["timeLong"] = ramp(timeDelta, 1, 2 * timeTolerance - 1)
        signals["tooOpen"] = max(fast, lowPressure)
        var fell = 0.0, early = 0.0
        if let pressure { fell = ramp(pressure.suddenDrop, 1, 3) }
        if let drops { early = ramp(4.5 - drops, 0, 3) }
        signals["channel"] = max(fell, early)
        if let measured { signals["heatOff"] = ramp(abs(measured - temp), 1, 3) }
        let coolForRoast: Double = roast <= 1 ? ramp(94 - heat, 0, 4) : 0
        let hotForRoast: Double = roast >= 3 ? ramp(heat, 90, 94) : 0
        signals["tempLow"] = max(ramp(recipe.temperature - heat, 0, 4), coolForRoast)
        signals["tempHigh"] = max(ramp(heat - recipe.temperature, 0, 4), hotForRoast)
        signals["hotWater"] = ramp(heat, 95, 97)
        signals["coolWater"] = ramp(88 - heat, 0, 3)
        if ratio > 0 {
            signals["ratioLow"] = ramp(targetRatio - ratio, 0, 2 * ratioTolerance)
            signals["ratioHigh"] = ramp(ratio - targetRatio, 0, 2 * ratioTolerance)
        }
        if let extraction = input.extraction {
            signals["yieldLow"] = ramp(19 - extraction, 0, 2)
            signals["yieldHigh"] = ramp(extraction - 21, 0, 2)
        }
        if let tds = input.tds {
            signals["strengthLow"] = ramp(8 - tds, 0, 2)
            signals["strengthHigh"] = ramp(tds - 11, 0, 2)
        }
        signals["light"] = light
        signals["dark"] = dark
        if let days = input.daysOffRoast {
            let age = ageSignals(days)
            signals["fresh"] = age.fresh
            signals["stale"] = age.stale
        }
        signals["waterLogged"] = input.waterLogged.signal
        signals["betterBefore"] = better?.by ?? 0

        let took = tr(timeDelta > 0 ? "why.shot-longer" : "why.shot-faster", times)
        var reasons = input.commonReasons()
        reasons["timeShort"] = took
        reasons["timeLong"] = took
        reasons["tooOpen"] = fast >= lowPressure ? took : tr("why.low-pressure", ["bar": num1(pressure?.peak ?? 0)])
        if let pressure, pressure.suddenDrop >= 2, let time = pressure.dropTime {
            reasons["channel"] = tr("why.pressure-fell", ["bar": num1(pressure.suddenDrop), "time": time.mmss])
        } else {
            reasons["channel"] = tr("why.first-drops", ["time": (drops ?? 0).mmss])
        }
        reasons["heatOff"] = tr("why.heatOff", ["actual": num1(heat), "planned": Int(temp)])
        reasons["tempLow"] = tr("why.shot-temp", ["temp": Int(heat)])
        reasons["tempHigh"] = reasons["tempLow"]
        reasons["ratioLow"] = tr("why.shot-ratio", ["ratio": num1(ratio)])
        reasons["ratioHigh"] = reasons["ratioLow"]

        func yieldText(_ ratio: Double) -> String { "1:\(num1(ratio)) (\(Int((input.dose * ratio).rounded())) g)" }

        // The words are in Shared/lang. Here is only what a tip needs beyond them: its numbers, and which detail fits.
        func words(_ tip: String) -> AdviceNet.Words? {
            let path = "espresso-tips.\(tip)"
            let amounts = ["target": recipe.water.grams, "actual": input.finalWeight.grams]
            switch tip {
            case "grind-finer", "grind-coarser":
                return input.grindWords(coarser: tip == "grind-coarser", steps: timeVeryOff ? 2 : 1, why: tr("\(path).why"))
            case "ratio-longer":
                if ratioLow { return .init(path, amounts, title: "title-stopped", detail: "detail-stopped") }
                return .init(path, ["yield": yieldText(max(ratio, targetRatio) + 0.3)])
            case "ratio-shorter":
                if ratioHigh { return .init(path, amounts, title: "title-overrun", detail: "detail-overrun") }
                return .init(path, ["yield": yieldText(max(min(ratio, targetRatio) - 0.3, 1))])
            case "dose-up": return .init(path, ["dose": num1(input.dose + 1)])
            case "temp-up":
                let target = min(temp.rounded(.down) + 2, 98)
                return .init(path, ["temp": Int(target)], detail: light > 0 ? "detail-light" : "detail", waterTemp: target)
            case "temp-down":
                let target = max(temp.rounded(.down) - 2, 85)
                return .init(path, ["temp": Int(target)], detail: dark > 0 ? "detail-dark" : "detail", waterTemp: target)
            case "history": return better.flatMap { input.historyWords($0.brew, section: "espresso-tips") }
            default: return .init(path)
            }
        }

        let perfect = feedback.contains(.perfect)
        let sorted = perfect ? [input.repeatTip(section: "espresso-tips")]
            : AdviceNet.suggestions(AdviceNet.rank(espresso: true, signals), signals: signals, reasons: reasons, better: better?.brew, words: words)
        let suggestedGrind = perfect ? input.grinder?.currentValue : AdviceNet.nextSetting(sorted)?.grindTarget

        let headline: String
        if taste["quiet", default: 0] > 0 {
            headline = "headline.quiet"
        } else if taste["untasted", default: 0] > 0 {
            headline = "espresso-headline.untasted-\(lean.rawValue)"
        } else if perfect {
            headline = "headline.perfect"
        } else if lean == .uneven {
            headline = "espresso-headline.uneven"
        } else if sour && timeShort {
            headline = "espresso-headline.sour-under"
        } else if bitter && timeLong {
            headline = "espresso-headline.bitter-over"
        } else {
            headline = "headline.change"
        }

        let metrics = BrewMetrics(timeDelta: timeDelta, timeTolerance: timeTolerance, drawdown: nil,
                                  expectedDrawdown: nil, averageFlow: cupFlow, peakFlow: nil,
                                  bloomRatio: nil, bloomDuration: nil, ratio: ratio)
        return BrewAnalysis(pours: [], metrics: metrics,
                            findings: findings.sorted { $0.level.rawValue > $1.level.rawValue },
                            suggestions: sorted, lean: lean, headline: tr(headline), suggestedGrind: suggestedGrind)
    }
}
