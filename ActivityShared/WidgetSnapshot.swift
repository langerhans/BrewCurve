import Foundation
import UIKit

/// What the Home and Lock Screen widgets show. The app writes it to the shared App Group, the widgets read it.
/// Compiled into both the app and the BrewCurveWidgets extension.
struct WidgetSnapshot: Codable, Equatable {
    struct LastBrew: Codable, Equatable {
        var recipeName: String
        var date: Date
        var rating: Double
        /// e.g. "24 clicks", empty without a grind.
        var grind: String
        var ratio: Double
        // Added in 3.1, so optional: an older snapshot has none of these.
        /// `BrewMethod` raw value.
        var method: String? = nil
        var dose: Double? = nil
        /// What the scale read at the end, in grams.
        var water: Double? = nil
        /// Seconds.
        var time: Double? = nil
        var beanName: String? = nil
        /// The weight curve in 0…1, at most about 40 points.
        var curve: [CGPoint]? = nil

        var shape: BrewerShape { method.flatMap(BrewerShape.init(rawValue:)) ?? .v60 }
    }

    struct BeanInfo: Codable, Equatable {
        var name: String
        var roaster: String
        var roastDate: Date?
        var remaining: Double
        var bagWeight: Double
        /// Dose of this bean's last brew, for "cups left".
        var lastDose: Double? = nil
        var id: String? = nil
        /// `ProcessMethod` raw value.
        var process: String? = nil
        /// The bean's color for its roast, 0xRRGGBB.
        var roastColor: UInt32? = nil
        /// File name of its photo in the App Group (see `SharedStore.photo`).
        var photo: String? = nil
        var isFrozen: Bool? = nil

        /// About how many more cups the bag makes at the last dose.
        var cupsLeft: Int? {
            guard let lastDose, lastDose > 0 else { return nil }
            return Int((max(remaining, 0) / lastDose).rounded(.down))
        }

        enum Freshness: Equatable {
            case resting, peak, pastPeak
            var title: String {
                switch self {
                case .resting: return tr("Resting")
                case .peak: return tr("In its prime")
                case .pastPeak: return tr("Past its peak")
                }
            }
        }

        /// Resting for two weeks, best until six weeks after roasting.
        func freshness(now: Date = Date(), calendar: Calendar = .current) -> Freshness? {
            guard let days = daysOffRoast(now: now, calendar: calendar) else { return nil }
            switch BeanAge.phase(days) {
            case .resting: return .resting
            case .prime: return .peak
            case .old: return .pastPeak
            }
        }

        func daysOffRoast(now: Date = Date(), calendar: Calendar = .current) -> Int? {
            roastDate.map { BeanAge.days(from: $0, to: now, calendar: calendar) }
        }

        /// 0…1 of the bag left.
        var fraction: Double { bagWeight > 0 ? min(max(remaining / bagWeight, 0), 1) : 0 }
    }

    /// What to brew the shown beans with next: the recipe and grind of their last brew (the suggested grind when
    /// the review gave one).
    struct NextBrew: Codable, Equatable {
        var recipeName: String
        /// e.g. "23 clicks", empty without a grind.
        var grind: String
    }

    /// Brewing activity for the stats widget.
    struct Stats: Codable, Equatable {
        var brewsToday: Int
        /// Brews per day for the last 7 days, oldest first, today last.
        var perDay: [Int]
        /// Average rating of the rated brews of the last 7 days.
        var averageRating: Double?
        var lastRating: Double
        /// Days in a row with at least one brew, up to today (or up to yesterday while today has none yet).
        var streak: Int

        var weekTotal: Int { perDay.reduce(0, +) }

