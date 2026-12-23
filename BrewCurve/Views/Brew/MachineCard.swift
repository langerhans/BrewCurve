import SwiftUI

/// The espresso machine at the top of the Brew tab (espresso): its state, the boiler heating up to the target,
/// pressure, mode, flush and the temperature nudge. Everything you set for the shot is in the shot card below.
/// The gear opens the machine settings.
struct MachineCard: View {
    var onOpenSettings: () -> Void

    @Environment(MachineManager.self) private var machine

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                header
                if machine.kind == .none {
                    Text(tr("Connect a GaggiMate, a Decent DE1 or a La Marzocco to record pressure and temperature and start shots from here. Without one, BrewCurve times the shot with your scale."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button(tr("Set up machine"), action: onOpenSettings)
                        .font(.subheadline.weight(.semibold))
                } else if machine.isConnected {
                    connectedControls
                } else {
                    Text(unreachableText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if !machine.readsPressure {
                    PressureMonitorRow()
                        .font(.subheadline)
                }
            }
        }
    }

    /// Name with a status line ("Ready", "Heating", "Offline"), the power switch and the settings.
    private var header: some View {
        HStack(spacing: 10) {
            IconTile(symbol: "cup.and.saucer.fill", size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(machine.kind == .none ? tr("Espresso machine") : machine.displayName)
                    .font(.headline)
                    .lineLimit(1)
                if machine.kind != .none {
                    let state = stateText
                    HStack(spacing: 5) {
                        Circle().fill(state.1).frame(width: 7, height: 7)
                        Text(state.0)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            MachinePowerButton(power: MachinePower.shared)
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.body)
                    .frame(width: 32, height: 32)
                    .background(Color(.tertiarySystemFill), in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel(tr("Machine settings"))
        }
    }

    @ViewBuilder
    private var connectedControls: some View {
        let status = machine.status
        if machine.kind == .laMarzocco {
            // The cloud has no live temperature or profiles: the boiler's state and target instead.
            HStack(spacing: 16) {
                StatView(value: boilerText(status.systemState), label: tr("Boiler"), symbol: "thermometer.medium")
                StatView(value: status.targetTemperature.map { num1($0) + "°" } ?? "–", label: tr("Target"))
            }
        } else {
            readings(status)
        }
        // Profiles are chosen with the recipe (the shot card); a machine without that only shows its profile.
        if !machine.canChooseProfile, let profile = status.profile {
            Label(profile, systemImage: "slider.horizontal.3")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        if machine.kind.capabilities.contains(.startStop) {
            Picker(tr("Mode"), selection: Binding(get: { MachineMode(rawValue: status.mode ?? 0) ?? .standby },
                                              set: { machine.setMode($0) })) {
                ForEach(MachineMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        } else if machine.kind.capabilities.contains(.power) {
            Toggle(isOn: Binding(get: { status.mode == MachineMode.brew.rawValue },
                                 set: { machine.setPower($0) })) {
                Label(tr("Machine on"), systemImage: "power")
            }
            .font(.subheadline)
        }
        let nudges = machine.kind.capabilities.contains(.temperatureNudge)
        if machine.canFlush || nudges {
            HStack(spacing: 10) {
                if machine.kind.capabilities.contains(.startStop) { FlushButton() }
                if nudges { temperatureNudge }
            }
        }
        if let notice = machine.notice {
            Text(notice).font(.caption).foregroundStyle(.secondary)
        }
        if let message = status.systemMessage, !message.isEmpty {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }

    /// The boiler large, with its target, a bar while it heats up, and the pressure on the right.
    @ViewBuilder
    private func readings(_ status: MachineStatus) -> some View {
        let big = Font.system(size: 34, weight: .semibold, design: .rounded)
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(status.temperature.map { num1($0) + "°" } ?? "–").font(big)
                    if let target = status.targetTemperature {
                        Text(String(format: "/ %.0f°", target)).font(.title3).foregroundStyle(.secondary)
                    }
                }
                Text(tr("Boiler")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if machine.readsPressure {
                VStack(alignment: .trailing, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(status.pressure.map { num1($0) } ?? "–").font(big)
                        Text("bar").font(.title3).foregroundStyle(.secondary)
                    }
                    Text(tr("Pressure")).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        if let progress = heatProgress {
            ProgressView(value: progress)
                .tint(isAtTemperature ? .green : .orange)
                .accessibilityLabel(tr(isAtTemperature ? "At temperature" : "Heating"))
        }
    }

    /// 1 °C cooler / hotter, as one small control next to Flush.
    private var temperatureNudge: some View {
        HStack(spacing: 0) {
            Button { machine.nudgeTemperature(up: false) } label: {
                Image(systemName: "minus").frame(width: 40, height: 34)
            }
            .accessibilityLabel(tr("1 °C cooler"))
            Image(systemName: "thermometer.medium").font(.subheadline).foregroundStyle(.secondary)
            Button { machine.nudgeTemperature(up: true) } label: {
                Image(systemName: "plus").frame(width: 40, height: 34)
            }
            .accessibilityLabel(tr("1 °C hotter"))
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.plain)
        .foregroundStyle(Color.accentColor)
        .background(Color(.tertiarySystemFill), in: Capsule())
    }

    /// How far the boiler has come from room temperature to the target, nil without both readings.
    private var heatProgress: Double? {
        guard let temperature = machine.status.temperature, let target = machine.status.targetTemperature,
              target > 30 else { return nil }
        return min(max((temperature - 20) / (target - 20), 0), 1)
    }

    private var isAtTemperature: Bool {
        guard let temperature = machine.status.temperature, let target = machine.status.targetTemperature else { return false }
        return abs(temperature - target) <= 1.5
    }

    private var stateText: (String, Color) {
        switch machine.state {
        case .off: return (tr("Off"), .secondary)
        case .connecting: return (tr("Connecting…"), .orange)
        case .unreachable: return (tr("Offline"), .red)
        case .connected:
            if machine.status.isBrewing { return (tr("Brewing|state"), .green) }
            if heatProgress != nil { return isAtTemperature ? (tr("Ready"), .green) : (tr("Heating"), .orange) }
            return (tr("Connected"), .green)
        }
    }

    private func boilerText(_ state: String?) -> String {
        switch state {
        case "ready": return tr("Ready")
        case "heating": return tr("Heating")
        case "standby": return tr("Off")
        case "error": return tr("Check")
        default: return "–"
        }
    }

    private var unreachableText: String {
        if machine.kind == .laMarzocco {
            if !machine.laMarzocco.isReady { return tr("Sign in to your La Marzocco account in the machine settings.") }
            return machine.state == .connecting ? tr("Connecting to La Marzocco…")
                : (machine.notice ?? tr("Can't reach the machine through La Marzocco right now."))
        }
        if machine.kind == .decent {
            if !machine.decent.hasSavedMachine { return tr("Pair your DE1 in the machine settings.") }
            return machine.state == .connecting ? tr("Connecting to the DE1 over Bluetooth…")
                : tr("Can't reach the DE1. Is it on and nearby?")
        }
        return machine.state == .connecting ? tr("Connecting to {host}…", ["host": machine.host])
            : tr("Can't reach {host}. Is the machine on and in the same Wi-Fi?", ["host": machine.host])
    }
}

/// The phone's scale (or the one connected to the machine) with its weight and Tare, as a row of the shot card.
struct EspressoScaleRow: View {
    @Environment(MachineManager.self) private var machine
    @Environment(ScaleManager.self) private var scale
    @State private var showScale = false

    var body: some View {
        let machineWeight = machine.isConnected && machine.status.hasWeight ? machine.status.weight : nil
        HStack {
            Button { showScale = true } label: {
                HStack(spacing: 10) {
                    IconTile(symbol: "scalemass.fill")
                    Text(tr("Scale"))
                    Spacer(minLength: 8)
                    Circle().fill(scale.isReady || machineWeight != nil ? Color.green : Color.secondary.opacity(0.5))
                        .frame(width: 6, height: 6)
                    if scale.isReady {
                        Text(scale.weight.grams1).monospacedDigit().fontWeight(.semibold)
                    } else if let machineWeight {
                        Text(machineWeight.grams1).monospacedDigit().fontWeight(.semibold)
                    } else {
                        Text(tr("Connect")).foregroundStyle(Color.accentColor)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if scale.isReady {
                TareChip { scale.tare() }
            } else if machineWeight != nil {
                TareChip { machine.tareScale() }
            }
        }
        .font(.subheadline)
        .sheet(isPresented: $showScale) { ScaleConnectSheet() }
    }
}
