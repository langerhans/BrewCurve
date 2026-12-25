import SwiftUI
import SwiftData

/// Pour-over and espresso statistics: activity, rating trend, brewing numbers, beans and recipes.
struct StatsView: View {
    @Query(sort: \Brew.date, order: .reverse) private var brews: [Brew]
    @AppStorage("stats.kind") private var kind = "pourOver"
    @AppStorage("stats.range") private var rangeDays = 90
    @AppStorage(SettingsKey.refractometer) private var refractometer = false

    private var espresso: Bool { kind == "espresso" }

    private var summary: BrewStats.Summary {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        let now = Date()
        let since = rangeDays > 0 ? now.addingTimeInterval(-Double(rangeDays) * 86_400) : nil
        // Only the brews that count: an entry for a shot reads both of its curves.
        let entries = brews
            .filter { brew in since.map { brew.date >= $0 } ?? true }
            .filter { $0.isEspresso == espresso }
            .map(\.statsEntry)
        return BrewStats.summary(entries, espresso: espresso, since: since, now: now, calendar: calendar)
    }

    var body: some View {
        let summary = summary
        ScrollView {
            VStack(spacing: 18) {
                filters
                headline(summary)
                section(tr("Activity"), "chart.bar.fill", 1) {
                    if summary.brews == 0 { empty } else { WeeklyBrewsChart(weeks: summary.weeks) }
                }
                section(tr("Rating"), "star.fill", 2) {
                    if summary.brews == 0 { empty } else { RatingTrendChart(weeks: summary.weeks, trend: summary.trend) }
                }
                section(tr(espresso ? "Shots" : "Brewing|stats"), espresso ? "cup.and.saucer.fill" : "drop.fill", 3) {
                    if summary.brews == 0 { empty } else if espresso { shots(summary) } else { pourOver(summary) }
                }
                if let averageCost = summary.averageCost {
                    section(tr("Cost"), "banknote.fill", 4) { cost(summary, average: averageCost) }
                }
                section(tr("Beans"), "leaf.fill", 4) { groups(summary.beans, showsBest: true) }
                section(tr("Recipes"), "book.closed.fill", 5) { groups(summary.recipes, showsBest: false) }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: Parts

    private var filters: some View {
        VStack(spacing: 10) {
            SegmentBar(options: [SegmentOption(value: "pourOver", title: tr("Pour-over"), symbol: "drop.fill", tint: Palette.sky),
                                 SegmentOption(value: "espresso", title: tr("Espresso"), symbol: "cup.and.saucer.fill", tint: Palette.mocha)],
                       selection: kind) { kind = $0 }
            Picker(tr("Range"), selection: $rangeDays) {
                Text(tr("30 days")).tag(30)
                Text(tr("90 days")).tag(90)
                Text(tr("All")).tag(0)
            }
        }
        .pickerStyle(.segmented)
    }

    private func headline(_ summary: BrewStats.Summary) -> some View {
        Card {
            HStack {
                StatView(value: "\(summary.brews)", label: tr(espresso ? "Shots" : "Brews"), symbol: "cup.and.saucer.fill")
                StatView(value: summary.averageRating.map(num1) ?? "–", label: tr("Avg rating"), symbol: "star.fill")
                StatView(value: summary.trend?.title ?? "–", label: tr("Trend"), symbol: summary.trend?.symbol)
            }
        }
    }

    private func pourOver(_ summary: BrewStats.Summary) -> some View {
        VStack(spacing: 10) {
            row(tr("Average time"), summary.averageTime.map { $0.mmss } ?? "–")
            row(tr("Against the recipe"), summary.averageTimeDelta.map(Self.signedSeconds) ?? "–")
            row(tr("Average ratio"), summary.averageRatio.map { "1:\(num1($0))" } ?? "–")
            if refractometer || summary.extractionCount > 0 {
                row(tr("Extraction"), summary.averageExtraction.map { "\(num1($0)) %" } ?? "–",
                    detail: summary.extractionCount > 0 ? tr("{n} with TDS", ["n": summary.extractionCount]) : tr("Log TDS to see it"))
            }
        }
    }

    private func cost(_ summary: BrewStats.Summary, average: Double) -> some View {
        VStack(spacing: 10) {
            row(tr("Coffee per cup"), BeanCost.text(average),
                detail: tr("{n} of {total} brews with a price", ["n": summary.costCount, "total": summary.brews]))
            row(tr("Coffee in total"), BeanCost.text(summary.totalCost))
        }
    }

    private func shots(_ summary: BrewStats.Summary) -> some View {
        VStack(spacing: 10) {
            row(tr("Shot time"), summary.averageTime.map { String(format: "%.0f s", $0) } ?? "–")
            row(tr("Ratio"), summary.averageRatio.map { "1:\(num1($0))" } ?? "–")
            row(tr("First drops"), summary.averageFirstDrops.map { String(format: "%.0f s", $0) } ?? "–",
                detail: tr("{n} of {total} shots", ["n": summary.firstDropsCount, "total": summary.brews]))
            row(tr("Peak pressure"), summary.averagePeakPressure.map { "\(num1($0)) bar" } ?? "–",
                detail: tr("{n} of {total} shots", ["n": summary.pressureCount, "total": summary.brews]))
            row(tr("Signs of channeling"), tr(summary.channelingShots == 1 ? "{n} shot" : "{n} shots", ["n": summary.channelingShots]),
                detail: tr("Sudden pressure drop or first drops under 3 s"))
            if !summary.points.isEmpty {
                Divider()
                ShotScatterChart(points: summary.points)
            }
        }
    }

    @ViewBuilder
    private func groups(_ groups: [BrewStats.Group], showsBest: Bool) -> some View {
        if groups.isEmpty {
            empty
        } else {
            let most = Double(groups.map(\.brews).max() ?? 1)
            VStack(spacing: 14) {
                ForEach(Array(groups.prefix(10).enumerated()), id: \.element.id) { index, group in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("\(index + 1)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Self.rankTint(index))
                                .frame(width: 24, height: 24)
                                .background(Self.rankTint(index).opacity(0.18), in: Circle())
                            Text(group.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Spacer()
                            if let rating = group.averageRating {
                                Image(systemName: "star.fill").font(.caption).foregroundStyle(Palette.honey)
                                Text(num1(rating)).font(.subheadline.weight(.semibold)).monospacedDigit()
                            }
                        }
                        ShareBar(share: Double(group.brews) / max(most, 1), tint: Self.rankTint(index))
                        Text(groupDetail(group, showsBest: showsBest))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
        }
    }

    private func groupDetail(_ group: BrewStats.Group, showsBest: Bool) -> String {
        var parts = [tr(group.brews == 1 ? "{n} brew" : "{n} brews", ["n": group.brews])]
        if showsBest {
            if let recipe = group.bestRecipe { parts.append(tr("best: {recipe}", ["recipe": recipe])) }
            if let grind = group.bestGrind { parts.append(tr("grind {grind}", ["grind": grind])) }
        }
        parts.append(tr("last {date}", ["date": group.lastBrewed.formatted(.dateTime.day().month().locale(Lang.locale))]))
        return parts.joined(separator: " · ")
    }

    private func section(_ title: String, _ symbol: String, _ index: Int, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: title, symbol: symbol)
            Card { content() }
        }
        .riseIn(index)
    }

    private static func rankTint(_ index: Int) -> Color {
        let tints = [Palette.honey, Palette.rose, Palette.lagoon, Palette.sky, Palette.plum, Palette.leaf]
        return tints[index % tints.count]
    }

    private func row(_ title: String, _ value: String, detail: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
    }

    private var empty: some View {
        Text(tr("No brews in this range yet."))
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "+12 s" / "−5 s" against the recipe's target time.
    static func signedSeconds(_ delta: Double) -> String {
        let seconds = Int(delta.rounded())
        if seconds == 0 { return tr("on time") }
        return seconds > 0 ? "+\(seconds) s" : "−\(-seconds) s"
    }
}

/// A bar that grows to its share of the longest one.
private struct ShareBar: View {
    let share: Double
    let tint: Color
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            Capsule()
                .fill(tint.gradient)
                .frame(width: shown || reduceMotion ? max(geo.size.width * min(share, 1), 6) : 6)
        }
        .frame(height: 6)
        .animation(.spring(response: 0.7, dampingFraction: 0.75), value: share)
        .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.7).delay(0.2)) { shown = true } }
        .accessibilityHidden(true)
    }
}
