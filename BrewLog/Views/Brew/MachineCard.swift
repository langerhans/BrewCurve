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
                    Text("Connect a GaggiMate, a Decent DE1 or a La Marzocco to record pressure and temperature and start shots from here. Without one, BrewLog times the shot with your scale.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Set up machine", action: onOpenSettings)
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
            Image(systemName: "cup.and.saucer.fill")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 1) {
                Text(machine.kind == .none ? "Espresso machine" : machine.displayName)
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
            .accessibilityLabel("Machine settings")
        }
    }

    @ViewBuilder
    private var connectedControls: some View {
        let status = machine.status
        if machine.kind == .laMarzocco {
            // The cloud has no live temperature or profiles: the boiler's state and target instead.
            HStack(spacing: 16) {
                StatView(value: boilerText(status.systemState), label: "Boiler", symbol: "thermometer.medium")
                StatView(value: status.targetTemperature.map { String(format: "%.1f°", $0) } ?? "–", label: "Target")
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
            Picker("Mode", selection: Binding(get: { MachineMode(rawValue: status.mode ?? 0) ?? .standby },
                                              set: { machine.setMode($0) })) {
                ForEach(MachineMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        } else if machine.kind.capabilities.contains(.power) {
            Toggle(isOn: Binding(get: { status.mode == MachineMode.brew.rawValue },
                                 set: { machine.setPower($0) })) {
                Label("Machine on", systemImage: "power")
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
                    Text(status.temperature.map { String(format: "%.1f°", $0) } ?? "–").font(big)
                    if let target = status.targetTemperature {
                        Text(String(format: "/ %.0f°", target)).font(.title3).foregroundStyle(.secondary)
                    }
                }
                Text("Boiler").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if machine.readsPressure {
                VStack(alignment: .trailing, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(status.pressure.map { String(format: "%.1f", $0) } ?? "–").font(big)
                        Text("bar").font(.title3).foregroundStyle(.secondary)
                    }
                    Text("Pressure").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        if let progress = heatProgress {
            ProgressView(value: progress)
                .tint(isAtTemperature ? .green : .orange)
                .accessibilityLabel(isAtTemperature ? "At temperature" : "Heating")
        }
    }

    /// 1 °C cooler / hotter, as one small control next to Flush.
    private var temperatureNudge: some View {
        HStack(spacing: 0) {
            Button { machine.nudgeTemperature(up: false) } label: {
                Image(systemName: "minus").frame(width: 40, height: 34)
            }
            .accessibilityLabel("1 °C cooler")
            Image(systemName: "thermometer.medium").font(.subheadline).foregroundStyle(.secondary)
            Button { machine.nudgeTemperature(up: true) } label: {
                Image(systemName: "plus").frame(width: 40, height: 34)
            }
            .accessibilityLabel("1 °C hotter")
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
        case .off: return ("Off", .secondary)
        case .connecting: return ("Connecting…", .orange)
        case .unreachable: return ("Offline", .red)
        case .connected:
            if machine.status.isBrewing { return ("Brewing", .green) }
            if heatProgress != nil { return isAtTemperature ? ("Ready", .green) : ("Heating", .orange) }
            return ("Connected", .green)
        }
    }

    private func boilerText(_ state: String?) -> String {
        switch state {
        case "ready": return "Ready"
        case "heating": return "Heating"
        case "standby": return "Off"
        case "error": return "Check"
        default: return "–"
        }
    }

    private var unreachableText: String {
        if machine.kind == .laMarzocco {
            if !machine.laMarzocco.isReady { return "Sign in to your La Marzocco account in the machine settings." }
            return machine.state == .connecting ? "Connecting to La Marzocco…"
                : (machine.notice ?? "Can't reach the machine through La Marzocco right now.")
        }
        if machine.kind == .decent {
            if !machine.decent.hasSavedMachine { return "Pair your DE1 in the machine settings." }
            return machine.state == .connecting ? "Connecting to the DE1 over Bluetooth…"
                : "Can't reach the DE1. Is it on and nearby?"
        }
        return machine.state == .connecting ? "Connecting to \(machine.host)…"
            : "Can't reach \(machine.host). Is the machine on and in the same Wi-Fi?"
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
                HStack(spacing: 8) {
                    Label("Scale", systemImage: "scalemass.fill")
                    Spacer(minLength: 8)
                    Circle().fill(scale.isReady || machineWeight != nil ? Color.green : Color.secondary.opacity(0.5))
                        .frame(width: 6, height: 6)
                    if scale.isReady {
                        Text(scale.weight.grams1).monospacedDigit().fontWeight(.semibold)
                    } else if let machineWeight {
                        Text(machineWeight.grams1).monospacedDigit().fontWeight(.semibold)
                    } else {
                        Text("Connect").foregroundStyle(Color.accentColor)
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
