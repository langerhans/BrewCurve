import AppIntents
import SwiftUI
import WidgetKit

// The Home and Lock Screen widgets. Their contents are in ActivityShared/WidgetViews.swift, their settings in
// WidgetIntents.swift. The kinds stay as they are: a changed one removes the widget from people's Home Screens.

struct SnapshotEntry<Options: WidgetConfigurationIntent>: TimelineEntry {
    let date: Date
    /// nil = the app hasn't shared anything yet (or the App Group is missing).
    let snapshot: WidgetSnapshot?
    let options: Options
}

struct SnapshotProvider<Options: WidgetConfigurationIntent>: AppIntentTimelineProvider {
    typealias Entry = SnapshotEntry<Options>
    typealias Intent = Options

    func placeholder(in context: Context) -> SnapshotEntry<Options> {
        Lang.refresh()
        return SnapshotEntry(date: Date(), snapshot: .placeholder, options: Options())
    }

    func snapshot(for configuration: Options, in context: Context) async -> SnapshotEntry<Options> {
        Lang.refresh()
        // The widget gallery shows examples until there is a first brew.
        let stored = SharedStore.load()
        let empty = context.isPreview && stored?.lastBrew == nil
        return SnapshotEntry(date: Date(), snapshot: empty ? .placeholder : stored, options: configuration)
    }

    func timeline(for configuration: Options, in context: Context) async -> Timeline<SnapshotEntry<Options>> {
        Lang.refresh()
        let snapshot = SharedStore.load()
        let entries = WidgetTimes.dates(from: Date()).map { SnapshotEntry(date: $0, snapshot: snapshot, options: configuration) }
        return Timeline(entries: entries, policy: .atEnd)
    }
}

private extension View {
    /// Home Screen widgets get a colored card, Lock Screen widgets none.
    func widgetCard(_ family: WidgetFamily, tint: Color, look: WidgetLook, tap: WidgetTap) -> some View {
        fontDesign(.rounded)
            .containerBackground(for: .widget) {
                switch family {
                case .systemSmall, .systemMedium, .systemLarge: WidgetSurface(tint: tint, plain: look == .plain)
                default: Color.clear
                }
            }
            .widgetURL(tap.link.url)
    }
}

// MARK: - Next brew

struct BrewCurveStatusWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "BrewLogStatus", intent: NextBrewIntent.self, provider: SnapshotProvider<NextBrewIntent>()) { entry in
            NextBrewEntryView(entry: entry)
        }
        .configurationDisplayName("Next brew")
        .description("The recipe that's set up, with grind and dose, and your beans, last cup or cups today. Tap to brew.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

private struct NextBrewEntryView: View {
    let entry: SnapshotEntry<NextBrewIntent>
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let view = NextBrewWidgetView(snapshot: entry.snapshot, date: entry.date, family: family,
                                      detail: entry.options.detail, look: entry.options.look)
        view.widgetCard(family, tint: view.tint, look: entry.options.look, tap: entry.options.tap)
    }
}

// MARK: - Last cup

struct BrewCurveCupWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "BrewLogLastCup", intent: CupIntent.self, provider: SnapshotProvider<CupIntent>()) { entry in
            CupEntryView(entry: entry)
        }
        .configurationDisplayName("Last cup")
        .description("The pour curve and rating of your latest cup, or of your best one to brew it again.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

private struct CupEntryView: View {
    let entry: SnapshotEntry<CupIntent>
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let view = CupWidgetView(snapshot: entry.snapshot, date: entry.date, family: family,
                                 choice: entry.options.cup, look: entry.options.look)
        view.widgetCard(family, tint: view.tint, look: entry.options.look, tap: entry.options.tap)
    }
}

// MARK: - Coffee stats

struct BrewCurveStatsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "BrewLogStats", intent: StatsIntent.self, provider: SnapshotProvider<StatsIntent>()) { entry in
            StatsEntryView(entry: entry)
        }
        .configurationDisplayName("Coffee stats")
        .description("Your week in beans or bars, with cups, streak or average rating as the big number.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

private struct StatsEntryView: View {
    let entry: SnapshotEntry<StatsIntent>
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let view = StatsWidgetView(snapshot: entry.snapshot, date: entry.date, family: family,
                                   number: entry.options.number, week: entry.options.week, look: entry.options.look)
        view.widgetCard(family, tint: view.tint, look: entry.options.look, tap: entry.options.tap)
    }
}

// MARK: - Beans left

struct BrewCurveBeansLeftWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "BrewLogBeansLeft", intent: BeansIntent.self, provider: SnapshotProvider<BeansIntent>()) { entry in
            BeansEntryView(entry: entry)
        }
        .configurationDisplayName("Beans left")
        .description("How many cups a bag still makes and whether it's in its prime. The medium size shows your shelf.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct BeansEntryView: View {
    let entry: SnapshotEntry<BeansIntent>
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let view = BeansWidgetView(snapshot: entry.snapshot, date: entry.date, family: family,
                                   beanID: entry.options.bean?.id, look: entry.options.look)
        view.widgetCard(family, tint: view.tint, look: entry.options.look, tap: entry.options.tap)
    }
}

// MARK: - Quick start

struct BrewCurveQuickWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "BrewLogQuick", intent: QuickIntent.self, provider: SnapshotProvider<QuickIntent>()) { entry in
            QuickEntryView(entry: entry)
        }
        .configurationDisplayName("Quick start")
        .description("Starts a brew, Quick weigh or whatever you choose. The medium size has three buttons.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

private struct QuickEntryView: View {
    let entry: SnapshotEntry<QuickIntent>
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let view = QuickWidgetView(snapshot: entry.snapshot, date: entry.date, family: family, first: entry.options.first,
                                   second: entry.options.second, third: entry.options.third, look: entry.options.look)
        view.widgetCard(family, tint: view.tint, look: entry.options.look, tap: entry.options.first)
    }
}
