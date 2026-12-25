import SwiftUI
import Charts

/// The best setting of one grinder so far and a dot for every setting tried: the higher, the better it tasted.
struct BestGrindView: View {
    let result: BestGrind.Result

    var body: some View {
        let best = result.spec.format(result.best.grind)
        VStack(alignment: .leading, spacing: 2) {
            Text([result.grinderName, result.espresso ? tr("Espresso") : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(best).font(.title3.bold()).monospacedDigit()
            Text(tr(result.best.cups == 1 ? "{stars} ★ from {n} cup" : "{stars} ★ on average from {n} cups",
                    ["stars": StarScore.text(StarScore.snapped(result.best.score)), "n": result.best.cups]))
                .font(.caption)
                .foregroundStyle(.secondary)
            chart
                .padding(.top, 10)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(tr("Rating by grind, best at {grind}", ["grind": best]))
            HStack {
                Text(result.spec.finerIsLower ? tr("Finer") : tr("Coarser"))
                Spacer()
                Text(result.spec.finerIsLower ? tr("Coarser") : tr("Finer"))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    private var chart: some View {
        let low = result.settings.first?.grind ?? 0
        let high = result.settings.last?.grind ?? 1
        let margin = (high - low) * 0.08
        return Chart(result.settings, id: \.grind) { setting in
            PointMark(x: .value(tr("Grind"), setting.grind), y: .value(tr("Rating"), setting.score))
                .symbolSize(CGFloat(60 + 40 * min(setting.cups, 4)))
                .foregroundStyle(Color.accentColor.opacity(setting == result.best ? 1 : 0.35))
        }
        .chartXScale(domain: (low - margin)...(high + margin))
        .chartYScale(domain: 0...5.4)
        .chartXAxis {
            AxisMarks(values: Array(Set([low, result.best.grind, high])).sorted()) { value in
                AxisValueLabel {
                    if let grind = value.as(Double.self) { Text(result.spec.number(grind)) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [1, 3, 5]) { _ in
                AxisGridLine().foregroundStyle(.quaternary)
                AxisValueLabel()
            }
        }
        .frame(height: 120)
    }
}
