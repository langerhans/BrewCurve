import Foundation

/// The journal's filter chips: Filter or Espresso, brews still to review, one bean, one recipe.
/// Kept apart from the view so it can be tested without SwiftData.
struct JournalFilter: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case all, filter, espresso
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: return tr("All")
            case .filter: return tr("Filter")
            case .espresso: return tr("Espresso")
            }
        }
    }

    var kind: Kind = .all
    var toReview = false
    /// A bean's display name ("Name · Roaster"); nil = any.
    var bean: String?
    var recipe: String?

    var isActive: Bool { kind != .all || toReview || bean != nil || recipe != nil }

    func matches(isEspresso: Bool, isReviewed: Bool, bean beanName: String?, recipe recipeName: String) -> Bool {
        switch kind {
        case .all: break
        case .filter: if isEspresso { return false }
        case .espresso: if !isEspresso { return false }
        }
        if toReview, isReviewed { return false }
        if let bean, bean != beanName { return false }
        if let recipe, recipe != recipeName { return false }
        return true
    }

    /// The distinct non-empty names, most frequent first (ties alphabetical), for the bean and recipe menus.
    static func options(_ names: [String?]) -> [String] {
        var counts: [String: Int] = [:]
        for case let name? in names where !name.isEmpty { counts[name, default: 0] += 1 }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }

    /// A bean in the Bean menu: its name, its roaster and the full name the filter matches on.
    struct BeanOption: Equatable {
        let name: String
        let roaster: String
        let display: String
    }

    /// The beans for the Bean menu, grouped by roaster (alphabetical, beans without a roaster last), each group's
    /// beans by name; every bean once.
    static func beansByRoaster(_ beans: [BeanOption]) -> [(roaster: String, beans: [BeanOption])] {
        var seen = Set<String>()
        let unique = beans.filter { !$0.display.isEmpty && seen.insert($0.display).inserted }
        let groups = Dictionary(grouping: unique, by: \.roaster)
        return groups.keys
            .sorted { a, b in
                if a.isEmpty != b.isEmpty { return !a.isEmpty }
                return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
            }
            .map { key in
                (key, groups[key, default: []].sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })
            }
    }
}

/// The journal by time: Today, Yesterday, This week, then month by month.
enum JournalSections {
    struct Group<Item>: Identifiable {
        let title: String
        var items: [Item]
        var id: String { title }
    }

    /// Expects the items newest first and keeps their order.
    static func group<Item>(_ items: [Item], date: (Item) -> Date, now: Date = Date(),
                            calendar: Calendar = .current) -> [Group<Item>] {
        var groups: [Group<Item>] = []
        for item in items {
            let title = title(date(item), now: now, calendar: calendar)
            if let index = groups.firstIndex(where: { $0.title == title }) {
                groups[index].items.append(item)
            } else {
                groups.append(Group(title: title, items: [item]))
            }
        }
        return groups
    }

    static func title(_ date: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if days <= 0 { return tr("Today") }
        if days == 1 { return tr("Yesterday") }
        if days < 7 { return tr("Last 7 days") }
        let thisYear = calendar.isDate(date, equalTo: now, toGranularity: .year)
        return formatter(thisYear ? "MMMM" : "MMMM yyyy", calendar: calendar).string(from: date)
    }

    private static let formatters = NSCache<NSString, DateFormatter>()

    /// Kept: making one for every brew took most of the time the journal needs to show.
    private static func formatter(_ format: String, calendar: Calendar) -> DateFormatter {
        let key = "\(format)|\(Lang.locale.identifier)|\(calendar.identifier)|\(calendar.timeZone.identifier)" as NSString
        if let known = formatters.object(forKey: key) { return known }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Lang.locale
        formatter.dateFormat = format
        formatters.setObject(formatter, forKey: key)
        return formatter
    }
}

/// Cups per day over the last seven days, oldest first, today last.
enum LastWeek {
    struct Day: Equatable {
        let date: Date
        let cups: Int
    }

    static func days(_ dates: [Date], now: Date = Date(), calendar: Calendar = .current) -> [Day] {
        let today = calendar.startOfDay(for: now)
        return (0..<7).reversed().compactMap { back in
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { return nil }
            return Day(date: day, cups: dates.filter { calendar.isDate($0, inSameDayAs: day) }.count)
        }
    }
}
