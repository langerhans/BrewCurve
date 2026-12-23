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
        if !timeShort && !timeLong {
            findings.append(Finding(level: .good, title: "Shot time \(input.totalTime.mmss)",
                                    detail: "Right on the \(recipe.targetTime.mmss) target (±\(Int(timeTolerance)) s)."))
        } else if timeShort {
            findings.append(Finding(level: .warning, title: "Fast shot: \(input.totalTime.mmss)",
                                    detail: "\(Int(-timeDelta)) s faster than the \(recipe.targetTime.mmss) target. Usually the grind is too coarse or the dose too low."))
        } else {
            findings.append(Finding(level: .warning, title: "Slow shot: \(input.totalTime.mmss)",
                                    detail: "\(Int(timeDelta)) s slower than the \(recipe.targetTime.mmss) target. Usually the grind is too fine or the dose too high."))
        }

        if ratio > 0 {
            let ratioText = String(format: "1:%.1f", ratio)
            if ratioLow || ratioHigh {
                findings.append(Finding(level: .info, title: "Ratio \(ratioText), planned \(recipe.ratioText)",
                                        detail: "\(input.finalWeight.grams) in the cup instead of \(recipe.water.grams)."))
            } else {
                findings.append(Finding(level: .good, title: "Ratio \(ratioText)",
                                        detail: "\(input.finalWeight.grams) from \(String(format: "%.1f g", input.dose)), as planned."))
            }
        }

        if let drops {
            if drops < 3 {
                findings.append(Finding(level: .warning, title: "Early first drops (\(drops.mmss))",
                                        detail: "Coffee came through almost at once. That points to a coarse grind or a channel through the puck."))
            } else if drops > 12 {
                findings.append(Finding(level: .info, title: "Late first drops (\(drops.mmss))",
                                        detail: "A fine grind or a long pre-infusion. Fine if the taste is right."))
            } else {
                findings.append(Finding(level: .good, title: "First drops at \(drops.mmss)",
                                        detail: "A normal start for a shot."))
            }
        }

        if let cupFlow {
            findings.append(Finding(level: cupFlow >= recipe.flowMin && cupFlow <= recipe.flowMax ? .good : .info,
                                    title: String(format: "Flow %.1f g/s", cupFlow),
                                    detail: String(format: "Average in the cup after the first drops. Recipe: %.1f–%.1f g/s.", recipe.flowMin, recipe.flowMax)))
        }

        if let pressure {
            if pressureLow {
                findings.append(Finding(level: .warning, title: String(format: "Low pressure: %.1f bar", pressure.peak),
                                        detail: String(format: "The recipe expects about %.0f bar. The puck gave little resistance: grind finer or dose a little more.", targetPressure)))
            } else {
                findings.append(Finding(level: .good, title: String(format: "Peak pressure %.1f bar", pressure.peak),
                                        detail: String(format: "Recipe: about %.0f bar.", targetPressure)))
            }
            if pressure.suddenDrop >= 2, let time = pressure.dropTime {
                findings.append(Finding(level: .warning, title: String(format: "Pressure fell %.1f bar", pressure.suddenDrop) + " at \(time.mmss)",
                                        detail: "A sudden drop during the shot usually means a channel opened in the puck."))
            }
            if let temperature = pressure.averageTemperature, abs(temperature - input.waterTemp) > 2 {
                findings.append(Finding(level: .info, title: String(format: "Brew temperature %.1f °C", temperature),
                                        detail: "Planned \(Int(input.waterTemp)) °C. Let the machine heat up fully and flush before the shot."))
            }
        }

        if let days = input.daysOffRoast {
            let phase = BeanAge.phase(days)
            if phase == .resting {
                findings.append(Finding(level: .info, title: "Beans still resting (\(days) d)",
                                        detail: "Lots of CO₂ makes shots gush and channel. Beans taste best from two weeks after roasting."))
            } else if phase == .old {
                findings.append(Finding(level: .info, title: "Older beans (\(days) d)",
                                        detail: "Flavour fades and shots run faster. Grind finer to compensate, or use fresher beans."))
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

        let took = "Shot took \(input.totalTime.mmss), \(Int(abs(timeDelta))) s \(timeDelta > 0 ? "longer" : "faster") than planned"
        var reasons = input.commonReasons()
        reasons["timeShort"] = took
        reasons["timeLong"] = took
        reasons["tooOpen"] = fast >= lowPressure ? took : "Peak pressure only \(fmt1(pressure?.peak ?? 0)) bar"
        if let pressure, pressure.suddenDrop >= 2, let time = pressure.dropTime {
            reasons["channel"] = "Pressure fell \(fmt1(pressure.suddenDrop)) bar at \(time.mmss)"
        } else {
            reasons["channel"] = "First drops after \((drops ?? 0).mmss)"
        }
        reasons["heatOff"] = "Machine at \(fmt1(heat)) °C, \(Int(temp)) °C planned"
        reasons["tempLow"] = "Brewed at \(Int(heat)) °C"
        reasons["tempHigh"] = reasons["tempLow"]
        reasons["ratioLow"] = "Ratio 1:\(fmt1(ratio))"
        reasons["ratioHigh"] = reasons["ratioLow"]

        func yieldText(_ ratio: Double) -> String { "1:\(fmt1(ratio)) (\(Int((input.dose * ratio).rounded())) g)" }

        func words(_ tip: String) -> AdviceNet.Words? {
            switch tip {
            case "puck":
                return .init("Improve the puck prep",
                             "Break up clumps with a WDT tool, level the bed and tamp straight. Through a channel the water rushes past: one part turns bitter and dry while the rest stays sour.")
            case "grind-finer":
                return input.grindWords(coarser: false, steps: timeVeryOff ? 2 : 1, why: "Finer coffee slows the shot down: sweeter, less sour.")
            case "grind-coarser":
                return input.grindWords(coarser: true, steps: timeVeryOff ? 2 : 1, why: "Coarser coffee lets the water through faster: a quicker, less bitter shot.")
            case "ratio-longer":
                if ratioLow {
                    return .init("Let it run to \(recipe.water.grams)", "You stopped at \(input.finalWeight.grams). A longer shot is less intense and sweeter.")
                }
                return .init("Longer ratio: \(yieldText(max(ratio, targetRatio) + 0.3))", "A few more grams make the shot sweeter and less intense, without touching the grind.")
            case "ratio-shorter":
                if ratioHigh {
                    return .init("Stop at \(recipe.water.grams)", "You let it run to \(input.finalWeight.grams). The last grams are the thinnest and most bitter.")
                }
                return .init("Shorter ratio: \(yieldText(max(min(ratio, targetRatio) - 0.3, 1)))", "Stop a few grams earlier: the last ones are the most bitter. The grind can stay.")
            case "dose-up":
                return .init("Dose 1 g more (\(fmt1(input.dose + 1)) g)", "Keep the ratio with a little more coffee for a heavier shot. Go a touch coarser if it then runs slow.")
            case "temp-up":
                let target = min(temp.rounded(.down) + 2, 98)
                return .init("Brew hotter: \(Int(target)) °C", light > 0 ? "Light roasts need the heat to turn sweet." : "Hotter water brings out more sweetness and aroma.",
                             waterTemp: target)
            case "temp-down":
                let target = max(temp.rounded(.down) - 2, 85)
                return .init("Brew cooler: \(Int(target)) °C",
                             dark > 0 ? "Dark roasts give everything away easily and turn bitter when hot." : "Cooler water leaves more of the harsh part behind.",
                             waterTemp: target)
            case "preinfusion":
                return .init("Pre-infuse longer", "Start with 5–8 s at 2–4 bar, so the whole puck is wet before the full pressure.")
            case "heat": return .init("Let the machine heat up fully",
                "Wait a few minutes longer and flush through the portafilter before the shot.")
            case "fresh": return .init("Use fresher beans",
                "Espresso shows it first when the aroma fades. It is best two to six weeks off roast.")
            case "rest": return .init("Let the beans rest",
                "Fresh beans are full of gas: shots gush and channel. Give them two weeks after roasting.")
            case "water": return .init("Check your water",
                "Very soft water tastes flat or sour, very hard water dulls everything and scales up the machine. Aim for about 50–100 ppm hardness.")
            case "clean": return .init("Clean machine and grinder",
                "Old coffee oils taste bitter and dry, whatever the bean. Backflush and brush out the grinder.")
            case "history": return better.flatMap { input.historyWords($0.brew, cup: "shot") }
            default: return nil
            }
        }

        let perfect = feedback.contains(.perfect)
        let sorted = perfect ? [input.repeatTip(cup: "shot")]
            : AdviceNet.suggestions(AdviceNet.rank(espresso: true, signals), signals: signals, reasons: reasons, better: better?.brew, words: words)
        let suggestedGrind = perfect ? input.grinder?.currentValue : AdviceNet.nextSetting(sorted)?.grindTarget

        let headline: String
        if taste["quiet", default: 0] > 0 {
            headline = "Tap what you tasted, then the tips get more exact."
        } else if taste["untasted", default: 0] > 0 {
            switch lean {
            case .balanced: headline = "The shot went to plan. Now taste it and tell BrewCurve how it was."
            case .under: headline = "The shot ran fast: watch for sourness."
            case .over: headline = "The shot ran slow: watch for bitterness."
            case .uneven: headline = "The data hints at channeling. Taste it and tell BrewCurve how it was."
            case .unknown: headline = "Taste it and tell BrewCurve how it was to get tailored tips."
            }
        } else if perfect {
            headline = "Nailed it. These settings are your reference for this coffee."
        } else if lean == .uneven {
            headline = "Sour and bitter together points to channeling. Start with the puck prep."
        } else if sour && timeShort {
            headline = "Under-extracted: the fast shot explains the sourness."
        } else if bitter && timeLong {
            headline = "Over-extracted: the slow shot explains the bitterness."
        } else {
            headline = "Here's what to change next time, most impactful first."
        }

        let metrics = BrewMetrics(timeDelta: timeDelta, timeTolerance: timeTolerance, drawdown: nil,
                                  expectedDrawdown: nil, averageFlow: cupFlow, peakFlow: nil,
                                  bloomRatio: nil, bloomDuration: nil, ratio: ratio)
        return BrewAnalysis(pours: [], metrics: metrics,
                            findings: findings.sorted { $0.level.rawValue > $1.level.rawValue },
                            suggestions: sorted, lean: lean, headline: headline, suggestedGrind: suggestedGrind)
    }
}
