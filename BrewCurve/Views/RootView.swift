import SwiftUI
import SwiftData

struct RootView: View {
    @Environment(AppRouter.self) private var router
    @Environment(BrewSetup.self) private var setup
    @Environment(\.espressoSetup) private var espressoSetup
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var context
    @Query private var savedRecipes: [SavedRecipe]
    private let power = MachinePower.shared
    private let reminder = ReviewReminder.shared
    /// The brew a tapped review reminder opened.
    @State private var reviewBrew: Brew?

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            BrewSetupView()
                .tabItem { Label(tr("Brew"), systemImage: "drop.circle.fill") }
                .tag(AppTab.brew)
            RecipeListView()
                .tabItem { Label(tr("Recipes"), systemImage: "book.closed.fill") }
                .tag(AppTab.recipes)
            HistoryListView()
                .tabItem { Label(tr("Journal"), systemImage: "list.bullet.rectangle.portrait.fill") }
                .tag(AppTab.history)
            BeanListView()
                .tabItem { Label(tr("Beans"), systemImage: "leaf.fill") }
                .tag(AppTab.beans)
            GearListView()
                .tabItem { Label(tr("Gear"), systemImage: "wrench.and.screwdriver.fill") }
                .tag(AppTab.gear)
        }
        .overlay(alignment: .top) { PowerBanner(power: power).allowsHitTesting(power.secondsLeft != nil) }
        .overlay(alignment: .bottom) { BrewUndoBanner() }
        .overlay { SeasonStageView() }
        .overlay { AppTourOverlay(tour: AppTour.shared) }
        .onAppear { openReminderBrew() }
        // The editor, a recipe file, a backup: whatever changed a recipe, the Brew tab brews the new version.
        .onChange(of: Dictionary(savedRecipes.map { ($0.id, $0.data) }, uniquingKeysWith: { first, _ in first })) { old, new in
            BrewSetup.refresh([setup, espressoSetup], from: old, to: new)
        }
        .onChange(of: reminder.openBrewID) { openReminderBrew() }
        .sheet(item: $reviewBrew) { brew in
            NavigationStack {
                BrewDetailView(brew: brew)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button(tr("Done")) { reviewBrew = nil } }
                    }
            }
            .appTint()
        }
        .alert(tr("Smart plug"), isPresented: Binding(get: { power.shortcutError != nil },
                                                  set: { if !$0 { power.shortcutError = nil } })) {
            Button(tr("OK"), role: .cancel) {}
        } message: {
            Text(power.shortcutError ?? "")
        }
        .alert(tr("Done steaming?"), isPresented: Bindable(power).askSwitchOff) {
            Button(tr("Switch off")) { power.switchOff() }
            Button(tr("Not now"), role: .cancel) {}
        } message: {
            Text(tr("Switch the machine off: standby, and the smart plug if you set one up."))
        }
        .fullScreenCover(item: $router.cover) { cover in
            Group {
                switch cover {
                case .onboarding:
                    OnboardingView(onFinish: { showTour in
                                       router.present(nil)
                                       if showTour { router.startTour(after: 0.8) }
                                   },
                                   onJustWeigh: { router.present(.quickWeigh) })
                case .quickWeigh:
                    QuickWeighView()
                case .whatsNew:
                    if let notes = WhatsNew.load() {
                        WhatsNewView(notes: notes) { router.present(nil) }
                    }
                }
            }
            .appTint()
        }
        .task {
            // Unit tests run inside the app: don't touch Bluetooth or show onboarding.
            guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
            guard !router.started else { return }
            router.started = true
            restoreCustomRecipe()
            GearMigrations.apply(context: context)
            showRefractometerIfUsed()
            BrewLiveActivity.endAll()
            ScaleManager.shared.start()
            MachineManager.shared.start()
            MachinePower.shared.start()
            PressureMonitor.shared.start()
            if !UserDefaults.standard.bool(forKey: SettingsKey.onboardingDone) {
                router.cover = .onboarding
            } else if showWhatsNew() {
                router.cover = .whatsNew
            }
            WidgetSync.update(context: context, pourOver: setup, espresso: espressoSetup)
            await RecipeFeed.shared.syncIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
            if phase == .background {
                MachineManager.shared.laMarzocco.appInFront(false)
                WidgetSync.update(context: context, pourOver: setup, espresso: espressoSetup)
                GitSync.shared.syncIfEnabled(context: context)
                return
            }
            guard phase == .active else { return }
            MachineManager.shared.laMarzocco.appInFront(true)
            Task { await RecipeFeed.shared.syncIfNeeded() }
        }
        // Widgets open the app with brewlog://brew, …/start, …/weigh, …/journal or …/beans.
        .onOpenURL { url in
            guard let link = AppLink(url: url) else { return }
            switch link {
            case .brew: router.tab = .brew
            case .start:
                router.tab = .brew
                router.startBrewRequested = true
            case .journal: router.tab = .history
            case .beans: router.tab = .beans
            case .weigh:
                router.tab = .brew
                router.present(.quickWeigh)
            case .resume:
                if let failure = ShortcutPlug.failure(in: url) {
                    power.shortcutFailed(name: failure.name, message: failure.message)
                } else if let done = ShortcutPlug.success(in: url) {
                    power.plugSwitched(on: done == .on)
                }
            }
        }
    }

    /// A tapped review reminder: show that brew to rate it.
    private func openReminderBrew() {
        guard let id = reminder.openBrewID else { return }
        reminder.openBrewID = nil
        let descriptor = FetchDescriptor<Brew>(predicate: #Predicate { $0.id == id })
        guard let brew = try? context.fetch(descriptor).first else { return }
        router.present(nil)
        reviewBrew = brew
    }

    /// After an update that changed something on iOS: remembers the version so it shows once.
    private func showWhatsNew() -> Bool {
        let d = UserDefaults.standard
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let pending = WhatsNew.pending(WhatsNew.load(), installedVersion: version, lastSeen: d.string(forKey: WhatsNew.seenKey),
                                       onboardingDone: d.bool(forKey: SettingsKey.onboardingDone))
        d.set(version, forKey: WhatsNew.seenKey)
        return pending != nil
    }

    /// The TDS fields are off unless asked for. Whoever logged a reading before that setting existed keeps them.
    private func showRefractometerIfUsed() {
        guard UserDefaults.standard.object(forKey: SettingsKey.refractometer) == nil else { return }
        var descriptor = FetchDescriptor<Brew>(predicate: #Predicate { $0.tds != nil })
        descriptor.fetchLimit = 1
        let used = ((try? context.fetchCount(descriptor)) ?? 0) > 0
        UserDefaults.standard.set(used, forKey: SettingsKey.refractometer)
    }

    /// Own recipes aren't presets, so each setup (pour-over and espresso) gets its own back from the store.
    private func restoreCustomRecipe() {
        for setup in [setup, espressoSetup] {
            guard let id = UserDefaults.standard.string(forKey: setup.recipeIDKey),
                  RecipeLibrary.preset(id: id) == nil,
                  let recipe = savedRecipes.first(where: { $0.id == id })?.recipe else { continue }
            setup.select(recipe)
        }
        // An own espresso recipe from before the Filter | Espresso switch belongs to the espresso setup.
        if BrewSetup.moveEspressoRecipe(from: setup, to: espressoSetup) {
            UserDefaults.standard.set(BrewMode.espresso.rawValue, forKey: SettingsKey.brewMode)
        }
    }
}
