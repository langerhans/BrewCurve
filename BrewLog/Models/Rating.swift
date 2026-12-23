import Foundation

/// Ratings in tenths of a star (a tap gives halves, sliding the rest). Whole stars stay in `Brew.rating` (rounded down), so brews rated before half stars existed, older
/// app versions and backups keep working; the exact value is kept next to it.
enum StarScore {
    static func snapped(_ value: Double) -> Double {
        value.isFinite && value > 0 ? min(max((value * 10).rounded() / 10, 0.5), 5) : 0
    }

    /// Whole stars for an exact rating: 4.5 → 4, and 0.5 → 1 so it still counts as rated.
    static func whole(_ stars: Double) -> Int { stars > 0 ? max(Int(stars), 1) : 0 }

    /// The exact rating. Whole stars win when both don't belong together (never rated exactly, or changed by an
    /// older version).
    static func score(rating: Int, stars: Double) -> Double {
        stars > 0 && whole(stars) == rating ? stars : Double(rating)
    }

    /// "4" or "4.5".
    static func text(_ score: Double) -> String {
        score == score.rounded() ? String(format: "%.0f", score) : String(format: "%.1f", score)
    }

    static func word(_ score: Double) -> String {
        switch score {
        case ..<0.5: return "Tap or slide to rate"
        case ..<1.5: return "Not for me"
        case ..<2.5: return "Below average"
        case ..<3.5: return "Decent"
        case ..<4.5: return "Good"
        case ..<5: return "Great"
        default: return "Outstanding"
        }
    }
}

/// What can be scored one by one, by how strongly it came through.
enum TasteAspect: String, Codable, CaseIterable, Identifiable {
    case aroma, sweetness, acidity, body, aftertaste
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// How good the coffee itself is. A well brewed cup can still be nothing special.
enum BeanVerdict: String, Codable, CaseIterable, Identifiable {
    case standout, solid, ordinary
    var id: String { rawValue }
    var title: String {
        switch self {
        case .standout: return "Standout"
        case .solid: return "Solid"
        case .ordinary: return "Nothing special"
        }
    }
    var symbol: String {
        switch self {
        case .standout: return "trophy.fill"
        case .solid: return "hand.thumbsup.fill"
        case .ordinary: return "equal.circle.fill"
        }
    }
}

enum BuyAgain: String, Codable, CaseIterable, Identifiable {
    case yes, maybe, no
    var id: String { rawValue }
    var title: String {
        switch self {
        case .yes: return "Buy again"
        case .maybe: return "Maybe"
        case .no: return "Not again"
        }
    }
    var symbol: String {
        switch self {
        case .yes: return "cart.fill"
        case .maybe: return "questionmark.circle.fill"
        case .no: return "xmark.circle.fill"
        }
    }
}
