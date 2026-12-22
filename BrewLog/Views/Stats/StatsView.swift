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
        return BrewStats.summary(brews.map(\.statsEntry), espresso: espresso, since: since, now: now, calendar: calendar)
    }

    var body: some View {
        let summary = summary
        ScrollView {
            VStack(spacing: 18) {
                filters
                headline(summary)
                section("Activity", "chart.bar.fill", 1) {
                    if summary.brews == 0 { empty } else { WeeklyBrewsChart(weeks: summary.weeks) }
                }
                section("Rating", "star.fill", 2) {
                    if summary.brews == 0 { empty } else { RatingTrendChart(weeks: summary.weeks, trend: summary.trend) }
                }
                section(espresso ? "Shots" : "Brewing", espresso ? "cup.and.saucer.fill" : "drop.fill", 3) {
                    if summary.brews == 0 { empty } else if espresso { shots(summary) } else { pourOver(summary) }
                }
                section("Beans", "leaf.fill", 4) { groups(summary.beans, showsBest: true) }
                section("Recipes", "book.closed.fill", 5) { groups(summary.recipes, showsBest: false) }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: Parts

    private var filters: some View {
        VStack(spacing: 10) {
            SegmentBar(options: [SegmentOption(value: "pourOver", title: "Pour-over", symbol: "drop.fill", tint: Palette.sky),
                                 SegmentOption(value: "espresso", title: "Espresso", symbol: "cup.and.saucer.fill", tint: Palette.mocha)],
                       selection: kind) { kind = $0 }
            Picker("Range", selection: $rangeDays) {
                Text("30 days").tag(30)
                Text("90 days").tag(90)
                Text("All").tag(0)
            }
        }
        .pickerStyle(.segmented)
    }

    private func headline(_ summary: BrewStats.Summary) -> some View {
        Card {
            HStack {
                StatView(value: "\(summary.brews)", label: espresso ? "Shots" : "Brews", symbol: "cup.and.saucer.fill")
                StatView(value: summary.averageRating.map { String(format: "%.1f", $0) } ?? "–", label: "Avg rating", symbol: "star.fill")
                StatView(value: summary.trend?.title ?? "–", label: "Trend", symbol: summary.trend?.symbol)
            }
        }
    }

    private func pourOver(_ summary: BrewStats.Summary) -> some View {
        VStack(spacing: 10) {
            row("Average time", summary.averageTime.map { $0.mmss } ?? "–")
            row("Against the recipe", summary.averageTimeDelta.map(Self.signedSeconds) ?? "–")
            row("Average ratio", summary.averageRatio.map { String(format: "1:%.1f", $0) } ?? "–")
            if refractometer || summary.extractionCount > 0 {
                row("Extraction", summary.averageExtraction.map { String(format: "%.1f %%", $0) } ?? "–",
                    detail: summary.extractionCount > 0 ? "\(summary.extractionCount) with TDS" : "Log TDS to see it")
            }
        }
    }

    private func shots(_ summary: BrewStats.Summary) -> some View {
        VStack(spacing: 10) {
            row("Shot time", summary.averageTime.map { String(format: "%.0f s", $0) } ?? "–")
            row("Ratio", summary.averageRatio.map { String(format: "1:%.1f", $0) } ?? "–")
            row("First drops", summary.averageFirstDrops.map { String(format: "%.0f s", $0) } ?? "–",
                detail: "\(summary.firstDropsCount) of \(summary.brews) shots")
            row("Peak pressure", summary.averagePeakPressure.map { String(format: "%.1f bar", $0) } ?? "–",
                detail: "\(summary.pressureCount) of \(summary.brews) shots")
            row("Signs of channeling", "\(summary.channelingShots) shot\(summary.channelingShots == 1 ? "" : "s")",
                detail: "Sudden pressure drop or first drops under 3 s")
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
                                Text(String(format: "%.1f", rating)).font(.subheadline.weight(.semibold)).monospacedDigit()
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
        var parts = ["\(group.brews) brew\(group.brews == 1 ? "" : "s")"]
        if showsBest {
            if let recipe = group.bestRecipe { parts.append("best: \(recipe)") }
            if let grind = group.bestGrind { parts.append("grind \(grind)") }
        }
        parts.append("last \(group.lastBrewed.formatted(.dateTime.day().month()))")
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
        Text("No brews in this range yet.")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "+12 s" / "−5 s" against the recipe's target time.
    static func signedSeconds(_ delta: Double) -> String {
        let seconds = Int(delta.rounded())
        if seconds == 0 { return "on time" }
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
