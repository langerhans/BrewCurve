import SwiftUI
import SwiftData

extension MachineManager {
    /// "Off", "Connecting…", "Connected · 93.3 °C", "Not reachable".
    var stateText: String {
        switch state {
        case .off: return tr("Off")
        case .connecting: return tr("Connecting…")
        case .connected:
            if let temperature = status.temperature { return tr("Connected · {temp} °C", ["temp": num1(temperature)]) }
            return tr("Connected")
        case .unreachable: return tr("Not reachable")
        }
    }
}

/// Settings: a short list of topics, each with a one-line summary; every topic opens its own page.
struct SettingsView: View {
    var showsDone = false
    @Environment(\.dismiss) private var dismiss
    @Environment(ScaleManager.self) private var scale
    @Environment(MachineManager.self) private var machine
    @AppStorage(SettingsKey.autoStopShot) private var autoStopShot = true
    @AppStorage(SettingsKey.pressureFocus) private var pressureFocus = PressureFocusMode.automatic
    @AppStorage(SettingsKey.powerPlug) private var powerPlug = PlugKind.none
    @AppStorage(SettingsKey.powerAutoOff) private var powerAutoOff = 0.0
    @AppStorage(SettingsKey.soundEnabled) private var soundEnabled = true
    @AppStorage(SettingsKey.voicePrompts) private var voicePrompts = false
    @AppStorage(SettingsKey.accentColor) private var accent = AccentChoice.copper
    @AppStorage(SettingsKey.appearance) private var appearance = AppearanceMode.system

    /// "3.3.2 (274)": the build number tells two builds of the same version apart.
    private static let version: String = {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        guard let build = info?["CFBundleVersion"] as? String else { return version }
        return "\(version) (\(build))"
    }()

