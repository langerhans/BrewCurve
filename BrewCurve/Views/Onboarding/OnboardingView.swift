import SwiftUI
import SwiftData

/// First-launch setup assistant: what you brew → brewer → espresso machine → filter → grinder → beans → scale, then
/// optionally the guided tour of the Brew tab (`AppTour`). Every step is optional;
/// the machine step only shows when an espresso machine was picked, the filter step only for pour-over brewers.
struct OnboardingView: View {
    /// Called when the assistant is finished or skipped; true = show the guided tour of the Brew tab next.
    var onFinish: (_ showTour: Bool) -> Void
    /// Called when the user only wants to use the scale for now.
    var onJustWeigh: () -> Void

    enum Step: Int, CaseIterable {
        case welcome, goals, brewer, machine, filter, grinder, beans, scale, done
        static let questions: [Step] = [.goals, .brewer, .machine, .filter, .grinder, .beans, .scale]
    }

    @Environment(\.modelContext) private var context
    @Environment(BrewSetup.self) private var setup
    @Environment(\.espressoSetup) private var espressoSetup
    @Environment(ScaleManager.self) private var scale
    @Environment(MachineManager.self) private var machine
    @Query private var equipment: [Equipment]

    @State private var step: Step = .welcome
    /// What you want to brew: pour-over, espresso or both. Shapes the brewer list, the Brew tab's mode and the tour.
    @AppStorage(SettingsKey.refractometer) private var refractometer = false
    @State private var brewsPourOver = false
    @State private var brewsEspresso = false
    @State private var showTour = true
    @State private var forward = true

    // Choices (preset names, in tap order: the first one becomes the default)
    @State private var brewers: [String] = []
    @State private var filters: [String] = []
    @State private var grinder: String?
    @State private var customGrinderName = ""
    @State private var customGrinderUnit: GrindUnit = .clicks
    @State private var grindValue: Double?
    @State private var grindText = ""
    @State private var beanName = ""
    @State private var roaster = ""
    @State private var roastLevel: RoastLevel = .light
    @State private var knowsRoastDate = false
    @State private var roastDate = Date()
    @FocusState private var focused: Bool
    @State private var machineHost = MachineManager.shared.host
    @State private var showDecent = false
    @State private var showLaMarzocco = false

    private static let customGrinderKey = "__custom__"
    private let brewerPresets = EquipmentPreset.all.filter { $0.type == .brewer }
    private let filterPresets = EquipmentPreset.filters
    private let grinderPresets = EquipmentPreset.grinders

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if step != .welcome { topBar }
                ZStack {
                    content
                        .id(step)
                        .transition(.asymmetric(
                            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if step != .welcome { bottomBar }
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .animation(.spring(duration: 0.35), value: step)
            .toolbar(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(tr("Done")) { focused = false }
                }
            }
        }
    }

    // MARK: Navigation

    private func go(to next: Step) {
        focused = false
        forward = next.rawValue > step.rawValue
        step = next
        Haptics.tap()
    }

    private func advance() {
        if step == .machine { applyMachineHost() }
        if step == .done {
            finish(tour: showTour)
        } else if let next = neighbour(after: step) {
            go(to: next)
        }
    }

    private var chosenEspressoMachines: [EquipmentPreset] {
        brewers.compactMap { name in brewerPresets.first { $0.name == name } }.filter { $0.method == .espresso }
    }

    /// Steps that make sense for the brewers picked: the machine step only with an espresso machine,
    /// the filter step not when only espresso machines were picked.
    private func isRelevant(_ candidate: Step) -> Bool {
        switch candidate {
        case .machine: return !chosenEspressoMachines.isEmpty
        case .filter: return brewers.isEmpty || chosenEspressoMachines.count < brewers.count
        default: return true
        }
    }

    private func neighbour(after current: Step) -> Step? {
        var next = Step(rawValue: current.rawValue + 1)
        while let candidate = next, !isRelevant(candidate) { next = Step(rawValue: candidate.rawValue + 1) }
        return next
    }

