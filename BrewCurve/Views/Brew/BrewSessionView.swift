import SwiftUI
import SwiftData

struct BrewSessionView: View {
    @State private var config: BrewConfig

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(ScaleManager.self) private var scale
    @Environment(MachineManager.self) private var machine
    @State private var session: BrewSession
    @State private var savedBrew: Brew?
    @State private var confirmDiscard = false
    @State private var showLandscapeChart = false
    @AppStorage(SettingsKey.landscapeChart) private var landscapeChart = true
    @State private var showSteamPrompt = false
    /// Milk drink: the milk step shows before the rating screen.
    @State private var milkStep = false
    @State private var milkSteaming = false
    /// Milk drink with "Weigh the milk: Before the shot": the milk step comes first, its weight is kept for the brew.
    @State private var milkBeforePending: Bool
    @State private var milkBefore: Double?
    /// The best cup so far with this recipe and bean, drawn next to the live curve.
    @State private var bestCup: [WeightSample] = []

    init(config: BrewConfig) {
        _config = State(initialValue: config)
        _session = State(initialValue: BrewSession(recipe: config.recipe, brewerName: config.brewerLabel,
                                                   brewerShape: config.brewerMethod.shape))
        _milkBeforePending = State(initialValue: config.recipe.isMilkDrink && config.recipe.method.isEspresso
                                   && MilkTiming.current == .before)
    }

