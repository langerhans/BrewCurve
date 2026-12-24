import Foundation

extension Brew {
    /// Earlier brews of the same bean on the same grinder, newest first.
    func relatedHistory(in brews: [Brew]) -> [Brew] {
        guard let beanID = bean?.id else { return [] }
        return brews
            .filter { $0.id != id && $0.bean?.id == beanID && $0.grinderID == grinderID && $0.date < date }
            .sorted { $0.date > $1.date }
    }

    func analysisInput(allBrews: [Brew]) -> AnalysisInput? {
        guard let recipe else { return nil }
        let grinder = grinderSpec.map { GrinderContext(name: grinderName.isEmpty ? tr("grinder") : grinderName, spec: $0, currentValue: grindValue) }
        let history = relatedHistory(in: allBrews).map {
            PastBrew(date: $0.date, recipeID: $0.recipeID, grindValue: $0.grindValue,
                     rating: $0.score, feedback: $0.feedback, totalTime: $0.totalTime,
                     waterTemp: $0.waterTemp, ratio: $0.dose > 0 ? $0.finalWeight / $0.dose : 0)
        }
        let elsewhere = allBrews
            .filter { $0.id != id && $0.bean?.id != bean?.id && !$0.feedbackRaw.isEmpty && $0.date < date && $0.isEspresso == isEspresso }
            .sorted { $0.date > $1.date }
            .prefix(8)
            .map(\.feedback)
        let tds = self.tds.flatMap { $0 > 0 ? $0 : nil }
        // Without the scale's spikes, so a knock doesn't count as an overpour or a fast pour.
        return AnalysisInput(recipe: recipe, samples: WeightCleanup.despiked(samples), usedScale: usedScale, totalTime: totalTime,
                             finalWeight: finalWeight, dose: dose, waterTemp: waterTemp,
                             roastLevel: bean?.roastLevel, daysOffRoast: daysOffRoast,
                             filterName: filterName, filterFlow: filterFlow, filterIdealRoast: filterIdealRoast,
                             grinder: grinder, feedback: feedback, history: history, machine: machineSamples,
                             alternatives: RecipeLibrary.presets,
                             score: score, tasteScores: tasteScores, process: bean?.process,
                             extraction: tds == nil ? nil : extractionYield, tds: tds, waterLogged: waterID != nil,
                             elsewhere: elsewhere)
    }

    func analyze(allBrews: [Brew]) -> BrewAnalysis? {
        analysisInput(allBrews: allBrews).map(BrewAnalyzer.analyze)
    }

    /// The last brew of this bean with this recipe, when its review left something to improve.
    static func lastToImprove(beanID: UUID, recipeID: String, in brews: [Brew]) -> Brew? {
        let last = brews.filter { $0.bean?.id == beanID && $0.recipeID == recipeID }.max { $0.date < $1.date }
        return last.flatMap { $0.isReviewed && !$0.feedback.contains(.perfect) ? $0 : nil }
    }

    /// Days off roast at the time of brewing.
    var daysOffRoast: Int? {
        bean?.daysOffRoast(at: date)
    }
}

struct GrindRecommendation: Equatable {
    var value: Double
    var reason: String
}

/// Picks a starting grind for the next brew from your own history.
enum GrindRecommender {
    static func recommend(beanID: UUID?, grinder: Equipment?, recipeID: String, brews: [Brew]) -> GrindRecommendation? {
        guard let grinder else { return nil }
        let spec = grinder.grinderSpec
        let sameGrinder = brews
            .filter { $0.grinderID == grinder.id && $0.grindValue != nil }
            .sorted { $0.date > $1.date }

        /// Reference brew → its grind. Reviewed with a suggestion → the suggestion. Otherwise → last grind. `scope`: "bean" or "recipe".
        func recommendation(from pool: [Brew], scope: String) -> GrindRecommendation? {
            guard let last = pool.first, let lastValue = last.grindValue else { return nil }
            if last.feedback.contains(.perfect) || last.rating >= 5 {
                return GrindRecommendation(value: lastValue, reason: tr("start-grind.reference-\(scope)"))
            }
            if let suggested = last.suggestedGrind, suggested != lastValue {
                return GrindRecommendation(value: suggested,
                                           reason: tr("start-grind.suggested-\(scope)", ["from": spec.format(lastValue), "to": spec.format(suggested)]))
            }
            if let best = pool.filter({ $0.score >= 4 }).max(by: { $0.score < $1.score }), let bestValue = best.grindValue {
                return GrindRecommendation(value: bestValue, reason: tr("start-grind.best-\(scope)", ["stars": num(StarScore.text(best.score))]))
            }
            return GrindRecommendation(value: lastValue, reason: tr("start-grind.last-\(scope)"))
        }

        if let beanID {
            let sameBean = sameGrinder.filter { $0.bean?.id == beanID }
            let sameRecipe = sameBean.filter { $0.recipeID == recipeID }
            if let result = recommendation(from: sameRecipe.isEmpty ? sameBean : sameRecipe, scope: "bean") {
                return result
            }
        }
        if let result = recommendation(from: sameGrinder.filter { $0.recipeID == recipeID }, scope: "recipe") {
            return result
        }
        if let last = sameGrinder.first, let value = last.grindValue {
            return GrindRecommendation(value: value, reason: tr("start-grind.last-grinder"))
        }
        return nil
    }
}
