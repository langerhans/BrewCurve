import SwiftUI

/// The live numbers of an espresso shot: time and weight big, the flow below them, then ratio, pressure,
/// temperature, first drops. With Settings → Pressure view the pressure gets this place: `PressureFocusReadouts`.
struct ShotReadouts: View {
    let session: BrewSession
    @Environment(MachineManager.self) private var machine
    @Environment(PressureMonitor.self) private var monitor

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .bottom) {
                big(tr("TIME"), session.elapsed.mmss, detail: tr("target {time}", ["time": session.recipe.targetTime.mmss]),
                    detailColor: session.isPastTargetTime && session.phase == .brewing ? .orange : .secondary)
                Spacer()
                big(tr("WEIGHT"), session.usesScale ? max(session.weight, 0).scaleReadout : "–",
                    detail: session.usesScale ? tr("of {amount}", ["amount": session.recipe.water.grams]) : tr("no scale"), alignment: .trailing)
            }
            if session.usesScale { flow }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                tile(tr("Ratio"), session.liveRatio.map { "1:" + num1($0) } ?? "–")
                if session.hasPressure {
                    tile(tr("Pressure"), livePressure.map { num1($0) + " bar" } ?? "–",
                         detail: session.peakPressure > 0 ? tr("peak {pressure}", ["pressure": num1(session.peakPressure)]) : nil,
                         color: PressureFocus.zone(pressure: livePressure, target: session.recipe.pressure).color)
                }
                if machine.isConnected {
                    tile(tr("Temp"), liveTemperature.map { num1($0) + " °C" } ?? "–")
                }
                tile(tr("First drops"), session.firstDropsTime.map { "\(Int($0.rounded())) s" } ?? "–")
            }
        }
    }

    private var livePressure: Double? { liveShotPressure(session: session, machine: machine, monitor: monitor) }

    /// The flow big and in the flow colour of the charts, with the recipe's target range.
    private var flow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(tr("FLOW")).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text(num1(max(session.flowRate, 0)))
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(AccentChoice.flowColor)
            Text("g/s").font(.headline).foregroundStyle(AccentChoice.flowColor)
            Spacer()
            if session.recipe.flowMax > 0 {
                Text(tr("target {from}–{to} g/s", ["from": num(String(format: "%g", session.recipe.flowMin)),
                                                   "to": num(String(format: "%g", session.recipe.flowMax))]))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(AccentChoice.flowColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Flow {flow} grams per second", ["flow": num1(max(session.flowRate, 0))]))
    }

    private var liveTemperature: Double? {
        session.currentTemperature ?? (machine.isConnected ? machine.status.temperature : nil)
    }

    private func big(_ title: String, _ value: String, detail: String, detailColor: Color = .secondary,
                     alignment: HorizontalAlignment = .leading) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 54, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(detail).font(.caption).foregroundStyle(detailColor).monospacedDigit()
        }
    }

    private func tile(_ title: String, _ value: String, detail: String? = nil, color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(.headline).foregroundStyle(color).monospacedDigit()
            Text(detail ?? " ").font(.caption2).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Shown when the yield is (almost) reached and the app can't stop the machine itself.
struct StopNowBanner: View {
    var body: some View {
        Label(tr("Stop now — target yield reached"), systemImage: "hand.raised.fill")
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Color.orange, in: RoundedRectangle(cornerRadius: 14))
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