    var body: some View {
        Group {
            if milkBeforePending, let target = session.recipe.milk {
                MilkStepView(target: target, steaming: false) { weight in
                    milkBefore = weight
                    withAnimation(.spring) { milkBeforePending = false }
                    session.activate()
                }
            } else if let savedBrew, milkStep, let target = session.recipe.milk {
                MilkStepView(target: target, steaming: milkSteaming) { weight in
                    savedBrew.milkWeight = weight
                    try? context.save()
                    withAnimation(.spring) { milkStep = false }
                }
                .transition(.move(edge: .bottom))
            } else if let savedBrew {
                NavigationStack {
                    BrewDetailView(brew: savedBrew, isNew: true) { dismiss() }
                }
                .transition(.move(edge: .bottom))
            } else {
                live
            }
        }
        .onAppear {
            session.onAutoFinish = { finish() }
            loadBestCup()
            // With the milk weighed first, the session starts when that step is done (both use the scale).
            if milkBeforePending { session.waitForMilk() } else { session.activate() }
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        }
        .onDisappear {
            session.deactivate()
            UIDevice.current.endGeneratingDeviceOrientationNotifications()
        }
        // On the outer view: the live screen is replaced by the rating screen when the shot is saved.
        .alert(tr("Switch the machine off?"), isPresented: $showSteamPrompt) {
            Button(tr("Switch off")) { MachinePower.shared.switchOff() }
            Button(tr("Not now"), role: .cancel) {}
        } message: {
            Text(tr("Standby, and the smart plug if you set one up. Settings → Shot → After an espresso changes this."))
        }
        .overlay {
            if showLandscapeChart, savedBrew == nil {
                LandscapeChartView(session: session, bestCup: bestCup, isPresented: $showLandscapeChart)
            }
        }
        .statusBarHidden(showLandscapeChart && savedBrew == nil)
        // Turning the phone during a brew opens the charts full screen (Settings → Landscape chart).
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            guard landscapeChart, !showLandscapeChart, savedBrew == nil,
                  session.phase == .brewing || session.phase == .finished,
                  UIDevice.current.orientation.isLandscape else { return }
            openLandscapeChart()
        }
    }

    // MARK: Live

    private var live: some View {
        VStack(spacing: 14) {
            header
            if session.isPreparing {
                PrepareCard(session: session, config: $config)
                if session.hasPressure || (session.isEspresso && machine.isConnected) { MachineReadout() }
            } else {
                if !session.isEspresso {
                    PourReadouts(session: session)
                } else if session.pressureFocus {
                    PressureFocusReadouts(session: session)
                } else {
                    ShotReadouts(session: session)
                }
                stepCard
            }
            if session.phase == .brewing || session.phase == .finished {
                // The charts take the room that is left, so the screen never runs past its edges.
                GeometryReader { proxy in
                    // Not drawn twice while the full-screen chart shows them.
                    if !showLandscapeChart { liveCharts(height: proxy.size.height) }
                }
                    .frame(minHeight: 80)
                LiveSteps(session: session)
            } else {
                if session.isEspresso { shotPreparationCard }
                RecipePlan(steps: session.recipe.steps, dose: session.recipe.dose, recipeDose: config.recipeDose)
            }
            if session.stopRequested && session.phase == .brewing { StopNowBanner() }
            controls
        }
        .padding(.horizontal)
        .padding(.top, 8)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .animation(.easeInOut(duration: 0.25), value: session.phase)
        .animation(.easeInOut(duration: 0.25), value: session.stopRequested)
        .modifier(MachineWarningAlert())
    }

    private func liveCharts(height: CGFloat) -> some View {
        LiveCharts(session: session, bestCup: bestCup, height: height)
        .frame(maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .topTrailing) {
            if landscapeChart {
                Button(action: openLandscapeChart) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.caption.weight(.semibold))
                        .frame(width: 28, height: 28)
                        .background(.thinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Chart full screen"))
                // Left of the flow axis, so its top number stays readable.
                .padding(.trailing, 32)
            }
        }
    }

    /// The full-screen chart turns itself into place, the brew screen below stays as it is.
    private func openLandscapeChart() {
        Haptics.tap()
        showLandscapeChart = true
    }

    private var header: some View {
        HStack {
            Button {
                if session.phase == .brewing { confirmDiscard = true } else { dismiss() }
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .background(Color(.tertiarySystemFill), in: Circle())
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel(tr("Close"))
            .accessibilityIdentifier("brew.close")
            // On the button: from iOS 26 on the question points at the view it belongs to.
            .confirmationDialog(tr("Discard this brew?"), isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button(tr("Discard"), role: .destructive) {
                    session.discard()
                    dismiss()
                }
                Button(tr("Back to preparation")) { session.undoStart() }
                Button(tr("Keep brewing"), role: .cancel) {}
            }
            Spacer()
            VStack(spacing: 2) {
                Text(session.recipe.name).font(.headline)
                Text("\(session.dose.grams1) : \(session.recipe.water.grams) · \(Int(config.waterTemp)) °C")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(spacing: 2) {
                HStack(spacing: 4) {
                    Circle().fill(session.hasScale && scale.isReady ? Color.green : Color.secondary).frame(width: 8, height: 8)
                    Image(systemName: "scalemass.fill").font(.caption)
                }
                // Until "Ready" the weight is only a side note (what Tare would zero).
                if session.isPreparing, session.phase != .dosing, scale.isReady {
                    Text(session.weight.grams1)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
            .frame(width: 44, height: 44)
        }
    }

    // MARK: Step card

    @ViewBuilder
    private var stepCard: some View {
        switch session.phase {
        case .rinsing, .dosing, .preparing:
            EmptyView()
        case .armed:
            Card {
                HStack(spacing: 14) {
                    if !session.isEspresso, let first = session.recipe.steps.first, first.kind.isPour {
                        PourPattern(style: first.pourStyle, size: 60)
                    } else {
                        PulsingDrop()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.prepareTitle).font(.title3.bold())
                        if let first = session.recipe.steps.first {
                            Text(armedText(first))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        if session.usesScale {
                            Text(!session.zeroConfirmed ? tr("Taring…")
                                 : tr(session.followsMachine ? "Timer starts with the pump" : "Timer starts automatically"))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                        // Why the shot doesn't start, e.g. "Start the shot on the machine."
                        if session.isEspresso, let notice = machine.notice {
                            Text(notice).font(.caption).foregroundStyle(.orange)
                        }
                    }
                }
            }
        case .brewing, .finished:
            ActiveStepCard(session: session, recipeDose: config.recipeDose)
        }
    }

    /// The first step, for a pour with how to pour it.
    private func armedText(_ step: RecipeStep) -> String {
        guard step.kind.isPour, !session.isEspresso else { return step.headline }
        return step.headline + " · " + tr(step.pourStyle == .circular ? "in circles" : "straight, in the middle")
    }

    /// What an espresso needs besides the numbers on the card above.
    private var shotPreparationCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Label(tr("Distribute (WDT) and tamp level"), systemImage: "1.circle.fill")
                Label(tr("Flush the group head, lock in the portafilter"), systemImage: "2.circle.fill")
                FlushButton()
            }
            .font(.subheadline)
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(.primary)
        }
    }

    // MARK: Controls

    @ViewBuilder
    private var controls: some View {
        switch session.phase {
        case .rinsing:
            HStack(spacing: 10) {
                if session.canTare { tareTile }
                ActionTile(title: tr("Skip rinsing"), symbol: "forward.end.fill") { session.rinseDone() }
            }
            primaryButton(tr("Rinsed"), symbol: "checkmark.circle.fill") { session.rinseDone() }
        case .dosing:
            HStack(spacing: 10) {
                tareTile
                ActionTile(title: tr("Skip weighing"), symbol: "forward.end.fill") { session.skipDosing() }
            }
            primaryButton(tr("Ready"), symbol: "checkmark.circle.fill") { session.ready() }
        case .preparing:
            if session.canTare || (session.canWeighBeans && session.weighedDose == nil) {
                HStack(spacing: 10) {
                    if session.canTare { tareTile }
                    if session.canWeighBeans && session.weighedDose == nil {
                        ActionTile(title: tr("Weigh the beans"), symbol: "scalemass") { session.weighBeans() }
                    }
                }
            }
            primaryButton(tr("Ready"), symbol: "checkmark.circle.fill") { session.ready() }
        case .armed:
            HStack(spacing: 10) {
                backTile
                if session.canTare { tareTile }
                if !session.isEspresso && session.usesScale {
                    ActionTile(title: tr("Start timer"), symbol: "play.fill") { session.startManually() }
                }
            }
            if session.isEspresso {
                if session.followsMachine && machine.canControl {
                    primaryButton(tr("Start shot on {machine}", ["machine": machine.displayName]), symbol: "play.fill") { machine.startShot() }
                } else {
                    primaryButton(tr("Start shot"), symbol: "play.fill") { session.startManually() }
                }
            } else if !session.usesScale {
                primaryButton(tr("Start timer"), symbol: "play.fill") { session.startManually() }
            }
        case .brewing:
            HStack(alignment: .top, spacing: 10) {
                if session.justStarted { undoStartButton }
                StopButton(title: stopTitle) { finish() }
            }
            .animation(.easeInOut(duration: 0.25), value: session.justStarted)
        case .finished:
            ProgressView()
        }
    }

    /// Back to Ready, to weigh the beans again or put the brewer on again.
    private var backTile: some View {
        ActionTile(title: tr("Back"), symbol: "chevron.backward") { session.stepBack() }
            .accessibilityIdentifier("brew.back")
    }

    /// Next to "Back" there is only room for the first half: "Hold to finish".
    private var stopTitle: String {
        let title = tr(session.isEspresso ? "Hold to stop · shot done" : "Hold to finish · drawdown done")
        return session.justStarted ? title.components(separatedBy: " · ")[0] : title
    }

    /// Next to Stop for the first seconds, for a brew started by accident. Later the same is behind the X.
    private var undoStartButton: some View {
        Button { session.undoStart() } label: {
            VStack(spacing: 2) {
                Image(systemName: "arrow.uturn.backward").font(.headline)
                Text(tr("Back")).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(width: 64, height: 58)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(tr("Back to preparation"))
        .accessibilityIdentifier("brew.undoStart")
    }

    /// Zeroes the scale before the pour (the cup, the brewer, the portafilter); see `BrewSession.tare()`.
    private var tareTile: some View {
        ActionTile(title: tr("Tare"), symbol: "arrow.down.to.line", tinted: true) { session.tare() }
            .accessibilityIdentifier("brew.tare")
    }

    private func loadBestCup() {
        let recipeID = config.recipe.id
        let descriptor = FetchDescriptor<Brew>(predicate: #Predicate { $0.recipeID == recipeID && $0.rating >= 4 })
        guard let brews = try? context.fetch(descriptor) else { return }
        bestCup = BestCup.curve(in: brews, recipeID: recipeID, beanID: config.bean?.id, water: config.recipe.water)
    }

    private func primaryButton(_ title: String, symbol: String, tint: Color = .accentColor, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .padding(.bottom, 4)
    }

    // MARK: Save

    /// After a shot: a milk drink switches to steam and weighs the milk; an espresso asks about switching off,
    /// or switches off (Settings → After an espresso).
    private func afterShot() {
        guard session.isEspresso else { return }
        switch AfterShot.action(milkDrink: session.recipe.isMilkDrink, canSteam: machine.canSwitchToSteam,
                                canSwitchOff: MachinePower.shared.canSwitchOff, setting: SteamAfterShot.current,
                                milkTiming: MilkTiming.current) {
        case .steam:
            machine.setMode(.steam)
            MachinePower.shared.steamChosen()
        case .steamAndMilk:
            machine.setMode(.steam)
            MachinePower.shared.steamChosen()
            milkSteaming = true
            milkStep = true
        case .milk:
            milkStep = true
        case .askSwitchOff: showSteamPrompt = true
        case .switchOff: MachinePower.shared.switchOff()
        case .nothing: break
        }
    }

    private func finish() {
        guard session.phase == .brewing, savedBrew == nil else { return }
        session.finish()
        let brew = Brew()
        context.insert(brew)
        brew.date = Date()
        brew.recipeID = session.recipe.id
        brew.recipeName = session.recipe.name
        brew.recipe = session.recipe
        if session.isEspresso, let pressure = ShotMonitor.targetPressure(recipe: session.recipe.pressure,
                                                                          machineTarget: session.machineTargetPressure),
           pressure != session.recipe.pressure {
            // The analysis judges the shot against the pressure GaggiMate was set to.
            var snapshot = session.recipe
            snapshot.pressure = pressure
            brew.recipe = snapshot
        }
        brew.dose = session.dose
        brew.targetWater = session.recipe.water
        brew.finalWeight = session.finalWeight
        brew.totalTime = session.elapsed
        brew.waterTemp = config.waterTemp
        if session.isEspresso {
            let measured = session.machineSamples.compactMap(\.c)
            brew.waterTemp = ShotMonitor.shotTemperature(
                recipe: config.waterTemp, machineTarget: session.machineTargetTemperature,
                measuredAverage: measured.isEmpty ? nil : measured.reduce(0, +) / Double(measured.count))
        }
        brew.grindValue = config.grindValue
        brew.grindSetting = config.grindText
        brew.setGrinder(config.grinder)
        brew.setFilter(config.filter)
        brew.setWater(config.water)
        brew.brewerID = config.brewer?.id
        brew.brewerName = config.brewer?.name ?? ""
        brew.usedScale = session.usesScale
        brew.samples = session.samples
        brew.machineSamples = session.machineSamples
        if let milkBefore { brew.milkWeight = milkBefore }
        if let bean = config.bean {
            brew.bean = bean
            bean.remaining = max(0, bean.remaining - session.dose)
        }
        try? context.save()
        ReviewReminder.shared.schedule(brewID: brew.id, name: brew.recipeName)
        afterShot()
        withAnimation(.spring) { savedBrew = brew }
    }
}

// MARK: - Live parts

// The clock and the scale change many times a second. What follows them is a view of its own, so a new reading
// redraws just that and not the whole screen.

/// Time, weight and flow of a pour-over.
private struct PourReadouts: View {
    let session: BrewSession

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 0) {
                Text(tr("TIME")).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Text(session.elapsed.mmss)
                    .font(.system(size: 54, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(tr("target {time}", ["time": session.recipe.targetTime.mmss]))
                    .font(.caption)
                    .foregroundStyle(session.isPastTargetTime && session.phase == .brewing ? Color.orange : Color.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(tr("WEIGHT")).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                if session.usesScale {
                    Text(max(session.weight, 0).scaleReadout)
                        .font(.system(size: 54, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    // The flow in the chart's flow colour, big enough to read while pouring.
                    Text(num1(max(session.flowRate, 0)) + " g/s")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(AccentChoice.flowColor)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                } else {
                    Text(session.activeTarget.map { "→\(Int($0))" } ?? "–")
                        .font(.system(size: 54, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text(tr("no scale")).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// The live curves, as large as fits. They follow `BrewSession.chart`.
private struct LiveCharts: View {
    let session: BrewSession
    let bestCup: [WeightSample]
    let height: CGFloat

    /// Space each chart needs besides its plot (legend, axis labels).
    private static let chartChrome: CGFloat = 34

    var body: some View {
        VStack(spacing: 10) {
            if session.pressureFocus && session.pressureFromSensor {
                // Settings → Pressure view with the sensor: only the pressure graph, as big as fits, for setting the
                // pressure by hand. The weight curve is in the full-screen chart.
                MachineChart(samples: session.chart.machineSamples, targetPressure: session.recipe.pressure,
                             currentTime: session.chart.time, height: max(height - Self.chartChrome, 60), emphasis: true)
                    .padding(.horizontal, 4)
            } else if session.pressureFocus {
                // The machine's own pressure: the pressure graph with its target band first, the weight below.
                let plots = max(height - 2 * Self.chartChrome - 10, 100)
                MachineChart(samples: session.chart.machineSamples, targetPressure: session.recipe.pressure,
                             currentTime: session.chart.time, height: plots * 0.55, emphasis: true)
                    .padding(.horizontal, 4)
                BrewChart(samples: session.chart.samples, recipe: session.recipe, currentTime: session.chart.time,
                          height: plots * 0.45, reference: bestCup)
                    .padding(.horizontal, 4)
            } else if session.hasPressure {
                let plots = max(height - 2 * Self.chartChrome - 10, 100)
                BrewChart(samples: session.chart.samples, recipe: session.recipe, currentTime: session.chart.time,
                          height: plots * 0.58, reference: bestCup)
                    .padding(.horizontal, 4)
                MachineChart(samples: session.chart.machineSamples, targetPressure: session.recipe.pressure,
                             currentTime: session.chart.time, height: plots * 0.42)
                    .padding(.horizontal, 4)
            } else {
                BrewChart(samples: session.chart.samples, recipe: session.recipe, currentTime: session.chart.time,
                          height: min(max(height - Self.chartChrome, 60), 320), reference: bestCup)
                    .padding(.horizontal, 4)
            }
        }
    }
}

private struct LiveSteps: View {
    let session: BrewSession

    var body: some View {
        StepsStrip(steps: session.recipe.steps, current: session.currentStepIndex).equatable()
    }
}

/// The steps while brewing: spread over the whole width when they fit, otherwise scrolling along.
private struct StepsStrip: View, Equatable {
    let steps: [RecipeStep]
    let current: Int?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { stepChips(fill: true) }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { stepChips(fill: false) }
                        .padding(.horizontal, 2)
                }
                .onChange(of: current) { _, newValue in
                    if let newValue { withAnimation { proxy.scrollTo(newValue, anchor: .center) } }
                }
            }
        }
    }

    private func stepChips(fill: Bool) -> some View {
        ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
            StepChip(step: step, state: chipState(index), fill: fill).id(index)
        }
    }

    private func chipState(_ index: Int) -> StepChip.State {
        let current = current ?? -1
        if index < current { return .done }
        if index == current { return .current }
        return .upcoming
    }
}

// MARK: - Recipe text

/// Whether today's amounts differ from the ones the recipe (and its notes) was written with.
enum RecipeAdjustment {
    static func isAdjusted(dose: Double, recipeDose: Double) -> Bool {
        recipeDose > 0 && abs(dose - recipeDose) > 0.05
    }
}

/// Under the instruction: its amount follows today's dose.
private struct AdjustedBadge: View {
    let dose: Double

    var body: some View {
        Label(tr("Adjusted to your {dose}", ["dose": dose.grams1]), systemImage: "slider.horizontal.3")
            .font(.caption2.weight(.bold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.accentColor.opacity(0.16), in: Capsule())
    }
}

/// The recipe's own words, set apart as a quote so they aren't mistaken for the instruction.
private struct RecipeNote: View {
    let text: String
    let dose: Double
    let recipeDose: Double

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Capsule().fill(Color.secondary.opacity(0.35)).frame(width: 2)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                Text(text).font(.footnote).italic().foregroundStyle(.secondary).lineLimit(3)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        RecipeAdjustment.isAdjusted(dose: dose, recipeDose: recipeDose)
            ? tr("Recipe text, for {dose}", ["dose": recipeDose.grams1]) : tr("Recipe text")
    }
}

// MARK: - Active step card

private struct ActiveStepCard: View {
    let session: BrewSession
    let recipeDose: Double
    @State private var splashes = 0

    var body: some View {
        let recipe = session.recipe
        let currentIndex = session.currentStepIndex
        let next = session.nextStepIndex.map { recipe.steps[$0] }
        // In the seconds before the next pour the scale already tracks its target,
        // so the instruction shows that pour too instead of the finished one.
        let upcomingIndex = session.activePourIndex.flatMap { index in
            index > (currentIndex ?? -1) ? index : nil
        }
        let current = (upcomingIndex ?? currentIndex).map { recipe.steps[$0] }

        Card {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    if upcomingIndex != nil, let remaining = session.timeToNextStep {
                        Text(tr("UP NEXT · IN {seconds} S", ["seconds": max(Int(remaining.rounded(.up)), 0)]))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.accentColor)
                            .monospacedDigit()
                    }
                    if let current {
                        Label(current.headline, systemImage: current.kind.symbol)
                            .font(.title2.bold())
                            .minimumScaleFactor(0.8)
                        if RecipeAdjustment.isAdjusted(dose: recipe.dose, recipeDose: recipeDose), current.kind.isPour {
                            AdjustedBadge(dose: recipe.dose)
                        }
                        if let valve = current.valve {
                            Text(tr(valve == .open ? "Valve open" : "Valve closed"))
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background((valve == .open ? Color.green : Color.orange).opacity(0.18), in: Capsule())
                        }
                        if let note = current.shownNote {
                            RecipeNote(text: note, dose: recipe.dose, recipeDose: recipeDose)
                        }
                    }
                    if let current, isPouring(current) {
                        HStack(spacing: 10) {
                            PourPattern(style: current.pourStyle)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(current.pourStyle.label).font(.subheadline.weight(.semibold))
                                if session.usesScale, let target = session.activeTarget { pourStatus(target: target) }
                            }
                        }
                    } else if session.usesScale, let target = session.activeTarget {
                        pourStatus(target: target)
                    }
                }
                Spacer(minLength: 0)
                carafe(next: next)
            }
        }
        .overlay(alignment: .top) { StartLights(state: lights).padding(.horizontal, 20).padding(.top, 5) }
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(flashColor, lineWidth: session.flash == nil ? 0 : 3)
        )
        .animation(.easeOut(duration: 0.3), value: session.flash)
        .onChange(of: session.flash) { _, flash in
            if flash == .target { splashes += 1 }
        }
    }

    /// 3-2-1 before a step. An espresso runs by itself.
    private var lights: StartLightState {
        session.isEspresso || session.phase != .brewing ? StartLightState() : session.recipe.startLights(session.elapsed)
    }

    /// Water should be running (or in a moment): then the card shows how to pour.
    private func isPouring(_ step: RecipeStep) -> Bool {
        guard session.phase == .brewing, !session.isEspresso, step.kind.isPour else { return false }
        guard session.usesScale, let target = session.activeTarget else { return session.recipe.isPourTime(session.elapsed) }
        return session.weight < target - session.pingLead
    }

    private func carafe(next: RecipeStep?) -> some View {
        let overtime = next == nil ? session.elapsed - session.recipe.targetTime : nil
        let time = session.timeToNextStep.map { $0.rounded(.up).mmss }
            ?? overtime.map { $0 >= 0 ? "+\($0.mmss)" : (-$0).rounded(.up).mmss }
        return CarafeView(level: level, flow: session.usesScale && session.phase == .brewing ? session.flowRate : 0,
                          color: carafeColor,
                          hurry: (session.timeToNextStep ?? 99) <= 5,
                          count: lights.count,
                          time: time, timeIsOver: (overtime ?? -1) >= 0,
                          label: next.map { shortLabel($0) } ?? tr(session.isEspresso ? "Yield" : "Drawdown"),
                          splash: splashes)
    }

    /// How full: the current pour on the scale. Without a scale, how far the brew is along.
    private var level: Double {
        guard session.usesScale else {
            return session.recipe.targetTime > 0 ? session.elapsed / session.recipe.targetTime : 0
        }
        guard let target = session.activeTarget else {
            return session.recipe.water > 0 ? session.weight / session.recipe.water : 0
        }
        return (session.weight - session.activePourBase) / max(target - session.activePourBase, 1)
    }

    private var carafeColor: Color {
        guard session.usesScale, let target = session.activeTarget else { return .accentColor }
        if session.overpour != nil { return .orange }
        return session.weight >= target - session.pingLead ? .green : .accentColor
    }

    private var flashColor: Color {
        switch session.flash {
        case .target: return .green
        case .nextStep: return .accentColor
        case .finish: return AccentChoice.flowColor
        default: return .clear
        }
    }

    @ViewBuilder
    private func pourStatus(target: Double) -> some View {
        if let over = session.overpour {
            Label(tr("Over by {grams} g", ["grams": Int(over.rounded())]), systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)
        } else if session.weight >= target - session.pingLead {
            Label(tr("Target reached, stop pouring"), systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.green)
        } else {
            Text(tr("{grams} g to go", ["grams": Int((target - session.weight).rounded())]))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private func shortLabel(_ step: RecipeStep) -> String {
        if step.kind.isPour, let target = step.target { return "→ \(Int(target)) g" }
        return step.kind.title
    }
}

/// The recipe's steps before the brew, one below the other: time, what to do and the note. The rows share the height
/// that is left on the screen; a long recipe scrolls inside the card.
private struct RecipePlan: View {
    let steps: [RecipeStep]
    let dose: Double
    let recipeDose: Double
    private static let padding: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            VStack(alignment: .leading, spacing: 8) {
                // Only with room for steps below it.
                if RecipeAdjustment.isAdjusted(dose: dose, recipeDose: recipeDose), proxy.size.height >= 110 {
                    Label(tr("Amounts adjusted to your {dose}. The small text under a step was written for {recipeDose}.",
                             ["dose": dose.grams1, "recipeDose": recipeDose.grams1]),
                          systemImage: "slider.horizontal.3")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                        .padding(.horizontal, 4)
                }
                rows
            }
        }
    }

    private var rows: some View {
        GeometryReader { proxy in
            let row = max((proxy.size.height - 2 * Self.padding) / CGFloat(max(steps.count, 1)), 46)
            // Hardly any room (small phone, espresso with its checklist): better nothing than half a row.
            if proxy.size.height >= 60, !steps.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                            planRow(step, first: index == 0, last: index == steps.count - 1, tall: row >= 62)
                                .frame(height: row)
                        }
                    }
                    .padding(.vertical, Self.padding)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
    }

    private func planRow(_ step: RecipeStep, first: Bool, last: Bool, tall: Bool) -> some View {
        HStack(spacing: 12) {
            // The icons sit on one line from the first step to the last.
            ZStack {
                VStack(spacing: 0) {
                    Rectangle().fill(first ? Color.clear : Color.accentColor.opacity(0.3))
                    Rectangle().fill(last ? Color.clear : Color.accentColor.opacity(0.3))
                }
                .frame(width: 2)
                Image(systemName: step.kind.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 34, height: 34)
                    .background(Color.accentColor.opacity(0.18), in: Circle())
                    .background(Color(.secondarySystemGroupedBackground), in: Circle())
            }
            .frame(width: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.headline).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                if tall, let note = step.shownNote {
                    Text(note).font(.caption).italic().foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            Text(step.time.mmss)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
    }
}

private struct StepChip: View {
    enum State { case done, current, upcoming }
    let step: RecipeStep
    let state: State
    /// Share the width of the row equally with the other steps.
    var fill = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: state == .done ? "checkmark.circle.fill" : step.kind.symbol)
                .foregroundStyle(state == .done ? Color.green : (state == .current ? Color.accentColor : Color.secondary))
            VStack(alignment: .leading, spacing: 0) {
                Text(step.time.mmss).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).monospacedDigit()
                Text(step.kind.isPour ? "\(Int(step.target ?? 0)) g" : step.kind.title)
                    .font(.caption.weight(.semibold))
            }
        }
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: fill ? .infinity : nil)
        .background(state == .current ? Color.accentColor.opacity(0.15) : Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(state == .current ? Color.accentColor : .clear, lineWidth: 1.5))
        .opacity(state == .done ? 0.6 : 1)
    }
}

