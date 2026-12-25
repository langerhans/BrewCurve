import SwiftUI
import SwiftData
import WidgetKit

@main
struct BrewCurveApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    let container: ModelContainer
    @State private var setup = BrewSetup()
    @State private var espressoSetup = BrewSetup(scope: .espresso)
    @State private var router = AppRouter()
    @AppStorage(SettingsKey.accentColor) private var accent = AccentChoice.copper
    @AppStorage(SettingsKey.appearance) private var appearance = AppearanceMode.system
    /// Written by `Lang.pick`. The texts aren't observed, so a new language builds every screen again.
    @AppStorage("language") private var language = "en"

    init() {
        AppSettings.registerDefaults()
        AppearanceApplier.roundTitles()
        ReviewReminder.shared.install()
        do {
            container = try ModelContainer(for: Bean.self, Equipment.self, Brew.self, SavedRecipe.self)
        } catch {
            fatalError("Could not create the data store: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            root
                .id(language)
                .environment(setup)
                .environment(\.espressoSetup, espressoSetup)
                .environment(router)
                .environment(ScaleManager.shared)
                .environment(MachineManager.shared)
                .environment(PressureMonitor.shared)
                .tint(accent.color)
                .fontDesign(.rounded)
                .preferredColorScheme(appearance.colorScheme)
                .onAppear { AppearanceApplier.apply(accent: accent, mode: appearance) }
                .onChange(of: accent) { _, new in AppearanceApplier.apply(accent: new, mode: appearance) }
                .onChange(of: appearance) { _, new in AppearanceApplier.apply(accent: accent, mode: new) }
                // Only the texts changed, not the snapshot, so WidgetSync would see nothing to do.
                .onChange(of: language) { WidgetCenter.shared.reloadAllTimelines() }
        }
        .modelContainer(container)
    }

    @ViewBuilder
    private var root: some View {
        #if DEBUG
        if let page = UserDefaults.standard.string(forKey: "widgetGallery") {
            WidgetGalleryView(page: page)
        } else {
            RootView()
        }
        #else
        RootView()
        #endif
    }
}

/// In the order of the tab bar.
enum AppTab: Int {
    case brew, recipes, history, beans, gear
}

/// Full-screen flows presented above the tabs.
enum RootCover: String, Identifiable {
    case onboarding, quickWeigh, whatsNew
    var id: String { rawValue }
}

@Observable
final class AppRouter {
    var tab: AppTab = .brew {
        didSet { if tab != oldValue { TabSlide.run(forward: tab.rawValue > oldValue.rawValue) } }
    }
    /// The start-up work is done. A new language builds the root view again, which must not repeat it.
    var started = false
    var cover: RootCover?
    /// Set by the widgets' brewlog://start: the Brew tab starts the brew as soon as it's shown.
    var startBrewRequested = false
    /// Changing it rebuilds the Brew tab's navigation, back to its first screen (e.g. from a recipe pushed there).
    var brewStackID = UUID()

    /// "Brew this": back to the Brew tab's first screen and straight into the brew with the chosen recipe.
    func brewNow() {
        brewStackID = UUID()
        startBrewRequested = true
        tab = .brew
    }

    /// The guided tour of the Brew tab, from its first screen in the mode that's selected.
    func startTour(after delay: TimeInterval = 0.3) {
        brewStackID = UUID()
        tab = .brew
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            let mode = UserDefaults.standard.string(forKey: SettingsKey.brewMode)
            AppTour.shared.start(espresso: mode == BrewMode.espresso.rawValue)
        }
    }

    /// Switches between full-screen flows (dismiss first, then present, to avoid presentation glitches).
    func present(_ next: RootCover?) {
        guard cover != nil else {
            cover = next
            return
        }
        cover = nil
        guard let next else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in self?.cover = next }
    }
}

/// The brew being configured on the Brew tab. Remembers your last choices.
@Observable
final class BrewSetup {
    var recipe: Recipe
    var dose: Double
    var waterTemp: Double
    /// Espresso: milk in grams for this drink (0 = espresso only). Starts at the recipe's amount.
    var milk: Double = 0
    var beanID: UUID? { didSet { save(beanID, "beanID") } }
    var brewerID: UUID? { didSet { save(brewerID, "brewerID") } }
    var grinderID: UUID? { didSet { save(grinderID, "grinderID") } }
    var filterID: UUID? { didSet { save(filterID, "filterID") } }
    var waterID: UUID? { didSet { save(waterID, "waterID") } }
    /// Pour-over or espresso: each remembers its own recipe, bean and gear.
    let scope: SetupScope
    @ObservationIgnored private let defaults: UserDefaults
    var grindValue: Double?
    var grindText: String = ""
    /// Bean + grinder for which the grind was set explicitly (setup assistant, "Brew again").
    /// History-based recommendations don't overwrite it until the bean or grinder changes.
    private(set) var pinnedGrindContext: String?

    var grindContextKey: String {
        "\(beanID?.uuidString ?? "-")|\(grinderID?.uuidString ?? "-")"
    }

    /// Sets the grind explicitly so it isn't replaced by a recommendation for the current bean + grinder.
    func pinGrind(_ value: Double?) {
        grindValue = value
        pinnedGrindContext = grindContextKey
        rememberGrind()
    }

    var isGrindPinned: Bool { pinnedGrindContext == grindContextKey }

    @ObservationIgnored private var grindMemory = GrindMemory.load()

    /// Remembers the grind set by hand for the selected grinder (see `GrindMemory`).
    func rememberGrind() {
        guard let grinderID, let grindValue else { return }
        grindMemory.remember(grindValue, grinder: grinderID)
        grindMemory.save()
    }

