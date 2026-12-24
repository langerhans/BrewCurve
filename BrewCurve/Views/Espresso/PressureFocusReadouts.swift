import SwiftUI

/// The live pressure of a shot: while the shot runs the session's reading; before that the machine's, or the
/// sensor's for machines BrewCurve can't connect to.
func liveShotPressure(session: BrewSession, machine: MachineManager, monitor: PressureMonitor) -> Double? {
    if session.phase == .brewing, let current = session.currentPressure { return current }
    if machine.readsPressure { return machine.isConnected ? machine.status.pressure : nil }
    return monitor.isReady ? monitor.pressure : nil
}

extension PressureZone {
    var color: Color {
        switch self {
        case .low: return .blue
        case .onTarget: return .green
        case .high: return .red
        case .noTarget: return .accentColor
        }
    }
}

/// Shot readouts when the screen is about the pressure (Settings → Pressure view): the bar number big and
/// coloured by how far it is from the recipe's target, so the pressure can be set by hand.
struct PressureFocusReadouts: View {
    let session: BrewSession
    @Environment(MachineManager.self) private var machine
    @Environment(PressureMonitor.self) private var monitor

    var body: some View {
        let pressure = liveShotPressure(session: session, machine: machine, monitor: monitor)
        let target = session.recipe.pressure
        let zone = PressureFocus.zone(pressure: pressure, target: target)
        VStack(spacing: 6) {
            if session.pressureFromSensor {
                // Pressure set by hand (sensor): the pressure is what matters, big in the middle.
                HStack(alignment: .firstTextBaseline) {
                    compact(tr("TIME"), session.elapsed.mmss,
                            color: session.isPastTargetTime && session.phase == .brewing ? .orange : .primary)
                    Spacer()
                    compact(tr("WEIGHT"), session.usesScale ? max(session.weight, 0).scaleReadout + " g" : "–", alignment: .trailing)
                }
                VStack(spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(pressure.map { num1(max($0, 0)) } ?? "–")
                            .font(.system(size: 76, weight: .bold, design: .rounded))
                            .minimumScaleFactor(0.5)
                            .lineLimit(1)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("bar").font(.title2.weight(.semibold))
                    }
                    .foregroundStyle(zone.color)
                    Text(caption(pressure: pressure, target: target, zone: zone))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(zone == .noTarget ? Color.secondary : zone.color)
                        .monospacedDigit()
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(zone.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 18))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibility(pressure: pressure, zone: zone))
            } else {
                // The machine measures (and controls) the pressure: weight and pressure side by side.
                HStack(alignment: .firstTextBaseline) {
                    compact(tr("TIME"), session.elapsed.mmss,
                            color: session.isPastTargetTime && session.phase == .brewing ? .orange : .primary)
                    Spacer()
                    Text(tr("target {time}", ["time": session.recipe.targetTime.mmss])).font(.caption).foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    half(tr("WEIGHT"), session.usesScale ? max(session.weight, 0).scaleReadout : "–", unit: "g",
                         detail: session.usesScale ? tr("of {amount}", ["amount": session.recipe.water.grams]) : tr("no scale"), color: .primary)
                    half(tr("PRESSURE"), pressure.map { num1(max($0, 0)) } ?? "–", unit: "bar",
                         detail: shortCaption(pressure: pressure, target: target, zone: zone), color: zone.color)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(accessibility(pressure: pressure, zone: zone))
                }
            }
            HStack(spacing: 8) {
                if session.usesScale {
                    tile(tr("Flow"), num1(max(session.flowRate, 0)) + " g/s", color: AccentChoice.flowColor)
                }
                tile(tr("Ratio"), session.liveRatio.map { "1:" + num1($0) } ?? "–")
                if machine.isConnected, let temperature = session.currentTemperature ?? machine.status.temperature {
                    tile(tr("Temp"), num1(temperature) + " °C")
                }
                tile(tr("First drops"), session.firstDropsTime.map { "\(Int($0.rounded())) s" } ?? "–")
            }
        }
    }

    private func caption(pressure: Double?, target: Double?, zone: PressureZone) -> String {
        guard let target, let pressure else {
            return session.peakPressure > 0 ? tr("peak {pressure} bar", ["pressure": num1(session.peakPressure)]) : " "
        }
        let values = ["target": num1(target), "delta": num1(abs(pressure - target))]
        switch zone {
        case .low: return tr("target {target} bar · {delta} low", values)
        case .high: return tr("target {target} bar · {delta} high", values)
        case .onTarget, .noTarget: return tr("target {target} bar · on target", values)
        }
    }

    private func shortCaption(pressure: Double?, target: Double?, zone: PressureZone) -> String {
        guard let target, let pressure else {
            return session.peakPressure > 0 ? tr("peak {pressure}", ["pressure": num1(session.peakPressure)]) : " "
        }
        let values = ["target": num1(target), "delta": num1(abs(pressure - target))]
        switch zone {
        case .low: return tr("target {target} · {delta} low", values)
        case .high: return tr("target {target} · {delta} high", values)
        case .onTarget, .noTarget: return tr("target {target} · on target", values)
        }
    }

    /// One of the two big numbers side by side (weight | pressure), on a tinted card.
    private func half(_ title: String, _ value: String, unit: String, detail: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(unit).font(.headline)
            }
            .foregroundStyle(color)
            Text(detail).font(.caption.weight(.semibold)).foregroundStyle(color == .primary ? Color.secondary : color)
                .lineLimit(1).minimumScaleFactor(0.7).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background((color == .primary ? Color(.secondarySystemGroupedBackground) : color.opacity(0.1)),
                    in: RoundedRectangle(cornerRadius: 16))
    }

    private func accessibility(pressure: Double?, zone: PressureZone) -> String {
        guard let pressure else { return tr("Pressure unknown") }
        let value = ["pressure": num1(pressure)]
        switch zone {
        case .low: return tr("Pressure {pressure} bar, below target", value)
        case .onTarget: return tr("Pressure {pressure} bar, on target", value)
        case .high: return tr("Pressure {pressure} bar, above target", value)
        case .noTarget: return tr("Pressure {pressure} bar", value)
        }
    }

    private func compact(_ title: String, _ value: String, color: Color = .primary,
                         alignment: HorizontalAlignment = .leading) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .foregroundStyle(color)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
    }

    private func tile(_ title: String, _ value: String, color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(color).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}