private struct PulsingDrop: View {
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.accentColor.opacity(0.2))
                .frame(width: 56, height: 56)
                .scaleEffect(pulse ? 1.25 : 0.9)
                .opacity(pulse ? 0.2 : 0.8)
            Image(systemName: "drop.fill")
                .font(.title)
                .foregroundStyle(Color.accentColor)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

/// GaggiMate refused to start because of a warning (e.g. low water): ask whether to start anyway.
private struct MachineWarningAlert: ViewModifier {
    @Environment(MachineManager.self) private var machine

    func body(content: Content) -> some View {
        content.alert(tr("The machine reports a warning"), isPresented: isPresented) {
            Button(tr("Start anyway"), role: .destructive) { machine.startShot(ignoreWarnings: true) }
            Button(tr("Cancel"), role: .cancel) { machine.dismissStartWarning() }
        } message: {
            Text(tr("GaggiMate didn't start the shot ({warnings}). Check the machine first.",
                    ["warnings": machine.startBlockedBy.joined(separator: ", ")]))
        }
    }

    private var isPresented: Binding<Bool> {
        Binding(get: { !machine.startBlockedBy.isEmpty },
                set: { if !$0 && !machine.startBlockedBy.isEmpty { machine.dismissStartWarning() } })
    }
}


/// Ends the brew when held for `holdDuration`: a red fill runs across while it is held, letting go early cancels.
struct StopButton: View {
    static let holdDuration: Double = 1.5

    let title: String
    let action: () -> Void
    @State private var holding = false
    @State private var progress: CGFloat = 0
    @State private var ending = false

    var body: some View {
        Label(ending ? tr("Ending…") : (holding ? tr("Keep holding…") : title), systemImage: "stop.fill")
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .background {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.green.gradient)
                        Rectangle().fill(Color.red.gradient)
                            .frame(width: geo.size.width * (ending ? 1 : progress))
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .foregroundStyle(.white)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .onLongPressGesture(minimumDuration: Self.holdDuration, maximumDistance: 40) {
                guard !ending else { return }
                ending = true
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                action()
            } onPressingChanged: { pressing in
                guard !ending else { return }
                holding = pressing
                if pressing {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.linear(duration: Self.holdDuration)) { progress = 1 }
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { progress = 0 }
                }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { guard !ending else { return }; ending = true; action() }
            .padding(.bottom, 4)
    }
}
