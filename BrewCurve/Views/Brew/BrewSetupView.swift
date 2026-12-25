import SwiftUI
import SwiftData

struct BrewConfig: Identifiable {
    let id = UUID()
    let recipe: Recipe
    /// The dose the recipe was written for; its notes still name those amounts.
    var recipeDose: Double = 0
    let dose: Double
    /// Can still be changed on the live screen until the pour, like the grind.
    var waterTemp: Double
    let bean: Bean?
    let brewer: Equipment?
    let grinder: Equipment?
    let filter: Equipment?
    var water: Equipment? = nil
    var grindValue: Double?
    var grindText: String

    /// The brewer to draw: the chosen one, or the kind the recipe is for.
    var brewerMethod: BrewMethod { brewer?.method ?? recipe.method }

    /// Its name, nil for a recipe for any pour-over without a brewer chosen.
    var brewerLabel: String? {
        if let name = brewer?.name, !name.isEmpty { return name }
        return recipe.method == .universal ? nil : recipe.method.displayName
    }
}

/// The Brew tab: a Filter | Espresso switch at the top, each mode with its own remembered setup.
struct BrewSetupView: View {
    @Environment(BrewSetup.self) private var pourOverSetup
    @Environment(\.espressoSetup) private var espressoSetup
    @AppStorage(SettingsKey.brewMode) private var modeRaw = BrewMode.filter.rawValue
    @Environment(AppRouter.self) private var router
    @Environment(ScaleManager.self) private var scale

    var body: some View {
        let mode = BrewMode(rawValue: modeRaw) ?? .filter
        NavigationStack {
            // Both modes stay built, so switching only cross-fades (no rebuild of the screen, no wait).
            // Below this point `BrewSetup` is that mode's setup (recipe picker included).
            ZStack {
                screen(.filter, active: mode)
                screen(.espresso, active: mode)
            }
            .animation(.easeInOut(duration: 0.25), value: mode)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    CapsuleSwitch(options: [CapsuleOption(value: BrewMode.filter.rawValue, title: tr("Filter"), symbol: "drop.fill"),
                                            CapsuleOption(value: BrewMode.espresso.rawValue, title: tr("Espresso"), symbol: "cup.and.saucer.fill")],
                                  selection: $modeRaw, commitDelay: 0,
                                  // The scale's weight widens the button on the left: icons only, so they don't overlap.
                                  compact: scale.isReady)
                        .animation(.snappy, value: scale.isReady)
                        .accessibilityIdentifier("brew.mode")
                        .tourAnchor("brew.mode")
                }
            }
        }
        // "Brew this" from a recipe pushed here (recipe picker → details): rebuilt, so it starts from the first screen.
        .id(router.brewStackID)
        .onAppear {
            if BrewSetup.moveEspressoRecipe(from: pourOverSetup, to: espressoSetup) { modeRaw = BrewMode.espresso.rawValue }
        }
    }

    /// One mode's screen: the shown one in front, the other faded out a little to its side, not tappable.
    private func screen(_ screenMode: BrewMode, active mode: BrewMode) -> some View {
        let isActive = screenMode == mode
        return SetupScreen(mode: screenMode, isActive: isActive)
            .environment(screenMode == .espresso ? espressoSetup : pourOverSetup)
            .opacity(isActive ? 1 : 0)
            .offset(x: isActive ? 0 : (screenMode == .espresso ? 30 : -30))
            .allowsHitTesting(isActive)
            .accessibilityHidden(!isActive)
    }
}

private struct SetupScreen: View {
    let mode: BrewMode
    /// The mode shown; the other one stays built behind it (toolbar, widget start and focus only for this one).
    var isActive = true

