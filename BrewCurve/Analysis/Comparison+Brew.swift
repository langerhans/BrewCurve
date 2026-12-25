import Foundation

extension Brew {
    /// This brew as input for `BrewComparison`.
    var comparisonCup: BrewComparison.Cup {
        let tastes = feedback
        return BrewComparison.Cup(
            id: id, date: date, espresso: isEspresso, beanID: bean?.id, beanName: bean?.name ?? "",
            recipeID: recipeID, recipeName: recipeName, score: score,
            taste: TasteFeedback.allCases.filter(tastes.contains).map(\.title).joined(separator: ", "),
            grind: grindDisplay, dose: dose, water: finalWeight, time: totalTime, temperature: waterTemp,
            daysOffRoast: bean?.daysOffRoast(at: date), extraction: extractionYield, grinder: grinderName,
            brewer: brewerName, filter: filterName, waterProfile: waterName)
    }

    /// Only what decides which brews to compare with, for the whole journal at once.
    var comparisonKey: BrewComparison.Cup {
        BrewComparison.Cup(id: id, date: date, espresso: isEspresso, beanID: bean?.id, recipeID: recipeID, score: score)
    }

    /// This brew as input for `BestGrind`; nil without a number for the grind.
    var grindCup: BestGrind.Cup? {
        guard let grindValue, score > 0 else { return nil }
        return BestGrind.Cup(date: date, grinder: grinderID?.uuidString ?? grinderName, grinderName: grinderName,
                             spec: grinderSpec ?? GrinderSpec(), espresso: isEspresso, grind: grindValue, score: score)
    }

    /// What the coffee of this brew cost; nil without a price on the bag.
    var coffeeCost: Double? {
        bean.flatMap { BeanCost.of(dose: dose, price: $0.price, bagWeight: $0.bagWeight) }
    }
}