    private func neighbour(before current: Step) -> Step? {
        var previous = Step(rawValue: current.rawValue - 1)
        while let candidate = previous, !isRelevant(candidate) { previous = Step(rawValue: candidate.rawValue - 1) }
        return previous
    }

    private var hasChoice: Bool {
        switch step {
        case .goals: return brewsPourOver || brewsEspresso
        case .brewer: return !brewers.isEmpty
        case .filter: return !filters.isEmpty
        case .grinder:
            if grinder == Self.customGrinderKey { return !customGrinderName.sanitized(maxLength: 80).isEmpty }
            return grinder != nil
        case .beans: return !beanName.sanitized(maxLength: 80).isEmpty
        case .machine: return machine.kind != .none
        default: return true
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                if step == .machine { applyMachineHost() }
                if let previous = neighbour(before: step) { go(to: previous) }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.headline)
                    .frame(width: 36, height: 36)
                    .background(Color(.tertiarySystemFill), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Back"))
            Spacer()
            HStack(spacing: 6) {
                ForEach(Step.questions.filter(isRelevant), id: \.self) { question in
                    Capsule()
                        .fill(question.rawValue <= step.rawValue ? Color.accentColor : Color(.tertiarySystemFill))
                        .frame(width: question == step ? 22 : 8, height: 8)
                }
            }
            .animation(.spring(duration: 0.3), value: step)
            Spacer()
            Button(tr("Skip")) { finish(tour: false) }
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .frame(minWidth: 44, alignment: .trailing)
                .accessibilityIdentifier("onboarding.skipAll")
                .opacity(step == .done ? 0 : 1)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Button(action: advance) {
                Text(primaryTitle)
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(hasChoice ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color(.tertiarySystemFill)),
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .foregroundStyle(hasChoice ? Color.white : Color.primary)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("onboarding.next")
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    private var primaryTitle: String {
        switch step {
        case .beans: return tr(hasChoice ? "Continue" : "Add beans later")
        case .scale: return tr("Continue")
        case .done: return tr("Start brewing")
        default: return tr(hasChoice ? "Continue" : "Skip this step")
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch step {
        case .welcome: welcome
        case .goals: goalsStep
        case .brewer: brewerStep
        case .machine: machineStep
        case .filter: filterStep
        case .grinder: grinderStep
        case .beans: beansStep
        case .scale: scaleStep
        case .done: doneStep
        }
    }

    private var welcome: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 10)
            Image("Logo")
                .resizable()
                .frame(width: 112, height: 112)
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                Text(tr("Welcome to BrewCurve")).font(.largeTitle.bold())
                Text(tr("Brew better pour-overs with live guidance from your scale and simple tips after every cup."))
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 18) {
                feature("drop.fill", tr("Guided pours"), tr("Soft pings tell you when to stop and when the next pour starts."))
                feature("chart.xyaxis.line", tr("Every brew logged"), tr("Pour curve, grind, beans and how it tasted."))
                feature("wand.and.stars", tr("Tips for your gear"), tr("“Grind 2 clicks finer” instead of guesswork."))
            }
            .padding(.top, 6)
            Spacer(minLength: 10)
            VStack(spacing: 12) {
                Button { go(to: .goals) } label: {
                    VStack(spacing: 2) {
                        Text(tr("Set up my gear")).font(.headline)
                        Text(tr("About 1 minute")).font(.caption).opacity(0.85)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("onboarding.start")

                Button {
                    UserDefaults.standard.set(true, forKey: SettingsKey.onboardingDone)
                    onJustWeigh()
                } label: {
                    Label(tr("Skip, just use the scale"), systemImage: "scalemass")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .accessibilityIdentifier("onboarding.justWeigh")

                Text(tr("You can run the setup any time from the Gear tab."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
    }

    private func feature(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            IconTile(symbol: symbol, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func header(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.title.bold())
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Goals

    private var goalsStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header(tr("What do you want to brew?"), tr("Pick one or both. BrewCurve sets up the Brew tab and the next questions for it."))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    SelectableTile(title: tr("Pour-over"), subtitle: tr("V60, Switch, flat bottom: guided pours with the scale"),
                                   symbol: "drop.fill", isSelected: brewsPourOver) {
                        brewsPourOver.toggle()
                        Haptics.tap()
                    }
                    SelectableTile(title: tr("Espresso"), subtitle: tr("Shots with the scale, live pressure from smart machines"),
                                   symbol: "cup.and.saucer.fill", isSelected: brewsEspresso) {
                        brewsEspresso.toggle()
                        Haptics.tap()
                    }
                }
                Toggle(isOn: $refractometer) {
                    HStack(spacing: 12) {
                        IconTile(symbol: "drop.degreesign", size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("I have a refractometer")).font(.subheadline.weight(.semibold))
                            Text(tr("Adds the TDS reading and extraction")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .tint(.accentColor)
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityIdentifier("onboarding.refractometer")
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("Either way you get")).font(.headline)
                    feature("list.bullet.rectangle.portrait.fill", tr("A journal"), tr("Every brew with its curve, grind, beans and rating."))
                    feature("leaf.fill", tr("Your beans"), tr("How much is left, rest days and which brews were best."))
                    feature("wand.and.stars", tr("Tips after every cup"), tr("Rate the taste, get the next step for your grinder."))
                }
                .padding(.top, 6)
            }
            .padding()
        }
    }

    // MARK: Brewer

    private var brewerStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header(tr("What do you brew with?"), tr("Pick one or more. The first one becomes your default."))
                // Only what you said you brew (both when you skipped that question).
                let both = brewsPourOver == brewsEspresso
                if both || brewsPourOver {
                    SectionHeader(title: tr("Pour-over"))
                    brewerGrid(brewerPresets.filter { $0.method != .espresso })
                }
                if both || brewsEspresso {
                    SectionHeader(title: tr("Espresso machines"))
                    brewerGrid(brewerPresets.filter { $0.method == .espresso })
                }
            }
            .padding()
        }
    }

    private func brewerGrid(_ presets: [EquipmentPreset]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(presets) { preset in
                let index = brewers.firstIndex(of: preset.name)
                SelectableTile(title: preset.name,
                               subtitle: preset.method?.displayName ?? "",
                               symbol: preset.method?.symbol ?? "cup.and.saucer",
                               isSelected: index != nil,
                               badge: index == 0 && brewers.count > 1 ? tr("Default") : nil) {
                    toggle(preset.name, in: &brewers)
                }
            }
        }
    }

    // MARK: Espresso machine

    private var machineStep: some View {
        @Bindable var machine = machine
        let names = chosenEspressoMachines.map(\.name)
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header(tr("Connect your espresso machine"),
                       tr("BrewCurve can record pressure, temperature and the shot from these machines. Yours isn't listed? Skip: the scale times the shot."))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(MachineKind.connectable + [.demo, .none]) { kind in
                        SelectableTile(title: kind == .none ? tr("Not connected") : kind.displayName,
                                       subtitle: kind.connectionNote,
                                       symbol: kind.symbol,
                                       isSelected: machine.kind == kind,
                                       badge: names.contains { MachineKind.suggested(forBrewerNamed: $0) == kind } ? tr("Yours") : nil) {
                            applyMachineHost()
                            machine.kind = kind
                            Haptics.tap()
                        }
                    }
                }
                machineConnection
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $showDecent) { DecentConnectSheet() }
        .sheet(isPresented: $showLaMarzocco) { LaMarzoccoAccountSheet() }
        .onAppear {
            // Preselect the connection that fits the machine picked on the previous page.
            if machine.kind == .none, let kind = names.lazy.compactMap(MachineKind.suggested(forBrewerNamed:)).first {
                machine.kind = kind
            }
        }
    }

