import SwiftUI

/// Before the pour: the brewer to take, what to do with it now, and what goes in. In the brewer's color.
struct PrepareCard: View {
    let session: BrewSession
    /// Grind and temperature can be changed here, with a tap on their tile.
    @Binding var config: BrewConfig
    @Environment(BrewSetup.self) private var setup
    @Environment(MachineManager.self) private var machine
    @State private var adjusting: PrepareAdjustment?

    var body: some View {
        let method = config.brewerMethod
        VStack(alignment: .leading, spacing: 14) {
            StageBar(stages: session.stages, current: session.stage, tint: method.tint)
            HStack(spacing: 16) {
                // Rinse water runs through while rinsing and is gone afterwards.
                BrewerArt(method: method, level: session.phase == .rinsing ? 0.45 : 0, size: 112, water: true)
                VStack(alignment: .leading, spacing: 4) {
                    if let name = config.brewerLabel {
                        Text(name)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(method.tint)
                            .lineLimit(2)
                            .accessibilityIdentifier("brew.brewer")
                    }
                    Text(session.prepareTitle)
                        .font(.title2.bold())
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                    if session.phase == .dosing {
                        DoseReadout(weight: session.weight, dose: session.plannedDose, status: session.doseStatus,
                                    intoBrewer: !session.isEspresso)
                    } else {
                        Text(hint)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                if let weight = session.rinsingDose {
                    weighingFact(weight)
                } else {
                    fact(tr("Coffee"), session.dose.grams1)
                }
                adjustableFact(tr("Grind"), grind ?? "–", .grind)
                if machineSetsTemperature {
                    fact(tr("Water"), "\(Int(config.waterTemp)) °C")
                } else {
                    adjustableFact(tr("Water"), "\(Int(config.waterTemp)) °C", .temperature)
                }
                if session.isEspresso { fact(tr("Yield|short"), session.recipe.water.grams) }
            }
        }
        .padding(16)
        .background(gradient(method.tint), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .sheet(item: $adjusting) { AdjustSheet(kind: $0, config: byHand).appTint() }
    }

    /// Changes count for this brew and stay on the Brew tab for the next one.
    private var byHand: Binding<BrewConfig> {
        Binding {
            config
        } set: { new in
            if new.waterTemp != config.waterTemp { setup.waterTemp = new.waterTemp }
            if new.grindText != config.grindText { setup.grindText = new.grindText }
            if new.grindValue != config.grindValue {
                setup.grindValue = new.grindValue
                setup.rememberGrind()
            }
            config = new
        }
    }

    /// GaggiMate's own target temperature is the one that counts.
    private var machineSetsTemperature: Bool {
        session.isEspresso && EspressoSetupView.machineTemperature(machine) != nil
    }

    private func gradient(_ tint: Color) -> LinearGradient {
        LinearGradient(colors: [tint.opacity(0.3), tint.opacity(0.07)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// "15.1 /15 g": the beans can be weighed while the water runs through.
    private func weighingFact(_ weight: Double) -> some View {
        let dose = session.plannedDose
        let planned = abs(dose - dose.rounded()) < 0.05 ? dose.grams : dose.grams1
        let color: Color = switch BeanDosing.status(weight: weight, dose: dose) {
        case .empty, .under: .primary
        case .onTarget: .green
        case .over: .orange
        }
        return fact(tr("Coffee"), Text(weight.scaleReadout).foregroundStyle(color)
            + Text(" /\(planned)").font(.caption).foregroundStyle(.secondary))
            .accessibilityIdentifier("brew.rinsingDose")
    }

    private func adjustableFact(_ label: String, _ value: String, _ kind: PrepareAdjustment) -> some View {
        Button {
            Haptics.tap()
            adjusting = kind
        } label: {
            fact(label, Text(value), adjustable: true)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityIdentifier("brew.adjust.\(kind.rawValue)")
    }

    private func fact(_ label: String, _ value: String) -> some View { fact(label, Text(value)) }

    private func fact(_ label: String, _ value: Text, adjustable: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
                if adjustable {
                    Spacer(minLength: 0)
                    Image(systemName: "pencil").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
            value.font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground).opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var grind: String? {
        if let value = config.grindValue, let grinder = config.grinder { return grinder.grinderSpec.format(value) }
        return config.grindText.isEmpty ? nil : config.grindText
    }

    private var hint: String {
        if session.phase == .rinsing {
            guard let paper = config.filter?.name else { return tr("Pour hot water through the paper, then discard it.") }
            return tr("Pour hot water through the {paper}, then discard it.", ["paper": paper])
        }
        if session.isEspresso {
            if session.appStopsShot {
                return tr("Ready tares. BrewCurve follows the machine and stops the shot at {amount}.", ["amount": session.recipe.water.grams])
            }
            if session.followsMachine { return tr("Ready tares. The timer starts and stops with the pump.") }
            return tr(session.hasScale ? "Ready tares, then start the shot. The timer starts with the first drops or when you tap Start."
                                       : "No scale connected: tap Ready, then Start when you start the shot.")
        }
        return tr(session.hasScale ? "With the coffee in, shaken level. Ready tares, and the timer starts with your pour."
                                   : "Shake it level. No scale connected: tap Ready, then start the timer when you pour.")
    }
}

/// What a tap on a tile of the `PrepareCard` changes.
private enum PrepareAdjustment: String, Identifiable {
    case grind, temperature
    var id: String { rawValue }
}

/// Grind or temperature with the same controls as on the Brew tab, over the live screen.
private struct AdjustSheet: View {
    let kind: PrepareAdjustment
    @Binding var config: BrewConfig
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    switch kind {
                    case .grind:
                        GrindInputView(spec: config.grinder?.grinderSpec, value: $config.grindValue, text: $config.grindText,
                                       recommendation: nil, focus: $focused, fieldIdentifier: "brew.adjust.grindValue")
                    case .temperature:
                        AmountStepper(title: tr("Temperature"), symbol: "thermometer.medium", text: "\(Int(config.waterTemp)) °C",
                                      value: $config.waterTemp, range: 70...100, step: 1)
                    }
                }
                .padding()
            }
            .navigationTitle(tr(kind == .grind ? "Grind" : "Temperature"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(tr("Done")) { dismiss() } }
            }
        }
        .presentationDetents([.height(kind == .grind ? 260 : 170)])
        .presentationDragIndicator(.visible)
    }
}

/// The stations up to the pour as a segmented bar: what is done, what is on, what comes.
private struct StageBar: View {
    let stages: [String]
    let current: Int
    let tint: Color

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(stages.enumerated()), id: \.offset) { index, name in
                VStack(alignment: .leading, spacing: 4) {
                    Capsule()
                        .fill(index <= current ? tint : Color(.tertiarySystemFill))
                        .frame(height: 4)
                    Text(name)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(index == current ? Color.primary : Color.secondary)
                        .lineLimit(1)
                }
                .opacity(index < current ? 0.55 : 1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Step {step} of {steps}: {name}", ["step": current + 1, "steps": stages.count,
                                                                  "name": stages[min(current, stages.count - 1)]]))
    }
}

/// The beans on the scale while weighing: big number, bar and what is missing.
private struct DoseReadout: View {
    let weight: Double
    let dose: Double
    let status: BeanDosing.Status
    /// Pour-over: after rinsing the brewer stays on the tared scale and the beans go straight in.
    let intoBrewer: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(weight.scaleReadout)
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .foregroundStyle(status == .onTarget || status == .over ? tint : Color.primary)
                Text("/ \(dose.grams1)").foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            ProgressView(value: BeanDosing.progress(weight: weight, dose: dose))
                .tint(tint)
                .animation(.easeOut(duration: 0.2), value: weight)
            Text(hint)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var tint: Color {
        switch status {
        case .empty, .under: return .accentColor
        case .onTarget: return .green
        case .over: return .orange
        }
    }

    private var hint: String {
        switch status {
        case .empty: return tr(intoBrewer ? "The scale is at zero with the brewer on it." : "Cup on the scale, tare, then add the beans.")
        case .under: return tr("{grams} g to go.", ["grams": num1(dose - weight)]) + rescaleNote
        case .onTarget: return tr("On target. Tap Ready.")
        case .over: return tr("{grams} g more than planned.", ["grams": num1(weight - dose)]) + rescaleNote
        }
    }

    /// From 0.5 g off the plan the recipe follows what was weighed. Not said while the first beans fall in.
    private var rescaleNote: String {
        weight >= dose * 0.8 && abs(weight - dose) >= BeanDosing.rescaleThreshold
            ? " " + tr("Ready scales the recipe to {dose}.", ["dose": weight.grams1]) : ""
    }
}