    /// After switching grinders: that grinder's own setting, never the number from the previous grinder's scale.
    func restoreGrind(for grinder: Equipment?, recommendation: GrindRecommendation?, lastBrew: Date?) {
        // A grind set explicitly together with the grinder ("Brew again", setup assistant) stays.
        guard !isGrindPinned else { return }
        guard let grinder else {
            grindValue = nil
            return
        }
        grindValue = grindMemory.grind(for: grinder.id, spec: grinder.grinderSpec, recommendation: recommendation?.value,
                                       lastBrew: lastBrew, espresso: recipe.method.isEspresso)
    }

    init(scope: SetupScope = .pourOver, defaults: UserDefaults = .standard) {
        self.scope = scope
        self.defaults = defaults
        let espresso = scope == .espresso
        let recipe = RecipeLibrary.preset(id: defaults.string(forKey: scope.key("recipeID")) ?? "")
            ?? RecipeLibrary.presets.first { $0.method.isEspresso == espresso }
            ?? RecipeLibrary.presets.first
            ?? RecipeLibrary.blankRecipe()
        self.recipe = recipe
        self.dose = recipe.dose
        self.waterTemp = recipe.temperature
        self.milk = recipe.milk ?? 0
        func load(_ name: String) -> UUID? { defaults.string(forKey: scope.key(name)).flatMap(UUID.init(uuidString:)) }
        self.beanID = load("beanID")
        self.brewerID = load("brewerID")
        self.grinderID = load("grinderID")
        self.filterID = load("filterID")
        self.waterID = load("waterID")
    }

    /// The key under which this setup remembers its recipe (custom recipes are restored from it at launch).
    var recipeIDKey: String { scope.key("recipeID") }

    var scaledRecipe: Recipe {
        var scaled = recipe.scaled(toDose: dose)
        scaled.milk = recipe.method.isEspresso && milk > 0 ? milk : nil
        return scaled
    }

    func select(_ recipe: Recipe) {
        self.recipe = recipe
        dose = recipe.dose
        waterTemp = recipe.temperature
        milk = recipe.milk ?? 0
        defaults.set(recipe.id, forKey: recipeIDKey)
    }

    private func save(_ id: UUID?, _ name: String) {
        defaults.set(id?.uuidString, forKey: scope.key(name))
    }
}

extension BrewSetup {
    /// Before the Filter | Espresso switch an espresso recipe could sit in the pour-over setup: hand it (with its
    /// gear and bean, where espresso has none yet) to the espresso setup and give pour-over a pour-over recipe.
    /// Returns whether something moved, so the Brew tab can open on Espresso.
    @discardableResult
    static func moveEspressoRecipe(from pourOver: BrewSetup, to espresso: BrewSetup) -> Bool {
        guard pourOver.recipe.method.isEspresso else { return false }
        espresso.select(pourOver.recipe)
        espresso.dose = pourOver.dose
        if espresso.grinderID == nil { espresso.grinderID = pourOver.grinderID }
        if espresso.beanID == nil { espresso.beanID = pourOver.beanID }
        if espresso.grindValue == nil { espresso.grindValue = pourOver.grindValue }
        pourOver.select(RecipeLibrary.presets.first { !$0.method.isEspresso } ?? RecipeLibrary.blankRecipe())
        return true
    }
}

extension BrewSetup {
    /// Your own recipes changed (edited, or updated by an import): a setup holds a copy of its recipe, so the selected
    /// one is taken over here. Both are the stored recipes by id, before and after.
    static func refresh(_ setups: [BrewSetup], from old: [String: Data], to new: [String: Data]) {
        for setup in setups {
            let id = setup.recipe.id
            guard new[id] != old[id], let recipe = new[id].flatMap(SavedRecipe.decode) else { continue }
            // Saving the same recipe again (Git sync) can change the order in the data, but nothing in the recipe.
            let previous = old[id].flatMap(SavedRecipe.decode)
            if recipe != previous { setup.refresh(recipe, replacing: previous ?? setup.recipe) }
        }
    }

    /// Dose, temperature and milk follow the recipe unless they were changed by hand.
    private func refresh(_ new: Recipe, replacing old: Recipe) {
        guard new.method.isEspresso == (scope == .espresso) else {
            // Now a recipe for the other mode, where it can be picked.
            if let preset = RecipeLibrary.presets.first(where: { $0.method.isEspresso == (scope == .espresso) }) { select(preset) }
            return
        }
        let (dose, waterTemp, milk) = (self.dose, self.waterTemp, self.milk)
        select(new)
        if dose != old.dose { self.dose = dose }
        if waterTemp != old.temperature { self.waterTemp = waterTemp }
        if milk != old.milk ?? 0 { self.milk = milk }
    }
}

/// Which brew setup: pour-over keeps today's `setup.*` keys, espresso has its own `espresso.*` keys.
enum SetupScope {
    case pourOver, espresso

    var keyPrefix: String { self == .pourOver ? "setup." : "espresso." }

    func key(_ name: String) -> String { keyPrefix + name }
}

private struct EspressoSetupKey: EnvironmentKey {
    static let defaultValue = BrewSetup(scope: .espresso)
}

extension EnvironmentValues {
    /// The espresso setup; `BrewSetup` in the environment is the pour-over one.
    var espressoSetup: BrewSetup {
        get { self[EspressoSetupKey.self] }
        set { self[EspressoSetupKey.self] = newValue }
    }
}