    var body: some View {
        List {
            // On the first page, so it's found without knowing the app's current language.
            Section(tr("Language")) {
                // The app root follows the stored language and builds every screen again (see BrewCurveApp).
                Picker(tr("Language"), selection: Binding(get: { Lang.current }, set: { Lang.pick($0) })) {
                    ForEach(Lang.supported, id: \.self) { Text(Lang.name($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("settings.language")
            }
            Section {
                SettingsLink(title: tr("Scale"), symbol: "scalemass",
                             summary: "\(scale.model.defaultName) · \(scale.isDemo ? tr("Demo") : scale.state.label)") {
                    SettingsScaleView()
                }
            }
            Section(tr("Espresso")) {
                SettingsLink(title: tr("Machine"), symbol: "cup.and.saucer",
                             summary: machine.kind == .none ? tr("Not connected") : "\(machine.kind.displayName) · \(machine.stateText)") {
                    SettingsMachineView()
                }
                SettingsLink(title: tr("Shot"), symbol: "timer",
                             summary: tr(autoStopShot ? "Stops at the yield" : "No auto-stop") + " · "
                                + tr("Pressure view: {mode}", ["mode": pressureFocus.title])) {
                    SettingsShotView()
                }
                SettingsLink(title: tr("Power & smart plug"), symbol: "powerplug", summary: powerSummary) {
                    SettingsPowerView()
                }
            }
            Section(tr("Brewing|section")) {
                SettingsLink(title: tr("Brew assistant"), symbol: "bell", summary: tr("Pings, rinsing, weighing, refractometer")) {
                    SettingsBrewView()
                }
                SettingsLink(title: tr("Sound, haptics & voice"), symbol: "speaker.wave.2",
                             summary: tr(soundEnabled ? "Sounds on" : "Sounds off") + " · " + tr(voicePrompts ? "Voice on" : "Voice off")) {
                    SettingsSoundView()
                }
            }
            Section {
                SettingsLink(title: tr("Appearance"), symbol: "paintpalette",
                             summary: "\(accent.title) · \(appearance.title)") {
                    SettingsAppearanceView()
                }
                SettingsLink(title: tr("Recipes, backup & data"), symbol: "externaldrive",
                             summary: tr(Features.askAI ? "Online recipes, backup, Claude" : "Online recipes, backup")) {
                    SettingsDataView()
                }
            }
            Section {
                LabeledContent(tr("Version"), value: Self.version)
                if let notes = WhatsNew.load(), !notes.ios.isEmpty {
                    NavigationLink(tr("What's new")) { WhatsNewView(notes: notes).navigationBarTitleDisplayMode(.inline) }
                }
            } header: {
                Text(tr("About"))
            } footer: {
                Text(privacyNote)
            }
        }
        .navigationTitle(tr("Settings"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsDone {
                ToolbarItem(placement: .confirmationAction) { Button(tr("Done")) { dismiss() } }
            }
        }
    }

    private var privacyNote: String {
        if RecipeFeed.feedURL == nil {
            return tr(Features.askAI
                ? "BrewCurve has no account, no analytics and no network access of its own. Everything stays on this device, unless you turn on Git backup or ask Claude about a bean."
                : "BrewCurve has no account, no analytics and no network access of its own. Everything stays on this device, unless you turn on Git backup.")
        }
        return tr(Features.askAI
            ? "BrewCurve has no account and no analytics. Its own network access is downloading the recipe list. Everything else stays on this device, unless you turn on Git backup or ask Claude about a bean."
            : "BrewCurve has no account and no analytics. Its own network access is downloading the recipe list. Everything else stays on this device, unless you turn on Git backup.")
    }

    private var powerSummary: String {
        guard [.gaggimate, .demo].contains(machine.kind) else { return tr("For GaggiMate") }
        let plug = powerPlug == .none ? tr("No smart plug") : tr("Plug: {name}", ["name": powerPlug.title])
        return powerAutoOff > 0 ? plug + " · " + tr("Auto-off {n} min", ["n": Int(powerAutoOff / 60)]) : plug
    }
}

/// One row of the Settings list: icon, title, one line of what is set.
private struct SettingsLink<Destination: View>: View {
    let title: String
    let symbol: String
    var summary: String?
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: 12) {
                IconTile(symbol: symbol, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if let summary {
                        Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
    }
}

// MARK: - Scale

struct SettingsScaleView: View {
    @Environment(ScaleManager.self) private var scale
    @State private var showScale = false

    var body: some View {
        @Bindable var scale = scale
        Form {
            Section {
                Button { showScale = true } label: {
                    LabeledContent(scale.model.defaultName, value: scale.isDemo ? tr("Demo") : scale.state.label)
                }
                Toggle(tr("Demo scale (simulated pours)"), isOn: $scale.isDemo)
            } footer: {
                Text(tr("A scale connected to GaggiMate can stay there: BrewCurve then reads the weight from the machine."))
            }
        }
        .navigationTitle(tr("Scale"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showScale) { ScaleConnectSheet() }
    }
}

// MARK: - Machine

/// Which machine BrewCurve connects to and how. `showsDone` when it opens as its own sheet (the gear on the machine card).
struct SettingsMachineView: View {
    var showsDone = false
    @Environment(\.dismiss) private var dismiss
    @Environment(MachineManager.self) private var machine
    @Environment(\.espressoSetup) private var espressoSetup
    @Query(sort: \Equipment.name) private var equipment: [Equipment]
    @State private var machineHost = MachineManager.shared.host

    var body: some View {
        @Bindable var machine = machine
        @Bindable var espressoSetup = espressoSetup
        let machines = equipment.filter { $0.type == .brewer && $0.method == .espresso }
        Form {
            Section {
                // The espresso machine from Gear, saved with each shot.
                if !machines.isEmpty {
                    Picker(tr("Your machine"), selection: $espressoSetup.brewerID) {
                        Text(tr("None")).tag(UUID?.none)
                        ForEach(machines, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
                Picker(tr("Connection"), selection: $machine.kind) {
                    ForEach(MachineKind.allCases) { Text($0.displayName).tag($0) }
                }
                if machine.kind == .gaggimate {
                    HStack {
                        Text(tr("Address"))
                        TextField("gaggimate.local", text: $machineHost)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit { if gaggiMateURL(host: machineHost) != nil { machine.host = machineHost } }
                    }
                    if gaggiMateURL(host: machineHost) == nil {
                        Text(tr("Enter a host name like gaggimate.local or an IP address like 192.168.1.20."))
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                if machine.kind == .decent { DecentMachineRow() }
                if machine.kind == .laMarzocco { LaMarzoccoAccountRow() }
                if machine.kind != .none {
                    LabeledContent(tr("Status"), value: machine.stateText)
                }
                if machine.kind.capabilities.contains(.profiles) && machine.kind != .demo {
                    MachineProfileImportRow()
                }
            } footer: {
                Text(connectionHelp)
            }

            // GaggiMate measures the pressure itself; the sensor is for machines BrewCurve can't connect to.
            if !machine.readsPressure {
                Section {
                    PressureMonitorRow()
                } header: {
                    Text(tr("Pressure sensor"))
                } footer: {
                    Text(tr("For a machine BrewCurve can't connect to: a BOOKOO Espresso Monitor over Bluetooth."))
                }
            }
        }
        .navigationTitle(tr("Machine"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsDone {
                ToolbarItem(placement: .confirmationAction) { Button(tr("Done")) { dismiss() } }
            }
        }
        .onDisappear { if machine.host != machineHost, gaggiMateURL(host: machineHost) != nil { machine.host = machineHost } }
    }

    /// One short sentence about the selected connection.
    private var connectionHelp: String {
        switch machine.kind {
        case .gaggimate:
            return tr("Over your Wi-Fi: pressure, temperature and flow, starting the shot, modes, profiles as recipes. Use the address from GaggiMate's web interface.")
        case .laMarzocco:
            return tr("Through your La Marzocco account and their servers (opt-in): follows the shot, shows the boiler, switches the machine on or to standby and changes the brew temperature.")
        case .decent:
            return tr("Over Bluetooth: pressure, temperature and flow, starting the shot (not with a group head controller) and modes.")
        case .demo:
            return tr("A simulated machine for trying things out.")
        case .none:
            return tr("BrewCurve connects one machine at a time. Without one it times the shot with your scale.")
        }
    }
}

// MARK: - Shot

struct SettingsShotView: View {
    @Environment(MachineManager.self) private var machine
    @AppStorage(SettingsKey.autoStopShot) private var autoStopShot = true
    @AppStorage(SettingsKey.shotStopLag) private var shotStopLag = 1.0
    @AppStorage(SettingsKey.shotStopLearn) private var shotStopLearn = true
    @AppStorage(SettingsKey.pressureFocus) private var pressureFocus = PressureFocusMode.automatic
    @AppStorage(SettingsKey.landscapeChart) private var landscapeChart = true
    @AppStorage(SettingsKey.steamAfterShot) private var steamAfterShot = SteamAfterShot.ask
    @AppStorage(SettingsKey.milkTiming) private var milkTiming = MilkTiming.after
    @State private var learnedLags = StopLagLearner.all()

    var body: some View {
        Form {
            Section {
                Toggle(tr("Stop at the target yield"), isOn: $autoStopShot)
                if autoStopShot {
                    Toggle(tr("Learn the stop lead"), isOn: $shotStopLearn)
                    if shotStopLearn {
                        let learned = learnedLags[StopLagLearner.key(machine: machine.kind, scaleOnMachine: false)]
                            ?? learnedLags[StopLagLearner.key(machine: machine.kind, scaleOnMachine: true)]
                        if let learned {
                            LabeledContent(tr("Stop lead"),
                                           value: tr(learned.shots == 1 ? "{lag} s · learned from {n} shot" : "{lag} s · learned from {n} shots",
                                                     ["lag": num1(learned.lag), "n": learned.shots]))
                            Button(tr("Start learning again"), role: .destructive) {
                                StopLagLearner.reset()
                                learnedLags = [:]
                            }
                        } else {
                            LabeledContent(tr("Stop lead"), value: tr("{lag} s · learns from your next shot", ["lag": num1(shotStopLag)]))
                        }
                    } else {
                        VStack(alignment: .leading) {
                            Text(tr("Stop lead {lag} s", ["lag": num1(shotStopLag)]))
                            Slider(value: $shotStopLag, in: 0.5...2.5, step: 0.1)
                        }
                    }
                }
            } header: {
                Text(tr("Stop at the yield"))
            } footer: {
                Text(tr("BrewCurve stops the shot when the weight plus the flow times the lead reaches the yield. Learning measures what still drips in after each stop it made and moves the lead halfway towards the right value, per machine and scale."))
            }
            .onAppear { learnedLags = StopLagLearner.all() }

            Section {
                Picker(tr("Pressure view"), selection: $pressureFocus) {
                    ForEach(PressureFocusMode.allCases) { Text($0.title).tag($0) }
                }
                Toggle(tr("Landscape chart"), isOn: $landscapeChart)
            } header: {
                Text(tr("Live screen"))
            } footer: {
                Text(tr("Pressure view: Automatic shows the big pressure number and graph while a pressure sensor is connected, Always also with the machine's own pressure. Landscape chart: a button on the live chart, and turning the phone, show it full screen."))
            }

            Section {
                Picker(tr("Weigh the milk"), selection: $milkTiming) {
                    ForEach(MilkTiming.allCases) { Text($0.title).tag($0) }
                }
            } header: {
                Text(tr("Milk drink"))
            } footer: {
                Text(tr("Before the shot: the milk step comes first (pitcher on the scale, pour to the recipe's amount), then the shot. After the shot: the machine heats up for steam while you weigh the milk."))
            }

            if machine.kind == .gaggimate || machine.kind == .demo {
                Section {
                    Picker(tr("After an espresso"), selection: $steamAfterShot) {
                        ForEach(SteamAfterShot.allCases) { Text($0.title).tag($0) }
                    }
                } header: {
                    Text(tr("After the shot"))
                } footer: {
                    Text(tr("Switch the machine off, ask, or leave it on. A milk drink (switch on the Brew tab, or milk in the recipe) goes to steam after the shot and weighs the milk."))
                }
            }
        }
        .navigationTitle(tr("Shot"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Power and smart plug

struct SettingsPowerView: View {
    @Environment(MachineManager.self) private var machine
    @AppStorage(SettingsKey.powerPlug) private var powerPlug = PlugKind.none
    @AppStorage(SettingsKey.powerShortcutOn) private var shortcutOn = "Machine on"
    @AppStorage(SettingsKey.powerShortcutOff) private var shortcutOff = "Machine off"
    @AppStorage(SettingsKey.powerPlugOffInStandby) private var plugOffInStandby = true
    @AppStorage(SettingsKey.powerCountdown) private var powerCountdown = 30.0
    @AppStorage(SettingsKey.powerAutoOff) private var powerAutoOff = 0.0

    var body: some View {
        Form {
            if machine.kind == .gaggimate || machine.kind == .demo {
                Section {
                    Picker(tr("Smart plug"), selection: $powerPlug) {
                        ForEach(PlugKind.allCases) { Text($0.title).tag($0) }
                    }
                    if powerPlug == .shortcuts {
                        LabeledContent(tr("Shortcut to switch on")) {
                            TextField("Machine on", text: $shortcutOn).multilineTextAlignment(.trailing)
                        }
                        LabeledContent(tr("Shortcut to switch off")) {
                            TextField("Machine off", text: $shortcutOff).multilineTextAlignment(.trailing)
                        }
                        HStack {
                            Button(tr("Test on")) { ShortcutPlug.test(name: shortcutOn, done: .on) }
                            Spacer()
                            Button(tr("Test off")) { ShortcutPlug.test(name: shortcutOff, done: .off) }
                        }
                        .buttonStyle(.borderless)
                        Toggle(tr("Plug off in standby"), isOn: $plugOffInStandby)
                        if plugOffInStandby {
                            Picker(tr("Plug off after"), selection: $powerCountdown) {
                                Text(tr("Right away")).tag(0.0)
                                Text(tr("{n} s", ["n": 30])).tag(30.0)
                                Text(tr("{n} min", ["n": 2])).tag(120.0)
                                Text(tr("{n} min", ["n": 5])).tag(300.0)
                            }
                        }
                    }
                } header: {
                    Text(tr("Smart plug"))
                } footer: {
                    Text(tr("Make two shortcuts in the Shortcuts app that switch the plug on and off (from Home, Home Assistant or the plug's app) and enter their names. The Shortcuts app opens for a moment when BrewCurve runs one. When the machine goes to standby, the plug goes off after the time you set, with a Cancel button."))
                }
                Section {
                    Picker(tr("Auto-off"), selection: $powerAutoOff) {
                        Text(tr("Never")).tag(0.0)
                        Text(tr("{n} min", ["n": 15])).tag(900.0)
                        Text(tr("{n} min", ["n": 30])).tag(1800.0)
                        Text(tr("{n} min", ["n": 60])).tag(3600.0)
                    }
                } footer: {
                    Text(tr("Puts the machine into standby after that long without a shot. The plug and auto-off only work while BrewCurve is open: a locked phone can't switch anything."))
                }
            } else {
                Section {
                    Text(tr("Switching the machine off and on, the smart plug and auto-off are available for GaggiMate. Choose it under Machine."))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(tr("Power & smart plug"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Brew assistant

struct SettingsBrewView: View {
    @AppStorage(SettingsKey.autoStartThreshold) private var autoStartThreshold = 1.5
    @AppStorage(SettingsKey.pingLeadMode) private var pingLeadMode = PingLeadMode.auto.rawValue
    @AppStorage(SettingsKey.pingLeadGrams) private var pingLeadGrams = 3.0
    @AppStorage(SettingsKey.reactionTime) private var reactionTime = 0.6
    @AppStorage(SettingsKey.countdownTicks) private var countdownTicks = false
    @AppStorage(SettingsKey.valveCountdown) private var valveCountdown = true
    @AppStorage(SettingsKey.weighBeansFirst) private var weighBeansFirst = true
    @AppStorage(SettingsKey.rinsePaper) private var rinsePaper = true
    @AppStorage(SettingsKey.finishPing) private var finishPing = true
    @AppStorage(SettingsKey.keepAwake) private var keepAwake = true
    @AppStorage(SettingsKey.reviewReminder) private var reviewReminder = 30
    @AppStorage(SettingsKey.refractometer) private var refractometer = false
    @AppStorage(SettingsKey.dailyBean) private var dailyBean = true

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading) {
                    Text(tr("Auto-start at {n} g", ["n": num1(autoStartThreshold)]))
                    Slider(value: $autoStartThreshold, in: 0.5...5, step: 0.5)
                }
                Picker(tr("Ping buffer"), selection: $pingLeadMode) {
                    ForEach(PingLeadMode.allCases) { Text($0.title).tag($0.rawValue) }
                }
                if pingLeadMode == PingLeadMode.fixed.rawValue {
                    Stepper(tr("Ping {n} g before target", ["n": Int(pingLeadGrams)]), value: $pingLeadGrams, in: 0...15)
                } else {
                    VStack(alignment: .leading) {
                        Text(tr("Reaction time {n} s", ["n": num1(reactionTime)]))
                        Slider(value: $reactionTime, in: 0.2...1.5, step: 0.1)
                    }
                }
            } header: {
                Text(tr("Pours"))
            } footer: {
                Text(tr("Automatic buffer = your pour rate × reaction time + 1 g, so you hear the ping early enough to stop on target. Raise the reaction time if you often overpour."))
            }

            Section {
                Toggle(tr("3-2-1 ticks before each step"), isOn: $countdownTicks)
                if !countdownTicks {
                    Toggle(tr("3-2-1 ticks before opening or closing the valve"), isOn: $valveCountdown)
                }
                Toggle(tr("Chime at target brew time"), isOn: $finishPing)
            } header: {
                Text(tr("Cues"))
            } footer: {
                Text(tr("Valve ticks (Hario Switch) count down to the moment you open or close the valve."))
            }

            Section {
                Toggle(tr("Weigh the beans first"), isOn: $weighBeansFirst)
                Toggle(tr("Rinse the paper"), isOn: $rinsePaper)
                Toggle(tr("Keep screen on while brewing"), isOn: $keepAwake)
            } header: {
                Text(tr("Steps"))
            } footer: {
                Text(tr("With a scale connected, a brew can start by weighing the beans (you can skip it)."))
            }

            Section {
                Toggle(tr("Suggest beans for today"), isOn: $dailyBean)
            } header: {
                Text(tr("Beans"))
            } footer: {
                Text(tr("On the Brew tab and when you choose beans: what is ready to drink, a change from the last cups, almost empty, decaf in the evening."))
            }

            Section {
                Picker(tr("Remind me to review"), selection: $reviewReminder) {
                    ForEach(ReviewReminder.choices, id: \.self) { Text(ReviewReminder.title(minutes: $0)).tag($0) }
                }
                .accessibilityIdentifier("settings.reviewReminder")
            } header: {
                Text(tr("Review"))
            } footer: {
                Text(tr("A notification after the brew if you haven't rated it yet. Tap it to open the brew."))
            }

            Section {
                Toggle(tr("I have a refractometer"), isOn: $refractometer)
                    .accessibilityIdentifier("settings.refractometer")
            } header: {
                Text(tr("Extraction"))
            } footer: {
                Text(tr("Adds a field for the TDS reading to each brew, the extraction to the stats and a calculator to the tools."))
            }
        }
        .navigationTitle(tr("Brew assistant"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Sound, haptics and voice

struct SettingsAppearanceView: View {
    @AppStorage(SettingsKey.accentColor) private var accent = AccentChoice.copper
    @AppStorage(SettingsKey.appearance) private var appearance = AppearanceMode.system
    @AppStorage(SettingsKey.seasonal) private var seasonal = true
    @AppStorage(SettingsKey.seasonTheme) private var seasonTheme = ""
    @AppStorage(SettingsKey.seasonHats) private var seasonHats = true
    @AppStorage(SettingsKey.seasonFalling) private var seasonFalling = true
    @AppStorage(SettingsKey.seasonTaps) private var seasonTaps = true

    var body: some View {
        Form {
            Section(tr("Accent color")) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 14) {
                    ForEach(AccentChoice.allCases) { choice in
                        Button { accent = choice } label: {
                            Circle().fill(choice.color)
                                .frame(width: 38, height: 38)
                                .overlay {
                                    if accent == choice { Image(systemName: "checkmark").font(.footnote.bold()).foregroundStyle(.white) }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(choice.title)
                        .accessibilityAddTraits(accent == choice ? .isSelected : [])
                    }
                }
                .padding(.vertical, 6)
            }
            Section(tr("Appearance")) {
                Picker(tr("Appearance"), selection: $appearance) {
                    ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            seasonSection
        }
        .navigationTitle(tr("Appearance"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var seasonSection: some View {
        Section {
            Toggle(tr("Seasonal look"), isOn: $seasonal.animation()).accessibilityIdentifier("settings.seasonal")
            if seasonal {
                Toggle(tr("Hats on the titles"), isOn: $seasonHats)
                Toggle(tr("Snow, leaves and petals"), isOn: $seasonFalling)
                Toggle(tr("Surprise when you tap a title"), isOn: $seasonTaps)
                Picker(tr("Show"), selection: $seasonTheme) {
                    Text(tr("By date")).tag("")
                    ForEach(Season.allCases) { Text($0.look.title).tag($0.rawValue) }
                }
            }
        } header: {
            Text(tr("Seasons and feasts"))
        } footer: {
            if let season = Season(rawValue: seasonTheme) {
                Text(tr("Stays on {season} until you choose By date. It normally shows {when}.",
                        ["season": season.look.title, "when": season.look.when]))
            } else {
                Text(tr("Dresses the app up for the time of year and its feasts, Easter and carnival included. Never while you brew."))
            }
        }
    }
}

struct SettingsSoundView: View {
    @AppStorage(SettingsKey.soundEnabled) private var soundEnabled = true
    @AppStorage(SettingsKey.hapticsEnabled) private var hapticsEnabled = true
    @AppStorage(SettingsKey.soundVolume) private var soundVolume = 0.8
    @AppStorage(SettingsKey.soundTheme) private var soundTheme = SoundTheme.chime
    @AppStorage(SettingsKey.silentModeSound) private var silentModeSound = true
    @AppStorage(SettingsKey.voicePrompts) private var voicePrompts = false
    @AppStorage(SettingsKey.voicePreview) private var voicePreview = true

    var body: some View {
        Form {
            Section(tr("Sound & haptics")) {
                Toggle(tr("Sounds"), isOn: $soundEnabled)
                if soundEnabled {
                    Picker(tr("Sound"), selection: $soundTheme) {
                        ForEach(SoundTheme.allCases) { Text($0.title).tag($0) }
                    }
                    // Plays the new sound right away.
                    .onChange(of: soundTheme) {
                        SoundPlayer.shared.prepare()
                        SoundPlayer.shared.play(.nextStep)
                    }
                    VStack(alignment: .leading) {
                        Text(tr("Volume"))
                        Slider(value: $soundVolume, in: 0.1...1)
                    }
                    Toggle(tr("Play in silent mode"), isOn: $silentModeSound)
                        .onChange(of: silentModeSound) { SoundPlayer.shared.prepare() }
                }
                Toggle(tr("Haptics"), isOn: $hapticsEnabled)
                HStack {
                    testButton(tr("Target"), .target)
                    testButton(tr("Next step"), .nextStep)
                    testButton(tr("Finish"), .finish)
                }
            }

            Section {
                Toggle(tr("Spoken step prompts"), isOn: $voicePrompts)
                if voicePrompts {
                    Toggle(tr("Announce the next step ahead"), isOn: $voicePreview)
                    Button(tr("Test voice")) {
                        SoundPlayer.shared.prepare()
                        VoicePrompter.shared.say(StepAnnouncement.text(for: RecipeStep(kind: .bloom, time: 0, target: 45, note: nil)), delay: 0)
                    }
                }
            } header: {
                Text(tr("Voice"))
            } footer: {
                Text(tr("Reads each step out loud, e.g. \"Pour to 150 grams.\" With the next step ahead: \"Next, pour to 250 grams.\" {n} seconds before it. Uses the volume and silent-mode setting above.",
                        ["n": Int(StepAnnouncement.leadTime)]))
            }
        }
        .navigationTitle(tr("Sound, haptics & voice"))
        .navigationBarTitleDisplayMode(.inline)
        // The sound test buttons start the audio engine, which would keep the app awake in the background.
        .onDisappear { SoundPlayer.shared.stop() }
    }

    private func testButton(_ title: String, _ cue: BrewCue) -> some View {
        Button(title) {
            SoundPlayer.shared.prepare()
            SoundPlayer.shared.cue(cue)
        }
        .buttonStyle(.bordered)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Recipes, backup and data

struct SettingsDataView: View {
    @AppStorage(SettingsKey.onlineRecipes) private var onlineRecipes = true
    private let feed = RecipeFeed.shared

    var body: some View {
        Form {
            if RecipeFeed.feedURL != nil {
                Section {
                    Toggle(tr("Online recipe updates"), isOn: $onlineRecipes)
                    if onlineRecipes {
                        LabeledContent(tr("Last checked"),
                                       value: feed.lastSync?.formatted(.relative(presentation: .named).locale(Lang.locale)) ?? tr("Never"))
                        Button {
                            Task { await feed.syncIfNeeded(force: true) }
                        } label: {
                            HStack {
                                Text(tr("Check now"))
                                if feed.isSyncing { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(feed.isSyncing)
                        if let error = feed.lastError {
                            Text(error).font(.caption).foregroundStyle(.secondary)
                        } else if let result = feed.lastResult, !feed.isSyncing {
                            Label(result, systemImage: feed.foundNew ? "sparkles" : "checkmark.circle")
                                .font(.subheadline)
                                .foregroundStyle(feed.foundNew ? Color.accentColor : Color.secondary)
                        }
                    }
                } header: {
                    Text(tr("Recipes"))
                } footer: {
                    Text(tr("BrewCurve checks for new and updated recipes every few hours. Your own recipes are never changed."))
                }
            }

            BackupSection()

            if Features.askAI { AISettingsSection() }
        }
        .navigationTitle(tr("Recipes, backup & data"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
