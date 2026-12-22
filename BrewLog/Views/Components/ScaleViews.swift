import SwiftUI

struct ScaleStatusCard: View {
    @Environment(ScaleManager.self) private var scale
    @State private var showConnect = false

    var body: some View {
        HStack(spacing: 12) {
            Button { showConnect = true } label: {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill(statusColor.opacity(0.15)).frame(width: 34, height: 34)
                        Image(systemName: "scalemass.fill").foregroundStyle(statusColor)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(scale.isReady ? scale.displayName : "No scale connected")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if scale.isReady {
                        Text(scale.weight.grams1)
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    } else {
                        Text("Connect").font(.subheadline.weight(.semibold))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Next to the weight, not inside the card's button: tapping the card opens the connection sheet.
            if scale.isReady { TareChip { scale.tare() } }
        }
        .padding(10)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .sheet(isPresented: $showConnect) { ScaleConnectSheet() }
    }

    private var statusColor: Color {
        switch scale.state {
        case .connected: return .green
        case .connecting, .scanning: return .orange
        default: return scale.isDemo ? .green : .secondary
        }
    }

    private var subtitle: String {
        if scale.isDemo { return "Simulated pours. Turn off in Settings." }
        var text = scale.state.label
        if scale.state == .connected, let battery = scale.batteryLevel { text += " · \(battery)% battery" }
        if scale.state == .idle { text = "Not connected · brews with the timer only" }
        return text
    }
}

struct ScaleConnectSheet: View {
    @Environment(ScaleManager.self) private var scale
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var scale = scale
        NavigationStack {
            List {
                Section {
                    HStack {
                        Label(scale.state.label, systemImage: "dot.radiowaves.left.and.right")
                        Spacer()
                        if scale.state == .scanning || scale.state == .connecting { ProgressView() }
                    }
                    if scale.state == .connected, !scale.isDemo {
                        LabeledContent("Scale", value: scale.displayName)
                        if let battery = scale.batteryLevel { LabeledContent("Battery", value: "\(battery)%") }
                        LabeledContent("Weight", value: scale.weight.grams1)
                        if scale.rejectedPackets > 0 {
                            LabeledContent("Ignored invalid packets", value: "\(scale.rejectedPackets)")
                        }
                        Button("Tare") { scale.tare() }
                        Button("Disconnect & forget", role: .destructive) { scale.disconnect(forget: true) }
                    }
                    if scale.isDemo && scale.isReady {
                        LabeledContent("Weight", value: scale.weight.grams1)
                        Button("Tare") { scale.tare() }
                    }
                } footer: {
                    Text("Turn on your scale (BOOKOO Themis Mini, Timemore Dot, Decent Scale; Dot: long-press the button until the white light flashes). BrewCurve reconnects to it automatically next time.")
                }

                if !scale.isDemo && scale.state != .connected {
                    Section("Nearby scales") {
                        if scale.discovered.isEmpty {
                            Text(scale.state == .scanning ? "Searching…" : "Tap Search to find your scale")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(scale.discovered) { device in
                            Button {
                                scale.connect(device.id)
                            } label: {
                                HStack {
                                    Image(systemName: "scalemass")
                                    Text(device.name)
                                    Spacer()
                                    Text("\(device.rssi) dBm").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        Button(scale.state == .scanning ? "Stop searching" : "Search") {
                            scale.state == .scanning ? scale.stopScan() : scale.startScan()
                        }
                    }
                }

                Section {
                    Toggle("Demo scale", isOn: $scale.isDemo)
                } footer: {
                    Text("Simulates pours that follow the recipe. Use it to try BrewCurve without a scale or in the Simulator.")
                }
            }
            .navigationTitle("Scale")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onAppear {
                if !scale.isDemo && scale.state != .connected { scale.startScan() }
            }
            .onDisappear { scale.stopScan() }
        }
        .presentationDetents([.medium, .large])
    }
}

/// The scale at the top of the Brew tab (filter), in the style of the machine card: name and state, the weight
/// large with Tare. Tapping it opens the connection sheet.
struct ScaleCard: View {
    @Environment(ScaleManager.self) private var scale
    @State private var showConnect = false

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    IconTile(symbol: "scalemass.fill", size: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(scale.isReady ? scale.displayName : "Scale")
                            .font(.headline)
                            .lineLimit(1)
                        HStack(spacing: 5) {
                            Circle().fill(statusColor).frame(width: 7, height: 7)
                            Text(subtitle).lineLimit(1)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    if !scale.isReady {
                        Button("Connect") { showConnect = true }
                            .font(.subheadline.weight(.semibold))
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                            .controlSize(.small)
                    }
                }
                if scale.isReady {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text(scale.weight.scaleReadout)
                                    .font(.system(size: 38, weight: .bold, design: .rounded))
                                    .contentTransition(.numericText(value: scale.weight))
                                    .animation(.snappy(duration: 0.2), value: scale.weight)
                                Text("g").font(.title3).foregroundStyle(.secondary)
                            }
                            .monospacedDigit()
                            Text("Weight").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        TareChip { scale.tare() }
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { showConnect = true }
        }
        .sheet(isPresented: $showConnect) { ScaleConnectSheet() }
    }

    private var statusColor: Color {
        switch scale.state {
        case .connected: return .green
        case .connecting, .scanning: return .orange
        default: return scale.isDemo ? .green : .secondary
        }
    }

    private var subtitle: String {
        if scale.isDemo { return "Simulated pours" }
        var text = scale.state.label
        if scale.state == .connected, let battery = scale.batteryLevel { text += " · \(battery)% battery" }
        if scale.state == .idle { text = "Not connected · timer only" }
        return text
    }
}