    @Environment(BrewSetup.self) private var setup
    @Environment(ScaleManager.self) private var scale
    @Environment(MachineManager.self) private var machine
    @Environment(AppRouter.self) private var router
    @AppStorage(SettingsKey.setupBannerDismissed) private var setupBannerDismissed = false
    @Query(filter: #Predicate<Bean> { !$0.isArchived }, sort: \Bean.createdAt, order: .reverse) private var beans: [Bean]
    @Query(sort: \Equipment.name) private var equipment: [Equipment]
    @Query(sort: \Brew.date, order: .reverse) private var brews: [Brew]
    /// The first tip from the last cup of the selected bean.
    @State private var lastTip: Suggestion?

    @State private var activeBrew: BrewConfig?
    @State private var showNewBean = false
    @State private var showSettings = false
    @State private var showMachineSettings = false
    @State private var showPresets = false
    @FocusState private var grindFocused: Bool

    /// Espresso lists only espresso machines, Filter only the other brewers (V60, Switch, …).
    private var brewers: [Equipment] {
        equipment.filter { $0.type == .brewer && ($0.method == .espresso) == espresso }
    }
    private var grinders: [Equipment] { equipment.filter { $0.type == .grinder } }
    private var filters: [Equipment] { equipment.filter { $0.type == .filter } }
    private var waters: [Equipment] { equipment.filter { $0.type == .water } }
    private var selectedGrinder: Equipment? { grinders.first { $0.id == setup.grinderID } }
    private var selectedBean: Bean? { beans.first { $0.id == setup.beanID } }

    // The seasonal look and the bag for today.
    @ActiveSeason private var season
    private var wish: String? { $season }
    @AppStorage(SettingsKey.dailyBean) private var suggestsBeans = true
    @AppStorage(SettingsKey.dailyBeanDone) private var suggestionDone = ""
    @State private var picks: [DailyBean.Pick] = []

    private var cupsToday: Int { brews.prefix(20).filter { Calendar.current.isDateInToday($0.date) }.count }

    /// Empty once one was taken or dismissed (until the next cup or day), or when the best one is chosen already.
    private var suggestions: [(bean: Bean, reasons: [String])] {
        guard suggestsBeans, suggestionDone != DailyBean.moment(cupsToday: cupsToday, now: Date()),
              let best = picks.first, best.id != setup.beanID else { return [] }
        return picks.prefix(5).compactMap { pick in beans.first { $0.id == pick.id }.map { (bean: $0, reasons: pick.reasons) } }
    }

    @ViewBuilder
    private var suggestionCard: some View {
        let suggestions = suggestions
        if !suggestions.isEmpty {
            DailyBeanCard(picks: suggestions, onPick: { bean in
                setup.beanID = bean.id
                finishSuggestion()
            }, onDismiss: finishSuggestion)
            .transition(.scale(scale: 0.94).combined(with: .opacity))
        }
    }

    private func finishSuggestion() {
        Haptics.tap()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            suggestionDone = DailyBean.moment(cupsToday: cupsToday, now: Date())
        }
    }

    /// Changes whenever another bag could fit better: a cup, the shelf, the hour.
    private var suggestionKey: String {
        let shelf = beans.map { "\($0.id)\(Int($0.remaining))" }.joined()
        return "\(suggestsBeans)\(brews.count)\(Calendar.current.component(.hour, from: Date()))\(shelf)"
    }

    private var recommendation: GrindRecommendation? {
        GrindRecommender.recommend(beanID: setup.beanID, grinder: selectedGrinder, recipeID: setup.recipe.id, brews: brews)
    }

    // Split into parts: as one expression the body is too complex for the type checker.
    private var espresso: Bool { mode == .espresso }

    var body: some View {
        observingSetup(presentingSheets(screen))
    }

