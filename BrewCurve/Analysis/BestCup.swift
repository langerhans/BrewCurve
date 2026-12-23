import Foundation

/// The best rated earlier brew of the same recipe and bean: its weight curve is drawn next to the live one, so a
/// good cup can be poured again. Same rules as `BestCup` on Android.
enum BestCup {
    static let minRating = 4.0
    /// Points kept of the curve; enough for a smooth line, cheap to redraw ten times a second.
    static let maxPoints = 80

    struct Candidate {
        let id: UUID
        let recipeID: String
        let beanID: UUID?
        let rating: Double
        let date: Date
        let water: Double
        let usedScale: Bool
    }

    /// The highest rating wins, then the most recent. Brews of another size than ±25 % don't count: scaled that far,
    /// the curve says little.
    static func pick(_ candidates: [Candidate], recipeID: String, beanID: UUID?, water: Double, excluding: UUID? = nil) -> UUID? {
        guard !recipeID.isEmpty, water > 0 else { return nil }
        return candidates
            .filter {
                $0.id != excluding && $0.recipeID == recipeID && $0.beanID == beanID && $0.rating >= minRating
                    && $0.usedScale && $0.water > 0 && (0.8...1.25).contains(water / $0.water)
            }
            .max { ($0.rating, $0.date) < ($1.rating, $1.date) }?
            .id
    }

    /// The curve thinned out and scaled to today's amount of water.
    static func curve(_ samples: [WeightSample], from: Double, to water: Double) -> [WeightSample] {
        guard samples.count >= 10, from > 0, water > 0 else { return [] }
        let step = max((samples.count + maxPoints - 1) / maxPoints, 1)
        var indices = Array(stride(from: 0, to: samples.count, by: step))
        if indices.last != samples.count - 1 { indices.append(samples.count - 1) }
        return indices.map { WeightSample(t: samples[$0].t, w: max(samples[$0].w, 0) * water / from) }
    }

    static func curve(in brews: [Brew], recipeID: String, beanID: UUID?, water: Double, excluding: UUID? = nil) -> [WeightSample] {
        let candidates = brews.map {
            Candidate(id: $0.id, recipeID: $0.recipeID, beanID: $0.bean?.id, rating: $0.score, date: $0.date,
                      water: $0.targetWater, usedScale: $0.usedScale)
        }
        guard let id = pick(candidates, recipeID: recipeID, beanID: beanID, water: water, excluding: excluding),
              let brew = brews.first(where: { $0.id == id }) else { return [] }
        return curve(WeightCleanup.despiked(brew.samples), from: brew.targetWater, to: water)
    }
}

/// Quick weigh with a coffee dose: the brew ratio so far and the water for a common ratio.
enum QuickRatio {
    static let usual = 16.0

    /// "1:12.3", or nil while there is nothing in the cup.
    static func text(weight: Double, coffee: Double) -> String? {
        guard coffee > 0, weight >= 1 else { return nil }
        return String(format: "1:%.1f", weight / coffee)
    }

    /// The reading to keep as the coffee dose; nil when it can't be one.
    static func dose(from weight: Double) -> Double? {
        guard weight >= 3, weight <= 150 else { return nil }
        return (weight * 10).rounded() / 10
    }
}