    @ViewBuilder
    private var machineConnection: some View {
        switch machine.kind {
        case .gaggimate:
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text(tr("Address of your GaggiMate")).font(.subheadline.weight(.semibold))
                    TextField("gaggimate.local", text: $machineHost)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused)
                        .onSubmit(applyMachineHost)
                        .padding(10)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityIdentifier("onboarding.machineHost")
                    if gaggiMateURL(host: machineHost) == nil {
                        Text(tr("Enter a host name like gaggimate.local or an IP address like 192.168.1.20."))
                            .font(.caption).foregroundStyle(.red)
                    } else {
                        Text(tr("Use the address from GaggiMate's web interface. Phone and machine need the same Wi-Fi."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    machineStatus
                }
            }
        case .decent:
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Button { showDecent = true } label: {
                        Label(machine.decent.hasSavedMachine ? tr("Paired: {name}", ["name": machine.decent.connectedName ?? "DE1"]) : tr("Find my DE1"),
                              systemImage: "antenna.radiowaves.left.and.right")
                            .font(.subheadline.weight(.semibold))
                    }
                    Text(tr("Switch the DE1 on and close the Decent tablet app: the DE1 talks to one app at a time."))
                        .font(.caption).foregroundStyle(.secondary)
                    machineStatus
                }
            }
        case .laMarzocco:
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Button { showLaMarzocco = true } label: {
                        Label(machine.laMarzocco.signedInAs == nil ? tr("Sign in to La Marzocco")
                              : (machine.laMarzocco.machine?.name ?? tr("Choose your machine")),
                              systemImage: "person.crop.circle")
                            .font(.subheadline.weight(.semibold))
                    }
                    Text(tr("Uses your La Marzocco account through their servers. Your login stays in this phone's Keychain."))
                        .font(.caption).foregroundStyle(.secondary)
                    machineStatus
                }
            }
        case .demo:
            Label(tr("The demo machine simulates shots so you can try everything."), systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary)
        case .none:
            Label(tr("You can connect a machine any time in Settings → Machine."), systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var machineStatus: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(machine.isConnected ? Color.green : (machine.state == .connecting ? Color.orange : Color.secondary))
                .frame(width: 8, height: 8)
            Text(machineStatusText).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var machineStatusText: String {
        switch machine.state {
        case .off: return tr("Not connected")
        case .connecting: return tr("Connecting…")
        case .connected:
            if let temperature = machine.status.temperature { return tr("Connected · {temp} °C", ["temp": num1(temperature)]) }
            return tr("Connected")
        case .unreachable: return machine.notice ?? tr("Not reachable yet. You can finish and connect later.")
        }
    }

    /// Saves the typed GaggiMate address (it's applied when leaving the field or the page, not on every key).
    private func applyMachineHost() {
        guard machine.kind == .gaggimate, machine.host != machineHost, gaggiMateURL(host: machineHost) != nil else { return }
        machine.host = machineHost
    }

    // MARK: Filter

    private var filterStep: some View {
        let shapes = Set(brewers.compactMap { name in brewerPresets.first { $0.name == name }?.shape })
        let matching = shapes.isEmpty ? filterPresets : filterPresets.filter { $0.shape.map(shapes.contains) ?? true }
        let others = shapes.isEmpty ? [] : filterPresets.filter { !matching.contains($0) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header(tr("Which filter papers do you use?"),
                       tr("Paper flow speed changes drawdown time, so BrewCurve uses it in your tips."))
                if !shapes.isEmpty { SectionHeader(title: tr("Fits your brewer")) }
                filterGrid(matching)
                if !others.isEmpty {
                    SectionHeader(title: tr("Other papers"))
                    filterGrid(others)
                }
            }
            .padding()
        }
    }

    private func filterGrid(_ presets: [EquipmentPreset]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(presets) { preset in
                let index = filters.firstIndex(of: preset.name)
                SelectableTile(title: preset.name,
                               subtitle: filterSubtitle(preset),
                               symbol: flowSymbol(preset.flow),
                               isSelected: index != nil,
                               badge: index == 0 && filters.count > 1 ? tr("Default") : nil) {
                    toggle(preset.name, in: &filters)
                }
            }
        }
    }

    private func filterSubtitle(_ preset: EquipmentPreset) -> String {
        var parts: [String] = []
        switch preset.flow {
        case .fast: parts.append(tr("Fast flow"))
        case .medium: parts.append(tr("Medium flow"))
        case .slow: parts.append(tr("Slow flow"))
        case nil: break
        }
        switch preset.idealRoast {
        case .light: parts.append(tr("light roasts"))
        case .mediumLight: parts.append(tr("medium-light roasts"))
        case .medium: parts.append(tr("medium roasts"))
        case .mediumDark: parts.append(tr("medium-dark roasts"))
        case .dark: parts.append(tr("dark roasts"))
        case nil: break
        }
        return parts.joined(separator: " · ")
    }

    private func flowSymbol(_ flow: FilterFlow?) -> String {
        switch flow {
        case .fast: return "hare.fill"
        case .slow: return "tortoise.fill"
        default: return "gauge.with.dots.needle.50percent"
        }
    }

    // MARK: Grinder

    private var selectedGrinderSpec: GrinderSpec? {
        if grinder == Self.customGrinderKey { return Self.spec(for: customGrinderUnit) }
        return grinderPresets.first { $0.name == grinder }?.grinder
    }

    static func spec(for unit: GrindUnit) -> GrinderSpec {
        switch unit {
        case .clicks: return GrinderSpec(unit: .clicks, step: 1, adjustStep: 2)
        case .numbers: return GrinderSpec(unit: .numbers, step: 1, adjustStep: 1)
        case .dial: return GrinderSpec(unit: .dial, step: 0.1, adjustStep: 0.2)
        case .microns: return GrinderSpec(unit: .microns, step: 10, adjustStep: 50)
        }
    }

    private var grinderStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header(tr("Which grinder do you use?"),
                       tr("BrewCurve learns your grinder's scale, so tips can say exactly how many clicks to change."))
                VStack(spacing: 0) {
                    ForEach(grinderPresets) { preset in
                        grinderRow(name: preset.name, detail: preset.grinder.map(grinderDetail) ?? "", key: preset.name)
                        Divider().padding(.leading, 52)
                    }
                    grinderRow(name: tr("Other grinder"), detail: tr("Type its name and how its setting works"), key: Self.customGrinderKey)
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                if grinder == Self.customGrinderKey {
                    Card {
                        VStack(alignment: .leading, spacing: 12) {
                            TextField(tr("Grinder name"), text: $customGrinderName)
                                .textFieldStyle(.roundedBorder)
                                .focused($focused)
                                .accessibilityIdentifier("onboarding.customGrinder")
                            Picker(tr("Setting"), selection: $customGrinderUnit) {
                                Text(GrindUnit.clicks.displayName).tag(GrindUnit.clicks)
                                Text(GrindUnit.numbers.displayName).tag(GrindUnit.numbers)
                                Text(GrindUnit.dial.displayName).tag(GrindUnit.dial)
                            }
                            .pickerStyle(.segmented)
                            Text(tr("You can fine-tune step sizes later in Gear."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            if let spec = selectedGrinderSpec {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("Your usual pour-over setting (optional)"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    GrindInputView(spec: spec, value: $grindValue, text: $grindText, recommendation: nil,
                                   focus: $focused, fieldIdentifier: "onboarding.grind")
                }
                .padding(14)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.horizontal)
                .padding(.top, 6)
            }
        }
    }

    private func grinderDetail(_ spec: GrinderSpec) -> String {
        spec.rangeNote.isEmpty ? spec.unit.displayName
            : spec.unit.displayName + " · " + tr("pour-over {range}", ["range": spec.shownRange])
    }

    private func grinderRow(name: String, detail: String, key: String) -> some View {
        Button {
            if grinder != key { grindValue = nil }
            grinder = grinder == key ? nil : key
            Haptics.tap()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: grinder == key ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(grinder == key ? Color.accentColor : Color.secondary.opacity(0.5))
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.body.weight(.medium)).foregroundStyle(.primary)
                    if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("row.\(name)")
    }

    // MARK: Beans

    private var beansStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header(tr("Got a bag of beans open?"),
                       tr("Optional. Roast level and roast date help BrewCurve explain sour or flat cups. You can also add beans after a brew."))
                Card {
                    VStack(alignment: .leading, spacing: 14) {
                        TextField(tr("Coffee name, e.g. Ethiopia Guji"), text: $beanName)
                            .textFieldStyle(.roundedBorder)
                            .focused($focused)
                            .accessibilityIdentifier("onboarding.beanName")
                        TextField(tr("Roaster (optional)"), text: $roaster)
                            .textFieldStyle(.roundedBorder)
                            .focused($focused)
                        Text(tr("Roast level")).font(.subheadline.weight(.semibold))
                        FlowLayout(spacing: 8) {
                            ForEach(RoastLevel.allCases) { level in
                                Button {
                                    roastLevel = level
                                    Haptics.tap()
                                } label: {
                                    Chip(title: level.displayName, isSelected: roastLevel == level)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Toggle(tr("I know the roast date"), isOn: $knowsRoastDate)
                        if knowsRoastDate {
                            DatePicker(tr("Roasted on"), selection: $roastDate, in: ...Date(), displayedComponents: .date)
                                .environment(\.locale, Lang.locale)
                        }
                    }
                }
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: Scale

    private var scaleStep: some View {
        @Bindable var scale = scale
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header(tr("Connect your scale"),
                       tr("BrewCurve works with Bluetooth scales (BOOKOO Themis Mini, Timemore Black Mirror Dot). Switch it on and tap below. No scale? The timer works on its own."))
                ScaleStatusCard()
                Card {
                    Toggle(isOn: $scale.isDemo) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr("Demo scale")).font(.body.weight(.medium))
                            Text(tr("Simulated pours to try BrewCurve without a scale")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Label(tr("You can connect any time from the Brew tab."), systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
    }

    // MARK: Done

    private var doneStep: some View {
        ScrollView {
            VStack(spacing: 22) {
                ZStack {
                    Circle().fill(Color.green.gradient).frame(width: 96, height: 96)
                    Image(systemName: "checkmark").font(.system(size: 42, weight: .bold)).foregroundStyle(.white)
                }
                .padding(.top, 20)
                VStack(spacing: 6) {
                    Text(tr("You're all set")).font(.largeTitle.bold())
                    Text(tr("Change anything later in the Gear and Beans tabs."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Card {
                    VStack(spacing: 14) {
                        summaryRow(tr("Brewer"), "cup.and.saucer.fill", brewers.first)
                        if !chosenEspressoMachines.isEmpty {
                            summaryRow(tr("Machine"), "cup.and.heat.waves.fill",
                                       machine.kind == .none ? nil : (machine.isConnected ? tr("{machine} · connected", ["machine": machine.displayName]) : machine.displayName))
                        }
                        summaryRow(tr("Filter"), "doc.fill", filters.first)
                        summaryRow(tr("Grinder"), "gearshape.2.fill", grinderSummary)
                        summaryRow(tr("Beans"), "leaf.fill", beanName.sanitized(maxLength: 80).isEmpty ? nil : beanName)
                        summaryRow(tr("Scale"), "scalemass.fill", scale.isReady ? scale.displayName : tr("Timer only for now"))
                    }
                }
                Card {
                    Toggle(isOn: $showTour) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label(tr("Show me around"), systemImage: "hand.point.up.left.fill").font(.headline)
                            Text(tr("A short tour of the Brew tab: what each part does, step by step."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .tint(.accentColor)
                    .accessibilityIdentifier("onboarding.tour")
                }
            }
            .padding()
        }
    }

    private var grinderSummary: String? {
        guard let grinder else { return nil }
        let name = grinder == Self.customGrinderKey ? customGrinderName : grinder
        guard !name.isEmpty else { return nil }
        if let value = grindValue, let spec = selectedGrinderSpec { return "\(name) · \(spec.format(value))" }
        return name
    }

    private func summaryRow(_ title: String, _ symbol: String, _ value: String?) -> some View {
        HStack {
            Label(title, systemImage: symbol).foregroundStyle(.secondary)
            Spacer()
            Text(value ?? tr("Skipped"))
                .foregroundStyle(value == nil ? Color.secondary : Color.primary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .font(.subheadline)
    }

    // MARK: Helpers

    private func toggle(_ name: String, in list: inout [String]) {
        if let index = list.firstIndex(of: name) {
            list.remove(at: index)
        } else {
            list.append(name)
        }
        Haptics.tap()
    }

    /// Saves the choices (reusing gear that already exists) and selects them for the next brew.
    private func finish(tour: Bool) {
        var byName: [String: Equipment] = [:]
        for item in equipment where byName[item.name] == nil { byName[item.name] = item }

        func ensure(_ preset: EquipmentPreset) -> Equipment {
            if let existing = byName[preset.name] { return existing }
            let item = preset.makeEquipment()
            context.insert(item)
            byName[preset.name] = item
            return item
        }

        let chosenBrewers = brewers.compactMap { name in brewerPresets.first { $0.name == name } }.map(ensure)
        // Pour-over and espresso each remember their own brewer.
        if let first = chosenBrewers.first(where: { !$0.isEspressoMachine }) { setup.brewerID = first.id }
        if let first = chosenBrewers.first(where: \.isEspressoMachine) { espressoSetup.brewerID = first.id }

        let chosenFilters = filters.compactMap { name in filterPresets.first { $0.name == name } }.map(ensure)
        if let first = chosenFilters.first { setup.filterID = first.id }

        var grinderItem: Equipment?
        if grinder == Self.customGrinderKey {
            let name = customGrinderName.sanitized(maxLength: InputLimits.maxNameLength)
            if !name.isEmpty {
                let item = byName[name] ?? Equipment(name: name, type: .grinder, grinder: Self.spec(for: customGrinderUnit))
                if byName[name] == nil { context.insert(item) }
                grinderItem = item
            }
        } else if let grinder, let preset = grinderPresets.first(where: { $0.name == grinder }) {
            grinderItem = ensure(preset)
        }
        if let grinderItem { setup.grinderID = grinderItem.id }

        let name = beanName.sanitized(maxLength: InputLimits.maxNameLength)
        if !name.isEmpty {
            let bean = Bean(name: name, roaster: roaster.sanitized(maxLength: InputLimits.maxNameLength))
            bean.roastLevel = roastLevel
            bean.roastDate = knowsRoastDate ? min(roastDate, Date()) : nil
            context.insert(bean)
            setup.beanID = bean.id
        }

        // Pin after bean + grinder are set, so the typed setting isn't replaced by a history recommendation.
        if grinderItem != nil, let grindValue, grindValue.isFinite {
            setup.pinGrind(grindValue.clamped(0, 10_000))
        }

        try? context.save()
        // The Brew tab opens on what you brew: espresso only when that's all you picked.
        if brewsEspresso != brewsPourOver {
            let mode: BrewMode = brewsEspresso ? .espresso : .filter
            UserDefaults.standard.set(mode.rawValue, forKey: SettingsKey.brewMode)
        } else if brewers.first.flatMap({ name in brewerPresets.first { $0.name == name } })?.method == .espresso {
            UserDefaults.standard.set(BrewMode.espresso.rawValue, forKey: SettingsKey.brewMode)
        }
        UserDefaults.standard.set(true, forKey: SettingsKey.onboardingDone)
        onFinish(tour)
    }
}

/// Large tappable card used in the setup assistant.
struct SelectableTile: View {
    let title: String
    let subtitle: String
    let symbol: String
    let isSelected: Bool
    var badge: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: symbol)
                        .font(.title2)
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    Spacer()
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.4))
                }
                Spacer(minLength: 0)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                HStack(spacing: 6) {
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    if let badge {
                        Text(badge)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.18), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tile.\(title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
