import Foundation

/// How far a coffee is after roasting. Beans give off gas first and taste best from two weeks on. The same days and words
/// as web/src/domain/beanAge.ts and android/shared …/domain/BeanAge.kt.
enum BeanAge {
    static let restDays = 14
    /// Six weeks: from then on the aroma fades.
    static let primeDays = 42

    enum Phase { case resting, prime, old }

    static func phase(_ days: Int) -> Phase {
        if days < restDays { return .resting }
        return days <= primeDays ? .prime : .old
    }

    /// "Ready in 9 days" while the beans rest, then "16 d off roast".
    static func text(_ days: Int) -> String {
        guard phase(days) == .resting else { return tr("{n} d off roast", ["n": days]) }
        return days == restDays - 1 ? tr("Ready tomorrow") : tr("Ready in {n} days", ["n": restDays - days])
    }

    /// For a small label: "Ready in 9 d", then "16 d".
    static func short(_ days: Int) -> String {
        phase(days) == .resting ? tr("Ready in {n} d", ["n": restDays - days]) : count(days)
    }

    /// "16 d", for the smallest labels.
    static func count(_ days: Int) -> String { tr("{n} d", ["n": days]) }

    /// One line on where the beans stand. `ready` = the day they have rested for two weeks, written out.
    static func rest(_ days: Int, ready: String) -> String {
        switch phase(days) {
        case .resting: return tr("Best from {date}, two weeks after roasting", ["date": ready])
        case .prime: return tr("Rested and in its prime")
        case .old: return tr("Past its prime, drink it soon")
        }
    }

    /// Whole days on the calendar, so the count and the day the beans are ready agree at any hour.
    static func days(from roast: Date, to now: Date = Date(), calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: roast), to: calendar.startOfDay(for: now)).day ?? 0
    }
}
