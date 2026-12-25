import SwiftUI
import Charts

private struct ChartPoint: Identifiable {
    let id: Int
    let t: Double
    let value: Double
}

/// Precomputed series and axis scaling for `BrewChart`.
///
/// Swift Charts has a single y-scale, so flow (g/s) is scaled onto the weight axis by `factor`,
/// and the trailing axis is labelled with the real flow values.
private struct BrewChartModel {
    let weight: [ChartPoint]
    /// Flow already scaled onto the weight axis.
    let flow: [ChartPoint]
    let target: [ChartPoint]
    /// The best cup's weight curve.
    let reference: [ChartPoint]
    let stepTimes: [Double]
    let maxT: Double
    let maxW: Double
    let maxFlow: Double
    /// Flow axis tick values in g/s (unscaled).
    let flowTicks: [Double]
    let factor: Double

    init(samples: [WeightSample], recipe: Recipe?, currentTime: Double?, reference: [WeightSample]) {
        // Lone spikes (a bump on the scale) are taken out, and the flow is smoothed, so the curve shows the pour.
        let flows = WeightCleanup.smoothedFlows(samples)
        let cleaned = WeightCleanup.despiked(samples)
        let lastT = cleaned.last?.t ?? 0
        let maxT = max((recipe?.targetTime ?? 0) + 15, lastT + 5, (reference.last?.t ?? 0) + 5, currentTime ?? 0, 30)
        let maxW = max((recipe?.water ?? 0) * 1.08, (cleaned.map(\.w).max() ?? 0) * 1.05,
                       (reference.map(\.w).max() ?? 0) * 1.05, 10)

        // Flow axis: room for the recipe's range, scaled to the 98th percentile so one bump doesn't squash the graph.
        let sortedFlows = flows.sorted()
        let typicalPeak = sortedFlows.isEmpty ? 0 : sortedFlows[min(sortedFlows.count - 1, Int(Double(sortedFlows.count) * 0.98))]
        let rawMax = min(max(max(recipe?.flowMax ?? 8, 4) * 1.3, typicalPeak * 1.1), 30)
        let step = Self.niceStep(rawMax / 3)
        let maxFlow = max((rawMax / step).rounded(.up) * step, step)
        let factor = maxW / maxFlow

        // Downsample for drawing (≤ ~400 points), keeping the last sample.
        var weightPoints: [ChartPoint] = []
        var flowPoints: [ChartPoint] = []
        let stride = max(cleaned.count / 400, 1)
        var indices = Array(Swift.stride(from: 0, to: cleaned.count, by: stride))
        if let last = cleaned.indices.last, indices.last != last { indices.append(last) }
        for index in indices {
            let sample = cleaned[index]
            weightPoints.append(ChartPoint(id: index, t: sample.t, value: max(sample.w, 0)))
            flowPoints.append(ChartPoint(id: index, t: sample.t, value: min(max(flows[index], 0), maxFlow) * factor))
        }

        self.weight = weightPoints
        self.flow = flowPoints
        self.target = recipe?.targetCurve().enumerated().map {
            ChartPoint(id: $0.offset, t: $0.element.time, value: $0.element.weight)
        } ?? []
        self.reference = reference.enumerated().map { ChartPoint(id: $0.offset, t: $0.element.t, value: $0.element.w) }
        self.stepTimes = recipe?.steps.map(\.time) ?? []
        self.maxT = maxT
        self.maxW = maxW
        self.maxFlow = maxFlow
        self.flowTicks = Swift.stride(from: 0.0, through: maxFlow + 0.001, by: step).map { $0 }
        self.factor = factor
    }

    static func niceStep(_ raw: Double) -> Double {
        for candidate in [1.0, 2, 2.5, 5, 10, 20] where candidate >= raw { return candidate }
        return 20
    }
}

/// Weight (left axis) and flow rate in g/s (right axis) on one chart, with the recipe's ideal curve and step markers.
/// Tap "Flow" in the legend to show or hide the flow overlay (remembered app-wide).
struct BrewChart: View {
    let samples: [WeightSample]
    var recipe: Recipe? = nil
    var currentTime: Double? = nil
    var height: CGFloat = 200
    /// Shade the recipe's healthy pour-rate range on the flow axis.
    var showFlowRange = false
    /// An earlier brew to compare with (`BestCup`), as a green line.
    var reference: [WeightSample] = []
    /// What the green line is called in the legend; nil = "Best cup".
    var referenceTitle: String?

    @AppStorage(SettingsKey.chartShowsFlow) private var flowVisible = true

    private static var flowColor: Color { AccentChoice.flowColor }

    var body: some View {
        let model = BrewChartModel(samples: samples, recipe: recipe, currentTime: currentTime, reference: reference)
        VStack(alignment: .leading, spacing: 8) {
            chart(model)
            legend
        }
    }

