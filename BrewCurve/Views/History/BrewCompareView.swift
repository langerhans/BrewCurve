import SwiftUI
import SwiftData

/// Two brews side by side: both curves in one chart and what was different.
struct BrewCompareView: View {
    let brew: Brew

    /// How many brews the picker offers; the same beans come first.
    private static let menuSize = 30

    @Query(sort: \Brew.date, order: .reverse) private var allBrews: [Brew]
    @State private var choices: [Brew] = []
    @State private var other: Brew?
    @State private var samples: [WeightSample] = []
    @State private var otherCurve: [WeightSample] = []

    var body: some View {
        ScrollView {
            if let other, other.modelContext != nil, brew.modelContext != nil {
                VStack(spacing: 18) {
                    HStack(alignment: .top, spacing: 12) {
                        head(brew, title: tr("This brew"), color: .accentColor, picks: false)
                        picker(other)
                    }
                    if !samples.isEmpty || !otherCurve.isEmpty {
                        section(tr("Pour curve"), "chart.xyaxis.line") {
                            BrewChart(samples: samples, height: 230, reference: otherCurve, referenceTitle: tr("Other brew"))
                        }
                    }
                    section(tr("What was different"), "arrow.left.arrow.right") { table(other) }
                    if !brew.notes.isEmpty || !other.notes.isEmpty {
                        section(tr("Notes"), "square.and.pencil") {
                            columns(brew.notes, other.notes).font(.subheadline)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 30)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(tr("Compare brews"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
    }

    private func load() {
        guard other == nil else { return }
        samples = brew.samples
        let cup = brew.comparisonKey
        let cups = allBrews.map(\.comparisonKey)
        let byID = Dictionary(allBrews.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        choices = BrewComparison.candidates(cup, in: cups).prefix(Self.menuSize).compactMap { byID[$0.id] }
        if let partner = BrewComparison.partner(cup, in: cups).flatMap({ byID[$0.id] }) { show(partner) }
    }

    private func show(_ choice: Brew) {
        other = choice
        otherCurve = BestCup.curve(WeightCleanup.despiked(choice.samples), from: 1, to: 1)
    }

    // MARK: Parts

    private func picker(_ other: Brew) -> some View {
        Menu {
            ForEach(choices) { choice in
                Button {
                    show(choice)
                    Haptics.tap()
                } label: {
                    if choice.id == other.id {
                        Label(menuTitle(choice), systemImage: "checkmark")
                    } else {
                        Text(menuTitle(choice))
                    }
                    Text([choice.bean?.name, choice.recipeName].compactMap { $0 }.joined(separator: " · "))
                }
            }
        } label: {
            head(other, title: tr("Other brew"), color: .green, picks: true)
        }
        .buttonStyle(.plain)
        .accessibilityHint(tr("Choose another brew"))
        .accessibilityIdentifier("compare.other")
    }

    private func menuTitle(_ brew: Brew) -> String {
        day(brew) + (brew.score > 0 ? " · \(StarScore.text(brew.score)) ★" : "")
    }

    private func day(_ brew: Brew) -> String {
        brew.date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Lang.locale))
    }

    /// Which color a brew has in the chart, when it was and what it was.
    private func head(_ brew: Brew, title: String, color: Color, picks: Bool) -> some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Circle().fill(color).frame(width: 10, height: 10)
                    Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if picks {
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Text(day(brew)).font(.headline)
                Text(brew.bean?.name ?? brew.recipeName).font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
    }

    /// What is the same steps back, so the differences stand out.
    private func table(_ other: Brew) -> some View {
        let rows = BrewComparison.rows(brew.comparisonCup, other.comparisonCup)
        return VStack(alignment: .leading, spacing: 9) {
            ForEach(rows) { row in
                if row.id != rows.first?.id { Divider() }
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title).font(.caption).foregroundStyle(.secondary)
                    columns(row.left, row.right)
                        .font(.subheadline.weight(row.differs ? .bold : .regular))
                        .foregroundStyle(row.differs ? Color.primary : Color.secondary)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func columns(_ left: String, _ right: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(Array([left, right].enumerated()), id: \.offset) { _, text in
                Text(text.isEmpty ? "–" : text).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func section(_ title: String, _ symbol: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: title, symbol: symbol)
            Card { content() }
        }
    }
}