    private var screen: some View {
        ScrollView {
            VStack(spacing: 18) {
                greeting
                if equipment.isEmpty && !setupBannerDismissed { setupBanner }
                suggestionCard
                if espresso {
                    // Two cards: the machine's live state, then everything set for this shot (recipe and profile,
                    // dose and yield, milk, beans, grind, scale).
                    MachineCard { showMachineSettings = true }
                        .tourAnchor("brew.machine", active: isActive)
                    shotCard
                } else {
                    // The same two cards for filter: the scale's live state, then everything set for this brew.
                    ScaleCard()
                        .tourAnchor("brew.scaleCard", active: isActive)
                    brewCard
                }
                Color.clear.frame(height: 80)
            }
            .padding(.horizontal)
            .padding(.top, 8)
        }
        .background {
            ZStack {
                Color(.systemGroupedBackground)
                SeasonFalling(isActive: isActive && activeBrew == nil && router.cover == nil)
            }
            .ignoresSafeArea()
        }
        .navigationTitle(tr("Brew"))
        // Inline: the Filter | Espresso switch takes the title's place. A large title would be drawn over the cards
        // (two scroll views sit behind the bar, so it can't collapse with them).
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isActive { toolbarItems }
        }
        .safeAreaInset(edge: .bottom) { startButton }
    }

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
            ToolbarItem(placement: .topBarLeading) {
                ScaleToolbarButton { router.present(.quickWeigh) }
                    .tourAnchor("brew.scale")
                    .accessibilityIdentifier("brew.quickWeigh")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel(tr("Settings"))
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(tr("Done")) { grindFocused = false }
            }
    }

    private func presentingSheets(_ content: some View) -> some View {
        content
            .sheet(isPresented: $showNewBean) {
                NavigationStack {
                    BeanEditorView(bean: nil) { bean in setup.beanID = bean.id }
                }
                .appTint()
            }
            .sheet(isPresented: $showMachineSettings) {
                NavigationStack { SettingsMachineView(showsDone: true) }.appTint()
            }
            .sheet(isPresented: $showSettings) {
                NavigationStack { SettingsView(showsDone: true) }.appTint()
            }
            .sheet(isPresented: $showPresets) {
                NavigationStack { PresetPickerView() }.appTint()
            }
            .fullScreenCover(item: $activeBrew) { config in
                BrewSessionView(config: config).appTint()
            }
    }

    private func observingSetup(_ content: some View) -> some View {
        observingSelection(observingGear(content))
    }

    /// Keeps the selected brewer, grinder and filter valid when gear is added or deleted.
    private func observingGear(_ content: some View) -> some View {
        content
            .onChange(of: grinders.map(\.id), reconciler(\.grinderID))
            .onChange(of: brewers.map(\.id), reconciler(\.brewerID))
            .onChange(of: filters.map(\.id), reconciler(\.filterID))
            .onChange(of: waters.map(\.id)) { _, ids in
                if let id = setup.waterID, !ids.contains(id) { setup.waterID = nil }
            }
    }

    private func observingSelection(_ content: some View) -> some View {
        content
            .onChange(of: suggestionKey, initial: true) {
                picks = suggestsBeans ? DailyBean.picks(beans: beans, brews: brews, espresso: espresso) : []
            }
            .onChange(of: setup.beanID, applyRecommendation)
            .onChange(of: setup.grinderID, restoreGrind)
            .onChange(of: setup.recipe.id, applyRecommendation)
            .onChange(of: setup.recipe.id) { selectBrewer(for: setup.recipe.method) }
            .onAppear {
                if setup.grindValue == nil { restoreGrind() }
                // A brewer of the other mode (e.g. a V60 carried over to espresso) gives way to this mode's first.
                if let id = setup.brewerID, !brewers.contains(where: { $0.id == id }) { setup.brewerID = brewers.first?.id }
                if setup.brewerID == nil, let first = brewers.first { setup.brewerID = first.id }
                startIfRequested()
            }
            .onChange(of: router.startBrewRequested) { startIfRequested() }
            .onChange(of: isActive) { _, active in if active { startIfRequested() } else { grindFocused = false } }
    }

    /// A recipe for another brewer (a V60 recipe while the Switch is selected) selects a brewer of that kind,
    /// if you have one. Recipes for any pour-over keep the brewer.
    private func selectBrewer(for method: BrewMethod) {
        guard method != .universal else { return }
        let current = brewers.first { $0.id == setup.brewerID }
        if current?.method == method { return }
        if let match = brewers.first(where: { $0.method == method }) { setup.brewerID = match.id }
    }

    /// The widgets' "Brew" (brewlog://start) starts the brew with what's set up here.
    private func startIfRequested() {
        guard isActive, router.startBrewRequested else { return }
        router.startBrewRequested = false
        guard activeBrew == nil, router.cover == nil else { return }
        // Let the tab switch settle before the brew screen slides up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { if activeBrew == nil { startBrew() } }
    }

    private func reconciler(_ keyPath: ReferenceWritableKeyPath<BrewSetup, UUID?>) -> ([UUID], [UUID]) -> Void {
        { previous, ids in
            var selection = setup[keyPath: keyPath]
            reconcile(&selection, ids: ids, previous: previous)
            if selection != setup[keyPath: keyPath] { setup[keyPath: keyPath] = selection }
        }
    }

    // MARK: Cards

    /// The time of day and today's cups, where the screen's title would be.
    private var greeting: some View {
        let greeting = Greeting(hour: Calendar.current.component(.hour, from: Date()))
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                SeasonTitle(text: wish ?? greeting.title)
                Text(Greeting.subtitle(cupsToday: cupsToday)).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: greeting.symbol)
                .font(.system(size: 34))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(greeting.tint)
                .symbolEffect(.bounce, value: isActive)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 4)
        // Room for the hat.
        .padding(.top, season == nil ? 0 : 10)
    }

    private var setupBanner: some View {
        Card {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "wand.and.stars")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("Set up your gear")).font(.headline)
                    Text(tr("Add your brewer, filter and grinder in about a minute so tips can be precise."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button(tr("Start setup")) { router.present(.onboarding) }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("brew.startSetup")
                }
                Spacer(minLength: 0)
                Button {
                    withAnimation { setupBannerDismissed = true }
                } label: {
                    Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Dismiss"))
            }
        }
    }

    /// Espresso: everything set for this shot in one card. The recipe heads it (it is also the machine's profile),
    /// then dose and yield, milk, beans, grind and the scale, as sections of the same card.
    private var shotCard: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                recipeRow.tourAnchor("brew.recipe", active: isActive)
                shotDivider
                EspressoSetupView().padding(16).tourAnchor("brew.dose", active: isActive)
                shotDivider
                MilkDrinkRow().padding(16)
                shotDivider
                beanSection.padding(16)
                shotDivider
                grindSection.padding(16)
                shotDivider
                EspressoScaleRow()
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// Filter: the same card as the shot card, with the recipe, coffee and water, the beans, and gear and grind.
    private var brewCard: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                recipeRow.tourAnchor("brew.recipe", active: isActive)
                shotDivider
                doseSection.padding(16).tourAnchor("brew.dose", active: isActive)
                shotDivider
                beanSection.padding(16)
                shotDivider
                gearSection.padding(16)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var shotDivider: some View {
        Divider().padding(.leading, 16)
    }

    /// The recipe at the head of the shot / brew card (espresso: with the profile the machine has selected). Opens
    /// the recipe picker, which on espresso also lists the machine's profiles.
    private var recipeRow: some View {
        let recipe = setup.scaledRecipe
        let profile = espresso && machine.isConnected && machine.canChooseProfile ? machine.status.profile : nil
        let summary = espresso
            ? "\(setup.dose.grams1) → \(recipe.water.grams) · \(recipe.ratioText) · \(recipe.targetTime.mmss)"
            : "\(setup.dose.grams1) : \(recipe.water.grams) · \(recipe.targetTime.mmss) · \(Int(setup.waterTemp)) °C"
        return NavigationLink {
            // Pushed pages take the environment of the navigation stack, which holds the pour-over setup: hand this
            // screen's setup over, so what is picked on Espresso is selected on Espresso.
            RecipePickerView(espresso: espresso)
                .environment(setup)
        } label: {
            HStack(spacing: 14) {
                BrewerArt(method: recipe.method, level: 0.7, size: 72)
                    .id(recipe.method)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                VStack(alignment: .leading, spacing: 4) {
                    Text(recipe.name).font(.title3.weight(.bold)).foregroundStyle(.primary).lineLimit(2)
                        .minimumScaleFactor(0.85)
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    if let profile {
                        Label(profile, systemImage: "slider.horizontal.3")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                LinearGradient(colors: [recipe.method.tint.opacity(0.32), recipe.method.tint.opacity(0.08)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.7), value: recipe.method)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityIdentifier("brew.recipeHeader")
    }

    /// Filter: coffee, water (with the ratio) and temperature; the numbers sit on the controls.
    private var doseSection: some View {
        @Bindable var setup = setup
        let recipe = setup.scaledRecipe
        return VStack(spacing: 12) {
            AmountStepper(title: tr("Coffee"), symbol: "circle.grid.3x3.fill", text: setup.dose.grams1, value: $setup.dose,
                          range: 5...60, step: 0.5)
            ValueLabel(title: tr("Water"), value: "\(recipe.water.grams) · \(recipe.ratioText)", symbol: "drop.fill")
            AmountStepper(title: tr("Temperature"), symbol: "thermometer.medium", text: "\(Int(setup.waterTemp)) °C",
                          value: $setup.waterTemp, range: 70...100, step: 1)
        }
    }

    private var brewToImprove: Brew? {
        selectedBean.flatMap { Brew.lastToImprove(beanID: $0.id, recipeID: setup.recipe.id, in: brews) }
    }

    private var beanSection: some View {
        @Bindable var setup = setup
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                BeanPickerRow(beans: beans, selection: $setup.beanID, suggestFor: mode)
                Button { showNewBean = true } label: {
                    Image(systemName: "plus.circle.fill").font(.title3)
                }
                .accessibilityLabel(tr("Add beans"))
            }
            if let bean = selectedBean {
                HStack(spacing: 14) {
                    BeanThumbnail(photo: bean.photo, roast: bean.roastLevel, process: bean.process, size: 72, zoomable: true)
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 12) {
                            beanFact(bean.roastLevel.displayName, "flame")
                            if let age = bean.ageText { beanFact(age, bean.ageSymbol) }
                        }
                        beanFact(tr("{amount} left", ["amount": bean.remaining.grams]), "bag")
                        RemainingBar(remaining: bean.remaining, bag: bean.bagWeight)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(bean.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .id(bean.id)
                .transition(.scale(scale: 0.92).combined(with: .opacity))
                if let lastTip, lastTip.grindTarget == nil { LastTip(tip: lastTip, waterTemp: $setup.waterTemp) }
            } else {
                Text(tr("Optional. You can also add the beans after brewing."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: setup.beanID)
        .onChange(of: brewToImprove.map { "\($0.id) \($0.feedbackRaw) \($0.score)" }, initial: true) {
            lastTip = brewToImprove?.analyze(allBrews: brews)?.suggestions.first
        }
    }

    private func beanFact(_ text: String, _ symbol: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).foregroundStyle(Palette.tint(symbol))
            Text(text).foregroundStyle(.secondary).lineLimit(1)
        }
        .font(.caption.weight(.medium))
    }

    private var gearSection: some View {
        @Bindable var setup = setup
        return VStack(spacing: 14) {
            gearRow(tr(espresso ? "Machine" : "Brewer"), add: tr(espresso ? "Add machine" : "Add brewer"),
                    symbol: "cup.and.saucer.fill", items: brewers, selection: $setup.brewerID)
            Divider()
            if !espresso {
                VStack(spacing: 4) {
                    gearRow(tr("Filter"), add: tr("Add filter"), symbol: "doc.fill", items: filters, selection: $setup.filterID)
                    if let filter = filters.first(where: { $0.id == setup.filterID }), !filter.subtitle.isEmpty {
                        Text(filter.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
                Divider()
            }
            gearRow(tr("Grinder"), add: tr("Add grinder"), symbol: "gearshape.2.fill", items: grinders, selection: $setup.grinderID)
            GrindInputView(spec: selectedGrinder?.grinderSpec, value: grindByHand, text: $setup.grindText,
                           recommendation: recommendation, focus: $grindFocused)
            if !setup.recipe.grind.isEmpty {
                Label(tr("Recipe: {grind}", ["grind": shownText(setup.recipe.grind)]), systemImage: "dial.medium")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let hint = recipeGrindHint {
                Label(hint, systemImage: "arrow.left.arrow.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !waters.isEmpty {
                Divider()
                MenuPickerRow(title: tr("Water"), symbol: "drop.triangle.fill",
                              options: waters.map { PickerOption(id: $0.id, name: $0.name) },
                              selection: $setup.waterID, noneLabel: tr("Not set"))
            }
        }
    }

    /// Espresso: the grinder and the grind, a section of the shot card. (The machine is chosen in the machine settings.)
    private var grindSection: some View {
        @Bindable var setup = setup
        return VStack(spacing: 14) {
            gearRow(tr("Grinder"), add: tr("Add grinder"), symbol: "gearshape.2.fill", items: grinders, selection: $setup.grinderID)
            GrindInputView(spec: selectedGrinder?.grinderSpec, value: grindByHand, text: $setup.grindText,
                       recommendation: recommendation, focus: $grindFocused)
            if !setup.recipe.grind.isEmpty {
            Label(tr("Recipe: {grind}", ["grind": shownText(setup.recipe.grind)]), systemImage: "dial.medium")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let hint = recipeGrindHint {
            Label(hint, systemImage: "arrow.left.arrow.right")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !waters.isEmpty {
            Divider()
            MenuPickerRow(title: tr("Water"), symbol: "drop.triangle.fill",
                          options: waters.map { PickerOption(id: $0.id, name: $0.name) },
                          selection: $setup.waterID, noneLabel: tr("Not set"))
            }
        }
    }

    /// The recipe's grind size on the selected grinder, e.g. "Recipe ≈ 22–25 clicks on your grinder".
    private var recipeGrindHint: String? {
        guard let grinder = selectedGrinder else { return nil }
        let spec = GrindConverter.calibrated(grinder.grinderSpec, name: grinder.name)
        return GrindConverter.hint(recipeGrind: setup.recipe.grind, spec: spec).map { tr("Recipe {grind} on your grinder", ["grind": $0]) }
    }

    @ViewBuilder
    private func gearRow(_ title: String, add: String, symbol: String, items: [Equipment], selection: Binding<UUID?>) -> some View {
        if items.isEmpty {
            HStack {
                Label(title, systemImage: symbol).foregroundStyle(.secondary)
                Spacer()
                Button(add) { showPresets = true }
            }
            .font(.subheadline)
        } else {
            MenuPickerRow(title: title, symbol: symbol,
                          options: items.map { PickerOption(id: $0.id, name: $0.name) },
                          selection: selection)
        }
    }

    /// Clears selections of deleted gear and auto-selects newly added gear when nothing is selected.
    private func reconcile(_ selection: inout UUID?, ids: [UUID], previous: [UUID]) {
        if let current = selection, !ids.contains(current) { selection = nil }
        if selection == nil, let added = ids.first(where: { !previous.contains($0) }) { selection = added }
    }

    private var startButton: some View {
        Button {
            startBrew()
        } label: {
            HStack {
                Image(systemName: espresso ? "cup.and.saucer.fill" : (scale.isReady ? "scalemass.fill" : "timer"))
                Text(startTitle)
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .foregroundStyle(.white)
            .shadow(color: Color.accentColor.opacity(0.35), radius: 10, y: 4)
            .overlay(alignment: .top) { SnowOnTop() }
        }
        .buttonStyle(PressableButtonStyle())
        // Only the button itself, not its margins: the tour's highlight stays on screen.
        .tourAnchor("brew.start", active: isActive)
        .padding(.horizontal)
        .padding(.bottom, 8)
        .background(.bar.opacity(0.0))
    }

    private var startTitle: String {
        if espresso { return tr("Pull shot") }
        return tr(scale.isReady ? "Start brew" : "Start brew (timer only)")
    }

    /// The grind as typed or stepped by hand: remembered for the selected grinder.
    private var grindByHand: Binding<Double?> {
        Binding {
            setup.grindValue
        } set: {
            setup.grindValue = $0
            setup.rememberGrind()
        }
    }

    // MARK: Actions

    private func restoreGrind() {
        let lastBrew = brews.first { $0.grinderID == setup.grinderID && $0.grindValue != nil }?.date
        setup.restoreGrind(for: selectedGrinder, recommendation: recommendation, lastBrew: lastBrew)
    }

    private func applyRecommendation() {
        // Keep a grind the user set explicitly (setup assistant, "Brew again") for this bean + grinder.
        guard !setup.isGrindPinned else { return }
        if let recommendation { setup.grindValue = recommendation.value }
    }

    private func startBrew() {
        grindFocused = false
        activeBrew = BrewConfig(
            recipe: setup.scaledRecipe,
            recipeDose: setup.recipe.dose,
            dose: setup.dose,
            // GaggiMate's target temperature wins: the machine's settings are always right.
            waterTemp: espresso ? (EspressoSetupView.machineTemperature(machine) ?? setup.waterTemp) : setup.waterTemp,
            bean: selectedBean,
            brewer: brewers.first { $0.id == setup.brewerID },
            grinder: selectedGrinder,
            filter: espresso ? nil : filters.first { $0.id == setup.filterID },
            water: waters.first { $0.id == setup.waterID },
            grindValue: selectedGrinder == nil ? nil : setup.grindValue,
            grindText: setup.grindText
        )
    }
}

/// Grind entry on the grinder's own scale, with finer/coarser buttons and a history-based suggestion.
struct GrindInputView: View {
    /// The grinder's scale, or nil for free-text grind entry.
    let spec: GrinderSpec?
    @Binding var value: Double?
    @Binding var text: String
    let recommendation: GrindRecommendation?
    var focus: FocusState<Bool>.Binding
    var fieldIdentifier = "grind.value"

    var body: some View {
        if let spec {
            VStack(spacing: 10) {
                HStack {
                    stepButton(title: tr("Finer"), symbol: "minus", coarser: false, spec: spec)
                    Spacer()
                    VStack(spacing: 0) {
                        TextField("–", value: $value, format: .number.precision(.fractionLength(0...2)))
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .multilineTextAlignment(.center)
                            .keyboardType(.decimalPad)
                            .focused(focus)
                            .frame(maxWidth: 140)
                            .accessibilityIdentifier(fieldIdentifier)
                        Text(spec.unit.suffix.isEmpty ? tr(spec.unit == .dial ? "dial" : "numbers") : spec.unit.suffix)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    stepButton(title: tr("Coarser"), symbol: "plus", coarser: true, spec: spec)
                }
                if let recommendation, recommendation.value != value {
                    Button {
                        value = recommendation.value
                        Haptics.tap()
                    } label: {
                        HStack(alignment: .top) {
                            Image(systemName: "wand.and.stars")
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tr("Use {grind}", ["grind": spec.format(recommendation.value)])).font(.subheadline.weight(.semibold))
                                Text(recommendation.reason).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(10)
                        .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                } else if let recommendation {
                    Label(recommendation.reason, systemImage: "checkmark.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !spec.rangeNote.isEmpty {
                    Text(tr("Typical pour-over range: {range}", ["range": spec.shownRange]))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                TextField(tr("Grind setting (e.g. medium-fine)"), text: $text)
                    .textFieldStyle(.roundedBorder)
                    .focused(focus)
                Text(tr("Add your grinder in Gear to track exact settings and get click-by-click suggestions."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func stepButton(title: String, symbol: String, coarser: Bool, spec: GrinderSpec) -> some View {
        Button {
            let base = value ?? recommendation?.value ?? 0
            let delta = (coarser == spec.finerIsLower) ? spec.step : -spec.step
            value = max(0, ((base + delta) / spec.step).rounded() * spec.step)
            Haptics.tap()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .frame(width: 52, height: 52)
                    .background(Color(.tertiarySystemFill), in: Circle())
                Text(title).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(PressableButtonStyle())
        .buttonRepeatBehavior(.enabled)
    }
}

/// "Coffee ........ 15.0 g": a setting's name on the left, its value next to the controls.
struct ValueLabel: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        HStack(spacing: 10) {
            IconTile(symbol: symbol)
            Text(title)
            Spacer(minLength: 8)
            Text(value).font(.headline).monospacedDigit().contentTransition(.numericText())
        }
    }
}

/// The scale in the Brew tab's top bar: its live weight with a status dot when connected (tap to weigh, hold for
/// tare and the scale settings), just the icon with a grey dot when not.
private struct ScaleToolbarButton: View {
    let action: () -> Void
    @Environment(ScaleManager.self) private var scale
    @State private var showConnect = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: scale.isReady ? "scalemass.fill" : "scalemass")
                    .overlay(alignment: .topTrailing) {
                        Circle()
                            .fill(scale.isReady ? Color.green : Color.secondary.opacity(0.6))
                            .frame(width: 7, height: 7)
                            .offset(x: 3, y: -2)
                    }
                if scale.isReady {
                    Text(scale.weight.grams1)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.snappy, value: scale.weight)
                        .fixedSize()
                }
            }
            .padding(.horizontal, scale.isReady ? 4 : 0)
        }
        .contextMenu {
            if scale.isReady {
                Button(tr("Tare"), systemImage: "arrow.down.to.line") { scale.tare() }
            }
            Button(tr(scale.isReady ? "Scale settings" : "Connect scale"), systemImage: "scalemass") { showConnect = true }
        }
        .accessibilityLabel(scale.isReady ? tr("Scale, {weight}. Weigh", ["weight": scale.weight.grams1]) : tr("Weigh, scale not connected"))
        .sheet(isPresented: $showConnect) { ScaleConnectSheet() }
    }
}

/// "Good morning", with the sky of that hour.
struct Greeting {
    let title: String
    let symbol: String
    let tint: Color

    init(hour: Int) {
        switch hour {
        case 5..<11:
            title = tr("Good morning")
            symbol = "sun.horizon.fill"
            tint = Palette.coral
        case 11..<17:
            title = tr("Good afternoon")
            symbol = "sun.max.fill"
            tint = Palette.honey
        case 17..<22:
            title = tr("Good evening")
            symbol = "cloud.moon.fill"
            tint = Palette.plum
        default:
            title = tr("Still up?")
            symbol = "moon.stars.fill"
            tint = Palette.plum
        }
    }

    static func subtitle(cupsToday: Int) -> String {
        switch cupsToday {
        case 0: return tr("Ready for the first cup of the day?")
        case 1: return tr("One cup down today. Another?")
        default: return tr("{n} cups today. Going strong.", ["n": cupsToday])
        }
    }
}

/// What the review of the last cup asked for, when it wasn't the grind (that one is filled in already).
private struct LastTip: View {
    let tip: Suggestion
    @Binding var waterTemp: Double

    var body: some View {
        Button {
            if let target = tip.waterTemp { waterTemp = target }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "wand.and.stars").foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tip.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text(tr("From your last cup of this bean")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .allowsHitTesting(tip.waterTemp != nil && tip.waterTemp != waterTemp)
    }
}