    private func chart(_ m: BrewChartModel) -> some View {
        // What VoiceOver calls the values.
        let time = tr("Time"), weight = tr("Weight"), flow = tr("Flow")
        return Chart {
            ForEach(Array(m.stepTimes.enumerated()), id: \.offset) { _, start in
                RuleMark(x: .value(tr("Step"), start))
                    .foregroundStyle(Color.secondary.opacity(0.15))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }

            if flowVisible && showFlowRange, let recipe {
                RectangleMark(xStart: .value(tr("Start"), 0.0), xEnd: .value(tr("End"), m.maxT),
                              yStart: .value(tr("Flow min"), min(recipe.flowMin, m.maxFlow) * m.factor),
                              yEnd: .value(tr("Flow max"), min(recipe.flowMax, m.maxFlow) * m.factor))
                    .foregroundStyle(Self.flowColor.opacity(0.08))
            }

            if flowVisible {
                ForEach(m.flow) { point in
                    AreaMark(x: .value(time, point.t), y: .value(flow, point.value),
                             series: .value("Series", "Flow area"), stacking: .unstacked)
                        .foregroundStyle(Self.flowColor.opacity(0.16))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value(time, point.t), y: .value(flow, point.value),
                             series: .value("Series", "Flow"))
                        .foregroundStyle(Self.flowColor)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .interpolationMethod(.monotone)
                }
            }

            ForEach(m.target) { point in
                LineMark(x: .value(time, point.t), y: .value(weight, point.value),
                         series: .value("Series", "Recipe"))
                    .foregroundStyle(Color.secondary.opacity(0.55))
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))
            }

            ForEach(m.reference) { point in
                LineMark(x: .value(time, point.t), y: .value(weight, point.value),
                         series: .value("Series", "Best cup"))
                    .foregroundStyle(Color.green.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            }

            ForEach(m.weight) { point in
                AreaMark(x: .value(time, point.t), y: .value(weight, point.value),
                         series: .value("Series", "Weight area"), stacking: .unstacked)
                    .foregroundStyle(LinearGradient(colors: [Color.accentColor.opacity(flowVisible ? 0.14 : 0.25),
                                                             Color.accentColor.opacity(0.02)],
                                                    startPoint: .top, endPoint: .bottom))
                LineMark(x: .value(time, point.t), y: .value(weight, point.value),
                         series: .value("Series", "Weight"))
                    .foregroundStyle(Color.accentColor)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
            }

            if let currentTime {
                RuleMark(x: .value(tr("Now"), currentTime))
                    .foregroundStyle(Color.accentColor.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [2, 3]))
            }
        }
        .chartXScale(domain: 0...m.maxT)
        .chartYScale(domain: 0...m.maxW)
        .chartXAxis {
            AxisMarks(values: .stride(by: m.maxT > 300 ? 60 : 30)) { value in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                AxisValueLabel {
                    if let seconds = value.as(Double.self) { Text(seconds.mmss) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                AxisValueLabel {
                    if let grams = value.as(Double.self) { Text("\(Int(grams))") }
                }
            }
            AxisMarks(position: .trailing, values: flowVisible ? m.flowTicks.map { $0 * m.factor } : []) { value in
                AxisValueLabel {
                    if let scaled = value.as(Double.self) {
                        Text(Self.flowLabel(scaled / m.factor)).foregroundStyle(Self.flowColor)
                    }
                }
            }
        }
        .frame(height: height)
        .accessibilityLabel(tr("Pour curve: weight and flow over time"))
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            legendRow
            if flowVisible && showFlowRange, let recipe {
                Text(tr("Shaded band: the recipe's target pour rate ({from}–{to} g/s)",
                        ["from": Self.flowLabel(recipe.flowMin), "to": Self.flowLabel(recipe.flowMax)]))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var legendRow: some View {
        HStack(spacing: 14) {
            legendItem(tr("Weight g")) {
                Capsule().fill(Color.accentColor).frame(width: 14, height: 3)
            }
            if recipe != nil {
                legendItem(tr("Recipe")) {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 1.5))
                        path.addLine(to: CGPoint(x: 14, y: 1.5))
                    }
                    .stroke(Color.secondary.opacity(0.7), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    .frame(width: 14, height: 3)
                }
            }
            if !reference.isEmpty {
                legendItem(referenceTitle ?? tr("Best cup")) {
                    Capsule().fill(Color.green.opacity(0.8)).frame(width: 14, height: 3)
                }
            }
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { flowVisible.toggle() }
                Haptics.tap()
            } label: {
                legendItem(tr("Flow g/s")) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Self.flowColor.opacity(flowVisible ? 0.5 : 0.15))
                        .overlay(RoundedRectangle(cornerRadius: 2).stroke(Self.flowColor, lineWidth: 1))
                        .frame(width: 14, height: 8)
                }
                .opacity(flowVisible ? 1 : 0.45)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Flow overlay"))
            .accessibilityValue(tr(flowVisible ? "On" : "Off"))
            .accessibilityIdentifier("chart.flowToggle")
            Spacer(minLength: 0)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private func legendItem<Swatch: View>(_ title: String, @ViewBuilder swatch: () -> Swatch) -> some View {
        HStack(spacing: 5) {
            swatch()
            Text(title)
        }
    }

    static func flowLabel(_ value: Double) -> String {
        value.rounded() == value ? "\(Int(value))" : num1(value)
    }
}