        static func compute(_ brews: [(date: Date, rating: Double)], now: Date = Date(), calendar: Calendar = .current) -> Stats {
            let today = calendar.startOfDay(for: now)
            var counts: [Date: Int] = [:]
            for brew in brews { counts[calendar.startOfDay(for: brew.date), default: 0] += 1 }
            func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: -offset, to: today) ?? today }
            let perDay = (0..<7).reversed().map { counts[day($0)] ?? 0 }
            let weekStart = day(6)
            let rated = brews.filter { $0.date >= weekStart && $0.rating > 0 }.map(\.rating)
            var streak = 0
            var offset = counts[today] == nil ? 1 : 0
            while streak < 365, counts[day(offset)] != nil {
                streak += 1
                offset += 1
            }
            return Stats(brewsToday: counts[today] ?? 0, perDay: perDay,
                         averageRating: rated.isEmpty ? nil : rated.reduce(0, +) / Double(rated.count),
                         lastRating: brews.max(by: { $0.date < $1.date })?.rating ?? 0, streak: streak)
        }
    }

    /// What a tap on "Brew" starts: the recipe and dose set up on the Brew tab.
    struct Setup: Codable, Equatable {
        var recipeName: String
        var dose: Double
        var method: String? = nil
        var water: Double? = nil
        var temperature: Double? = nil

        var shape: BrewerShape { method.flatMap(BrewerShape.init(rawValue:)) ?? .v60 }
    }

    /// The accent color chosen in the app, 0xRRGGBB.
    struct Accent: Codable, Equatable {
        var light: UInt32
        var dark: UInt32
    }

    var lastBrew: LastBrew?
    var bean: BeanInfo?
    var next: NextBrew?
    var brewsThisWeek: Int = 0
    /// Date and rating of the recent brews (newest first, at most 400), so the widget counts days at render time.
    var activity: [Activity]? = nil
    var setup: Setup? = nil
    /// The best rated brew of the last months.
    var best: LastBrew? = nil
    /// The open bags, the one on the Brew tab first.
    var shelf: [BeanInfo]? = nil
    var accent: Accent? = nil
    /// The language of the app: the widgets are drawn again when another one is picked.
    var language: String? = nil

    struct Activity: Codable, Equatable {
        var date: Date
        var rating: Double
    }

    /// Stats as of `now` (nil when the app hasn't shared any activity yet).
    func stats(now: Date = Date(), calendar: Calendar = .current) -> Stats? {
        activity.map { Stats.compute($0.map { (date: $0.date, rating: $0.rating) }, now: now, calendar: calendar) }
    }
    var updated: Date = Date()

    /// "Just now", "25 min ago", "3 h ago", "Yesterday", "4 days ago".
    static func ago(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return tr("Just now") }
        if seconds < 3600 { return tr("{n} min ago", ["n": Int(seconds / 60)]) }
        if seconds < 86_400 { return tr("{n} h ago", ["n": Int(seconds / 3600)]) }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 1
        if days <= 1 { return tr("Yesterday") }
        return days < 14 ? tr("{n} days ago", ["n": days]) : tr("{n} weeks ago", ["n": days / 7])
    }

    /// The grind for the recipe that's set up, when the bean was last brewed with it.
    var setupGrind: String? {
        guard let next, !next.grind.isEmpty, setup == nil || setup?.recipeName == next.recipeName else { return nil }
        return next.grind
    }

    static var placeholder: WidgetSnapshot { WidgetSnapshot(
        lastBrew: LastBrew(recipeName: "Ultimate V60", date: Date().addingTimeInterval(-3 * 3600), rating: 4,
                           grind: tr("{n} clicks", ["n": 24]), ratio: 16.7, method: "v60", dose: 15, water: 250, time: 182,
                           beanName: "Ethiopia Guji", curve: sampleCurve),
        bean: sampleShelf[0],
        next: NextBrew(recipeName: "Ultimate V60", grind: tr("{n} clicks", ["n": 23])),
        brewsThisWeek: 5,
        activity: [0, 0.01, 1, 2, 2.01, 4, 6].map { Activity(date: Date().addingTimeInterval(-$0 * 86_400), rating: 4) },
        setup: Setup(recipeName: "Ultimate V60", dose: 15, method: "v60", water: 250, temperature: 94),
        best: LastBrew(recipeName: "Coffee Chronicler Switch", date: Date().addingTimeInterval(-6 * 86_400), rating: 5,
                       grind: tr("{n} clicks", ["n": 26]), ratio: 16, method: "switch", dose: 20, water: 320, time: 205,
                       beanName: "Honey Cake", curve: sampleCurve),
        shelf: sampleShelf) }

    private static let sampleShelf = [
        BeanInfo(name: "Ethiopia Guji", roaster: "Roaster", roastDate: Date().addingTimeInterval(-9 * 86_400),
                 remaining: 160, bagWeight: 250, lastDose: 15, id: "sample-1", process: "natural", roastColor: 0xDBAB66),
        BeanInfo(name: "Honey Cake", roaster: "Roaster", roastDate: Date().addingTimeInterval(-16 * 86_400),
                 remaining: 40, bagWeight: 250, lastDose: 18, id: "sample-2", process: "honey", roastColor: 0xC2874A),
        BeanInfo(name: "El Diviso", roaster: "Roaster", roastDate: Date().addingTimeInterval(-3 * 86_400),
                 remaining: 240, bagWeight: 250, lastDose: 15, id: "sample-3", process: "anaerobic", roastColor: 0xA36B38),
    ]

    private static let sampleCurve: [CGPoint] = [
        CGPoint(x: 0, y: 0), CGPoint(x: 0.07, y: 0.2), CGPoint(x: 0.25, y: 0.2), CGPoint(x: 0.35, y: 0.46),
        CGPoint(x: 0.45, y: 0.46), CGPoint(x: 0.6, y: 0.74), CGPoint(x: 0.68, y: 0.74), CGPoint(x: 0.82, y: 1), CGPoint(x: 1, y: 1),
    ]
}

