import Foundation

/// Which festive look the app wears on a day: feasts first (movable ones follow Easter), else the season.
/// Mirrors web/src/domain/season.ts and android/app …/domain/Season.kt.
enum Season: String, CaseIterable, Identifiable {
    case christmas, newYear, winter, carnival, valentine, spring, easter, summer, coffeeDay, autumn, halloween

    var id: String { rawValue }

    struct Look {
        let title: String
        /// When it shows, for the settings.
        let when: String
        /// Drawings in Assets/Season (from art/season).
        let hat: String
        /// What drifts down behind the cards; empty: nothing falls.
        let falling: [String]
        /// What flies out of a tapped title.
        let burst: [String]
        var snow = false
    }

    var look: Look {
        let confetti = ["bit_confetti1", "bit_confetti2", "bit_confetti3"]
        switch self {
        case .christmas:
            return Look(title: tr("Christmas"), when: tr("1–26 December"), hat: "hat_santa",
                        falling: ["bit_snow", "bit_snow", "bit_flake"], burst: ["bit_flake", "bit_star", "bit_snow"], snow: true)
        case .newYear:
            return Look(title: tr("New Year"), when: tr("31 December and 1 January"), hat: "hat_party",
                        falling: confetti, burst: ["bit_star"] + confetti)
        case .winter:
            return Look(title: tr("Winter"), when: tr("December to February"), hat: "hat_beanie",
                        falling: ["bit_snow", "bit_snow", "bit_flake"], burst: ["bit_flake", "bit_snow"], snow: true)
        case .carnival:
            return Look(title: tr("Carnival"), when: tr("Thursday to Tuesday before Ash Wednesday"), hat: "hat_jester",
                        falling: confetti, burst: confetti)
        case .valentine:
            return Look(title: tr("Valentine's Day"), when: tr("14 February"), hat: "hat_hearts", falling: ["bit_heart"], burst: ["bit_heart"])
        case .spring:
            return Look(title: tr("Spring"), when: tr("March to May"), hat: "hat_blossom", falling: ["bit_petal"], burst: ["bit_petal"])
        case .easter:
            return Look(title: tr("Easter"), when: tr("Palm Sunday to Easter Monday"), hat: "hat_bunny",
                        falling: ["bit_petal"], burst: ["bit_egg", "bit_petal"])
        case .summer:
            return Look(title: tr("Summer"), when: tr("June to August"), hat: "hat_straw", falling: [], burst: ["bit_ice"])
        case .coffeeDay:
            return Look(title: tr("International Coffee Day"), when: tr("1 October"), hat: "hat_crown",
                        falling: ["bit_bean"], burst: ["bit_bean", "bit_star"])
        case .autumn:
            return Look(title: tr("Autumn"), when: tr("September to November"), hat: "hat_leaf",
                        falling: ["bit_leaf_red", "bit_leaf_gold"], burst: ["bit_leaf_red", "bit_leaf_gold"])
        case .halloween:
            return Look(title: tr("Halloween"), when: tr("24–31 October"), hat: "hat_witch",
                        falling: ["bit_bat", "bit_leaf_gold"], burst: ["bit_bat"])
        }
    }

    /// Easter Sunday (Gregorian), as month 1–12 and day.
    static func easterSunday(_ year: Int) -> (month: Int, day: Int) {
        let a = year % 19, b = year / 100, c = year % 100
        let moon = b - b / 4 - (b - (b + 8) / 25 + 1) / 3
        let h = (19 * a + moon + 15) % 30
        let l = (32 + 2 * (b % 4) + 2 * (c / 4) - h - c % 4) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let n = h + l - 7 * m + 114
        return (n / 31, n % 31 + 1)
    }

    private static let calendar = Calendar(identifier: .gregorian)

    /// Days from Easter Sunday of the same year; negative before it.
    private static func fromEaster(_ date: Date) -> Int {
        let year = calendar.component(.year, from: date)
        let easter = easterSunday(year)
        guard let sunday = calendar.date(from: DateComponents(year: year, month: easter.month, day: easter.day)) else { return 999 }
        return calendar.dateComponents([.day], from: sunday, to: calendar.startOfDay(for: date)).day ?? 999
    }

    static func on(_ date: Date) -> Season {
        let parts = calendar.dateComponents([.month, .day], from: date)
        let month = parts.month ?? 1, day = parts.day ?? 1
        if (month == 12 && day == 31) || (month == 1 && day == 1) { return .newYear }
        if month == 12 && day <= 26 { return .christmas }
        if month == 2 && day == 14 { return .valentine }
        let easter = fromEaster(date)
        if (-52 ... -47).contains(easter) { return .carnival }
        if (-7 ... 1).contains(easter) { return .easter }
        if month == 10 && day == 1 { return .coffeeDay }
        if month == 10 && day >= 24 { return .halloween }
        switch month {
        case 12, 1, 2: return .winter
        case 3...5: return .spring
        case 6...8: return .summer
        default: return .autumn
        }
    }

    /// The wish that replaces "Good morning" on the feast itself. `date` nil: the look was picked by hand.
    func wish(on date: Date?) -> String? {
        let day = date.map { Self.calendar.component(.day, from: $0) }
        switch self {
        case .christmas: return day.map { $0 >= 24 } ?? true ? tr("Merry Christmas") : nil
        case .newYear: return tr(day == 31 ? "New Year's Eve" : "Happy New Year")
        case .carnival: return tr("Happy Carnival")
        case .valentine: return tr("Happy Valentine's")
        case .easter: return date.map { Self.fromEaster($0) >= 0 } ?? true ? tr("Happy Easter") : nil
        case .coffeeDay: return tr("Happy Coffee Day")
        case .halloween: return day.map { $0 == 31 } ?? true ? tr("Happy Halloween") : nil
        case .winter, .spring, .summer, .autumn: return nil
        }
    }
}
