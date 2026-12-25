import Foundation

/// Two brews side by side: what was different, and which one to compare with. Pure, so it is tested without SwiftData;
/// `Brew.comparisonCup` feeds it. Same rules as `BrewComparison` on Android.
enum BrewComparison {
    struct Cup {
        var id = UUID()
        var date = Date()
        var espresso = false
        var beanID: UUID?
        var beanName = ""
        var recipeID = ""
        var recipeName = ""
        var score = 0.0
        /// The taste chips as one text.
        var taste = ""
        var grind = ""
        var dose = 0.0
        var water = 0.0
        var time = 0.0
        var temperature = 0.0
        var daysOffRoast: Int?
        var extraction: Double?
        var grinder = ""
        var brewer = ""
        var filter = ""
        var waterProfile = ""

        var ratio: Double { dose > 0 ? water / dose : 0 }
    }

    struct Row: Equatable, Identifiable {
        let title: String
        let left: String
        let right: String
        let differs: Bool
        var id: String { title }
    }

    /// The brews that can be compared with `cup` (filter with filter, espresso with espresso): the same beans first,
    /// newest first.
    static func candidates(_ cup: Cup, in cups: [Cup]) -> [Cup] {
        cups.filter { $0.id != cup.id && $0.espresso == cup.espresso }
            .sorted { a, b in
                let first = sameBean(cup, a), second = sameBean(cup, b)
                return first != second ? first : a.date > b.date
            }
    }

    /// Shown first: the best rated cup of the same beans and recipe, else the last one of the same beans, of the same
    /// recipe, of any.
    static func partner(_ cup: Cup, in cups: [Cup]) -> Cup? {
        let others = candidates(cup, in: cups)
        let sameRecipe = others.filter { $0.recipeID == cup.recipeID }
        return sameRecipe.filter { sameBean(cup, $0) && $0.score > 0 }.max { ($0.score, $0.date) < ($1.score, $1.date) }
            ?? others.first { sameBean(cup, $0) }
            ?? sameRecipe.first
            ?? others.first
    }

    private static func sameBean(_ a: Cup, _ b: Cup) -> Bool { a.beanID != nil && a.beanID == b.beanID }

    /// Rows without a value on both sides are left out. Tiny differences (a second, a gram) don't count as different.
    static func rows(_ left: Cup, _ right: Cup) -> [Row] {
        let espresso = left.espresso
        func text(_ title: String, _ value: (Cup) -> String) -> Row {
            Row(title: title, left: value(left), right: value(right), differs: value(left) != value(right))
        }
        func number(_ title: String, _ tolerance: Double, _ show: (Double) -> String, _ value: (Cup) -> Double?) -> Row {
            let a = value(left).flatMap { $0 > 0 ? $0 : nil }
            let b = value(right).flatMap { $0 > 0 ? $0 : nil }
            let differs: Bool
            if let a, let b { differs = abs(a - b) >= tolerance - 1e-9 } else { differs = a != b }
            return Row(title: title, left: a.map(show) ?? "", right: b.map(show) ?? "", differs: differs)
        }
        let rows: [Row] = [
            number(tr("Rating"), 0.1, { StarScore.text($0) + " ★" }, { $0.score }),
            text(tr("Taste")) { $0.taste },
            text(tr("Beans")) { $0.beanName },
            text(tr("Recipe")) { $0.recipeName },
            text(tr("Grind")) { $0.grind },
            number(tr("Dose"), 0.2, { num1($0) + " g" }, { $0.dose }),
            number(tr(espresso ? "Yield|short" : "Water"), espresso ? 1 : 3, { String(format: "%.0f g", $0) }, { $0.water }),
            number(tr("Ratio"), 0.2, { "1:" + num1($0) }, { $0.ratio }),
            number(tr("Time"), espresso ? 1 : 3, { $0.mmss }, { $0.time }),
            number(tr(espresso ? "Brew temp" : "Water temp"), 1, { "\(Int($0)) °C" }, { $0.temperature }),
            number(tr("Days off roast"), 1, { "\(Int($0))" }, { $0.daysOffRoast.map(Double.init) }),
            number(tr("Extraction"), 0.1, { num1($0) + " %" }, { $0.extraction }),
            text(tr("Grinder")) { $0.grinder },
            text(tr(espresso ? "Brewer|machine" : "Brewer")) { $0.brewer },
            text(tr("Filter")) { $0.filter },
            text(tr("Water profile")) { $0.waterProfile },
        ]
        return rows.filter { !$0.left.isEmpty || !$0.right.isEmpty }
    }
}