/// When a widget is drawn again without the app: the texts say how long ago the last cup was.
enum WidgetTimes {
    /// Every 10 minutes for an hour, then hourly for a day, plus just after midnight (days off roast, cups today).
    static func dates(from now: Date, calendar: Calendar = .current) -> [Date] {
        var dates = (0...6).map { now.addingTimeInterval(Double($0) * 600) } + (2...24).map { now.addingTimeInterval(Double($0) * 3600) }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) {
            dates.append(tomorrow.addingTimeInterval(5))
        }
        return dates.sorted()
    }
}

/// The App Group both the app and the widgets can read.
///
/// SideStore / AltStore register the group under the signer's team and rewrite the `ALTAppGroups` Info.plist key to
/// the real identifier, so it is read from there first. Without the entitlement (e.g. an unsigned build) the widgets
/// show a hint instead of data.
enum SharedStore {
    static let snapshotKey = "widget.snapshot"

    static var groupIdentifier: String? {
        let info = Bundle.main.infoDictionary
        if let groups = info?["ALTAppGroups"] as? [String], let first = groups.first(where: { !$0.isEmpty && !$0.contains("$(") }) {
            return first
        }
        if let group = info?["BrewCurveAppGroup"] as? String, !group.isEmpty, !group.contains("$(") { return group }
        return nil
    }

    static var defaults: UserDefaults? { groupIdentifier.flatMap(UserDefaults.init(suiteName:)) }

    static func save(_ snapshot: WidgetSnapshot) {
        guard let defaults, let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: snapshotKey)
    }

    /// Small copies of the bean photos for the widgets.
    static var photoFolder: URL? {
        groupIdentifier
            .flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }?
            .appendingPathComponent("widget-photos", isDirectory: true)
    }

    static func photo(_ name: String) -> UIImage? {
        photoFolder.flatMap { UIImage(contentsOfFile: $0.appendingPathComponent(name).path) }
    }

    static func load() -> WidgetSnapshot? {
        guard let data = defaults?.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }
}

/// Links the widgets open (URL scheme `brewlog://`).
enum AppLink: String {
    /// `start` opens the Brew tab and starts the brew right away with what's set up there.
    /// `resume` only brings BrewCurve back (the Shortcuts app returns there after switching the machine's plug).
    case brew, start, weigh, journal, beans, resume

    var url: URL { URL(string: "brewlog://\(rawValue)")! }

    init?(url: URL) {
        guard url.scheme == "brewlog", let host = url.host, let link = AppLink(rawValue: host) else { return nil }
        self = link
    }
}
