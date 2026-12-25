import Foundation
import SwiftData

// MARK: - Beans

enum RoastLevel: String, Codable, CaseIterable, Identifiable {
    case light, mediumLight, medium, mediumDark, dark
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .light: return tr("Light|roast")
        case .mediumLight: return tr("Medium-light|roast")
        case .medium: return tr("Medium|roast")
        case .mediumDark: return tr("Medium-dark|roast")
        case .dark: return tr("Dark|roast")
        }
    }
    /// What a filter paper is made for.
    fileprivate var forRoasts: String {
        switch self {
        case .light: return tr("for light roasts")
        case .mediumLight: return tr("for medium-light roasts")
        case .medium: return tr("for medium roasts")
        case .mediumDark: return tr("for medium-dark roasts")
        case .dark: return tr("for dark roasts")
        }
    }
    /// 0 = lightest, 4 = darkest
    var index: Int { RoastLevel.allCases.firstIndex(of: self) ?? 0 }
}

enum ProcessMethod: String, Codable, CaseIterable, Identifiable {
    case washed, natural, honey, anaerobic, other
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .washed: return tr("Washed")
        case .natural: return tr("Natural")
        case .honey: return tr("Honey")
        case .anaerobic: return tr("Anaerobic")
        case .other: return tr("Other")
        }
    }
}

@Model
final class Bean {
    var id: UUID = UUID()
    var name: String = ""
    var roaster: String = ""
    var origin: String = ""
    var varietal: String = ""
    var processRaw: String = ProcessMethod.washed.rawValue
    var roastLevelRaw: String = RoastLevel.light.rawValue
    var roastDate: Date?
    var tastingNotes: String = ""
    var notes: String = ""
    var bagWeight: Double = 250
    var remaining: Double = 250
    /// What the bag cost, in your own currency; nil = not entered.
    var price: Double?
    var isArchived: Bool = false
    /// In the freezer since then: the roast date no longer counts.
    var frozenAt: Date?
    var createdAt: Date = Date()
    /// Where an imported bean came from, e.g. "beanconqueror:<uuid>". Prevents duplicates on re-import.
    var externalID: String?
    /// What you think of the coffee itself, whatever single cups were like (`BeanVerdict`, `BuyAgain`); empty = not said.
    var verdictRaw: String = ""
    var buyAgainRaw: String = ""
    /// Photo of the bag or the beans, a downsampled JPEG (see `BeanPhoto`).
    @Attribute(.externalStorage) var photo: Data?

    @Relationship(deleteRule: .nullify, inverse: \Brew.bean)
    var brews: [Brew]? = []

    init(name: String = "", roaster: String = "") {
        self.name = name
        self.roaster = roaster
    }

    var process: ProcessMethod {
        get { ProcessMethod(rawValue: processRaw) ?? .other }
        set { processRaw = newValue.rawValue }
    }

    var roastLevel: RoastLevel {
        get { RoastLevel(rawValue: roastLevelRaw) ?? .light }
        set { roastLevelRaw = newValue.rawValue }
    }

    var verdict: BeanVerdict? {
        get { BeanVerdict(rawValue: verdictRaw) }
        set { verdictRaw = newValue?.rawValue ?? "" }
    }

    var buyAgain: BuyAgain? {
        get { BuyAgain(rawValue: buyAgainRaw) }
        set { buyAgainRaw = newValue?.rawValue ?? "" }
    }

    var isFrozen: Bool { frozenAt != nil }

    /// Nil without a roast date, and once the beans are in the freezer: they hardly age there.
    func daysOffRoast(at now: Date) -> Int? {
        if let frozenAt, now >= frozenAt { return nil }
        return roastDate.map { BeanAge.days(from: $0, to: now) }
    }

    var daysOffRoast: Int? { daysOffRoast(at: Date()) }

    /// "Frozen", "Ready in 9 days" or "16 d off roast"; nil without a roast date.
    var ageText: String? { isFrozen ? tr("Frozen") : daysOffRoast.map { BeanAge.text($0) } }
    var shortAge: String? { isFrozen ? tr("Frozen") : daysOffRoast.map { BeanAge.short($0) } }
    var ageSymbol: String { isFrozen ? "snowflake" : (isResting ? "hourglass" : "calendar") }
    var isPastPrime: Bool { daysOffRoast.map { BeanAge.phase($0) == .old } ?? false }

    var isResting: Bool { daysOffRoast.map { BeanAge.phase($0) == .resting } ?? false }

    var displayName: String { roaster.isEmpty ? name : "\(name) · \(roaster)" }
}

// MARK: - Equipment

enum EquipmentType: String, Codable, CaseIterable, Identifiable {
    case brewer, grinder, kettle, filter, scale, water
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .brewer: return tr("Brewers")
        case .grinder: return tr("Grinders")
        case .kettle: return tr("Kettles")
        case .filter: return tr("Filters")
        case .scale: return tr("Scales")
        case .water: return tr("Water")
        }
    }
    var symbol: String {
        switch self {
        case .brewer: return "cup.and.saucer.fill"
        case .grinder: return "gearshape.2.fill"
        case .kettle: return "flame.fill"
        case .filter: return "doc.fill"
        case .scale: return "scalemass.fill"
        case .water: return "drop.triangle.fill"
        }
    }
}

/// How fast water passes through a filter paper. This has a big effect on drawdown time.
enum FilterFlow: String, Codable, CaseIterable, Identifiable {
    case fast, medium, slow
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .fast: return tr("Fast")
        case .medium: return tr("Medium")
        case .slow: return tr("Slow")
        }
    }
}

/// How a grinder's setting is expressed.
enum GrindUnit: String, Codable, CaseIterable, Identifiable {
    case clicks, numbers, dial, microns
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .clicks: return tr("Clicks")
        case .numbers: return tr("Numbers")
        case .dial: return tr("Dial")
        case .microns: return tr("Microns")
        }
    }
    /// Suffix shown after the value, e.g. "24 clicks"
    var suffix: String { tr(englishSuffix) }
    fileprivate var englishSuffix: String {
        switch self {
        case .clicks: return "clicks"
        case .numbers, .dial: return ""
        case .microns: return "µm"
        }
    }
}

/// Description of a grinder's adjustment scale, so suggestions can be concrete ("try 22 clicks").
struct GrinderSpec: Hashable, Codable {
    var unit: GrindUnit = .clicks
    /// Smallest increment, e.g. 1 click or 0.1 on a dial.
    var step: Double = 1
    /// What a sensible small adjustment is for this grinder.
    var adjustStep: Double = 2
    /// Most grinders get finer as the number goes down.
    var finerIsLower: Bool = true
    /// Typical pour-over range, e.g. "20–30 clicks" (informational).
    var rangeNote: String = ""
    /// Sensible starting grind for filter coffee (presets), see `startingValue`.
    var defaultGrind: Double? = nil
    /// How far one smallest step moves the burrs, in µm. Used to translate settings between grinders (`GrindConverter`).
    var micronsPerStep: Double? = nil

    /// `rangeNote` as it is shown: those of the presets are translated.
    var shownRange: String { shownText(rangeNote) }

    /// "24" or "7.5", without the unit.
    func number(_ value: Double) -> String {
        let decimals = step < 1 ? (step < 0.1 ? 2 : 1) : 0
        return num(String(format: "%.\(decimals)f", value))
    }

    func format(_ value: Double) -> String {
        let number = number(value)
        return unit.suffix.isEmpty ? number : "\(number) \(unit.suffix)"
    }

    /// `format` in English whatever the language of the app, for the question to Claude.
    func plain(_ value: Double) -> String {
        let decimals = step < 1 ? (step < 0.1 ? 2 : 1) : 0
        let number = String(format: "%.\(decimals)f", value)
        return unit.englishSuffix.isEmpty ? number : "\(number) \(unit.englishSuffix)"
    }

    func formatDelta(_ delta: Double) -> String {
        let decimals = step < 1 ? (step < 0.1 ? 2 : 1) : 0
        let number = num(String(format: "%.\(decimals)f", abs(delta)))
        switch unit {
        case .clicks: return tr(abs(delta) == 1 ? "{n} click" : "{n} clicks", ["n": number])
        case .microns: return "\(number) µm"
        case .numbers, .dial: return number
        }
    }

    /// Moves `value` by `steps` adjustment-steps in the finer (negative) or coarser (positive) direction.
    func adjusted(_ value: Double, coarser: Bool, multiplier: Double = 1) -> Double {
        let delta = adjustStep * multiplier
        let signed = (coarser == finerIsLower) ? delta : -delta
        let raw = value + signed
        let snapped = (raw / step).rounded() * step
        return max(0, snapped)
    }
}

@Model
final class Equipment {
    var id: UUID = UUID()
    var name: String = ""
    var typeRaw: String = EquipmentType.brewer.rawValue
    var notes: String = ""
    var methodRaw: String?
    /// Filters only: flow speed of the paper.
    var filterFlowRaw: String?
    /// Filters only: roast level the paper is designed for (e.g. CAFEC roast-specific papers).
    var idealRoastRaw: String?
    /// Grinders only: adjustment scale.
    var grindUnitRaw: String = GrindUnit.clicks.rawValue
    var grindStep: Double = 1
    var grindAdjustStep: Double = 2
    var finerIsLower: Bool = true
    var grindRangeNote: String = ""
    var grindDefault: Double?
    var grindMicronsPerStep: Double?
    /// Water only: total hardness (GH) and alkalinity (KH) in mg/L as CaCO3.
    var waterHardness: Double?
    var waterAlkalinity: Double?
    var isFavorite: Bool = false
    var createdAt: Date = Date()
    /// Where imported gear came from, e.g. "beanconqueror:<uuid>".
    var externalID: String?

    init(name: String, type: EquipmentType, method: BrewMethod? = nil,
         filterFlow: FilterFlow? = nil, idealRoast: RoastLevel? = nil,
         grinder: GrinderSpec? = nil, notes: String = "") {
        self.name = name
        self.typeRaw = type.rawValue
        self.methodRaw = method?.rawValue
        self.filterFlowRaw = filterFlow?.rawValue
        self.idealRoastRaw = idealRoast?.rawValue
        self.notes = notes
        if let grinder { self.grinderSpec = grinder }
    }

    var grinderSpec: GrinderSpec {
        get {
            GrinderSpec(unit: GrindUnit(rawValue: grindUnitRaw) ?? .clicks,
                        step: grindStep > 0 ? grindStep : 1,
                        adjustStep: grindAdjustStep > 0 ? grindAdjustStep : 1,
                        finerIsLower: finerIsLower,
                        rangeNote: grindRangeNote,
                        defaultGrind: grindDefault,
                        micronsPerStep: grindMicronsPerStep)
        }
        set {
            grindUnitRaw = newValue.unit.rawValue
            grindStep = newValue.step
            grindAdjustStep = newValue.adjustStep
            finerIsLower = newValue.finerIsLower
            grindRangeNote = newValue.rangeNote
            grindDefault = newValue.defaultGrind
            grindMicronsPerStep = newValue.micronsPerStep
        }
    }

    var type: EquipmentType {
        get { EquipmentType(rawValue: typeRaw) ?? .brewer }
        set { typeRaw = newValue.rawValue }
    }

    /// An espresso machine (a brewer for the espresso method); listed apart from pour-over brewers.
    var isEspressoMachine: Bool { type == .brewer && method == .espresso }

    var method: BrewMethod? {
        get { methodRaw.flatMap(BrewMethod.init(rawValue:)) }
        set { methodRaw = newValue?.rawValue }
    }

    var filterFlow: FilterFlow? {
        get { filterFlowRaw.flatMap(FilterFlow.init(rawValue:)) }
        set { filterFlowRaw = newValue?.rawValue }
    }

    var idealRoast: RoastLevel? {
        get { idealRoastRaw.flatMap(RoastLevel.init(rawValue:)) }
        set { idealRoastRaw = newValue?.rawValue }
    }

    /// The notes as they are shown: those of the presets are translated, your own stay as they are.
    var shownNotes: String { shownText(notes) }

    var subtitle: String {
        switch type {
        case .filter:
            var parts: [String] = []
            if let filterFlow { parts.append(tr(filterFlow == .fast ? "Fast flow" : (filterFlow == .medium ? "Medium flow" : "Slow flow"))) }
            if let idealRoast { parts.append(idealRoast.forRoasts) }
            return parts.joined(separator: " · ")
        case .grinder:
            let spec = grinderSpec
            var text = tr("Adjust in steps of {step}", ["step": spec.formatDelta(spec.adjustStep)])
            if !spec.rangeNote.isEmpty { text += " · " + tr("pour-over {range}", ["range": spec.shownRange]) }
            return text
        case .brewer:
            return method?.displayName ?? ""
        case .water:
            guard let waterHardness, let waterAlkalinity else { return shownNotes }
            return WaterChemistry.summary(hardness: waterHardness, alkalinity: waterAlkalinity)
        default:
            return shownNotes
        }
    }
}

// MARK: - Brews

struct WeightSample: Codable, Hashable {
    /// Seconds since brew start.
    var t: Double
    /// Grams on the scale.
    var w: Double
}

enum TasteFeedback: String, Codable, CaseIterable, Identifiable {
    case perfect, sour, bitter, weak, strong, astringent, flat
    var id: String { rawValue }

    var title: String {
        switch self {
        case .perfect: return tr("Got the best out of it")
        case .sour: return tr("Too sour")
        case .bitter: return tr("Too bitter")
        case .weak: return tr("Too weak")
        case .strong: return tr("Too strong")
        case .astringent: return tr("Dry / astringent")
        case .flat: return tr("Flat / dull")
        }
    }

    var subtitle: String {
        switch self {
        case .perfect: return tr("Nothing left to change: these settings become your reference")
        case .sour: return tr("Sharp, salty, thin, short finish")
        case .bitter: return tr("Harsh, burnt, lingering bitterness")
        case .weak: return tr("Watery, lacking flavour")
        case .strong: return tr("Heavy, intense, muddy")
        case .astringent: return tr("Drying, rough, mouth-puckering")
        case .flat: return tr("Lifeless, hollow, no sparkle")
        }
    }

    var emoji: String {
        switch self {
        case .perfect: return "checkmark.seal.fill"
        case .sour: return "drop.triangle"
        case .bitter: return "flame"
        case .weak: return "drop"
        case .strong: return "bolt.fill"
        case .astringent: return "leaf"
        case .flat: return "minus.circle"
        }
    }
}

@Model
final class Brew {
    var id: UUID = UUID()
    var date: Date = Date()
    var recipeID: String = ""
    var recipeName: String = ""
    var recipeData: Data?
    var dose: Double = 0
    var targetWater: Double = 0
    var finalWeight: Double = 0
    var totalTime: Double = 0
    var waterTemp: Double = 0
    /// Free-text grind (used when no grinder is selected).
    var grindSetting: String = ""
    /// Numeric grind setting on the selected grinder's scale.
    var grindValue: Double?
    /// Grind suggested by the analysis after reviewing this brew. Pre-filled next time for the same bean and grinder.
    var suggestedGrind: Double?
    var brewerID: UUID?
    var brewerName: String = ""
    var grinderID: UUID?
    var grinderName: String = ""
    /// Snapshot of the grinder scale, so formatting and analysis survive deleting the grinder.
    var grinderSpecData: Data?
    var filterID: UUID?
    var filterName: String = ""
    /// Snapshot of the filter's properties so the analysis still works if the filter gets deleted.
    var filterFlowRaw: String?
    var filterIdealRoastRaw: String?
    var bean: Bean?
    var samplesData: Data?
    /// Espresso: pressure/temperature/flow from the machine, `[MachineSample]` as JSON.
    var machineSamplesData: Data?
    var usedScale: Bool = false
    /// Refractometer reading in % and the drink weight it was taken from (see `Extraction`).
    var tds: Double?
    var beverageWeight: Double?
    /// Milk drink: the milk weighed after the shot, in grams (the target is `recipe.milk`).
    var milkWeight: Double?
    /// Hario Switch: the coffee was poured back into the brewer and drawn through the bed a second time.
    var recirculated: Bool = false
    /// The water profile used (gear of type water).
    var waterID: UUID?
    var waterName: String = ""
    /// Whole stars, 0 = not rated. Set together with `stars` through `score`.
    var rating: Int = 0
    /// The exact rating (0.5–5, in tenths). 0 for brews rated before half stars existed.
    var stars: Double = 0
    /// How strong each `TasteAspect` came through (1–5, in tenths), e.g. "acidity:4.3,body:2".
    var tasteScoresRaw: String = ""
    var feedbackRaw: String = ""
    var notes: String = ""
    /// Where an imported brew came from, e.g. "beanconqueror:<uuid>". Prevents duplicates on re-import.
    var externalID: String?

    init() {}

    var recipe: Recipe? {
        get { recipeData.flatMap { try? JSONDecoder().decode(Recipe.self, from: $0) } }
        set { recipeData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    var samples: [WeightSample] {
        get { samplesData.flatMap { try? JSONDecoder().decode([WeightSample].self, from: $0) } ?? [] }
        set { samplesData = try? JSONEncoder().encode(newValue) }
    }

    var machineSamples: [MachineSample] {
        get { machineSamplesData.flatMap { try? JSONDecoder().decode([MachineSample].self, from: $0) } ?? [] }
        set { machineSamplesData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var feedback: Set<TasteFeedback> {
        get { Set(feedbackRaw.split(separator: ",").compactMap { TasteFeedback(rawValue: String($0)) }) }
        set { feedbackRaw = newValue.map(\.rawValue).sorted().joined(separator: ",") }
    }

    /// The exact rating, 0 = not rated.
    var score: Double {
        get { StarScore.score(rating: rating, stars: stars) }
        set {
            stars = StarScore.snapped(newValue)
            rating = StarScore.whole(stars)
        }
    }

    var tasteScores: [TasteAspect: Double] {
        get {
            var scores: [TasteAspect: Double] = [:]
            for entry in tasteScoresRaw.split(separator: ",") {
                let parts = entry.split(separator: ":")
                guard parts.count == 2, let aspect = TasteAspect(rawValue: String(parts[0])),
                      let value = Double(parts[1]), (1...5).contains(value) else { continue }
                scores[aspect] = value
            }
            return scores
        }
        set {
            tasteScoresRaw = TasteAspect.allCases
                .compactMap { aspect in newValue[aspect].map { "\(aspect.rawValue):\(StarScore.plain($0))" } }
                .joined(separator: ",")
        }
    }

    var filterFlow: FilterFlow? { filterFlowRaw.flatMap(FilterFlow.init(rawValue:)) }
    var filterIdealRoast: RoastLevel? { filterIdealRoastRaw.flatMap(RoastLevel.init(rawValue:)) }

    func setFilter(_ filter: Equipment?) {
        filterID = filter?.id
        filterName = filter?.name ?? ""
        filterFlowRaw = filter?.filterFlowRaw
        filterIdealRoastRaw = filter?.idealRoastRaw
    }

    func setGrinder(_ grinder: Equipment?) {
        grinderID = grinder?.id
        grinderName = grinder?.name ?? ""
        grinderSpec = grinder?.grinderSpec
    }

    var grinderSpec: GrinderSpec? {
        get { grinderSpecData.flatMap { try? JSONDecoder().decode(GrinderSpec.self, from: $0) } }
        set { grinderSpecData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    /// Human readable grind, e.g. "24 clicks" or the free text.
    var grindDisplay: String {
        if let grindValue {
            return (grinderSpec ?? GrinderSpec()).format(grindValue)
        }
        return grindSetting
    }

    var ratio: Double { dose > 0 ? finalWeight / dose : 0 }

    var isEspresso: Bool { recipe?.method.isEspresso ?? false }

    /// The weighed drink, or an estimate from the final weight.
    var effectiveBeverageWeight: Double {
        beverageWeight ?? Extraction.estimatedBeverage(finalWeight: finalWeight, dose: dose, espresso: isEspresso)
    }

    /// Extraction yield in % when a TDS reading was entered.
    var extractionYield: Double? {
        tds.flatMap { Extraction.yield(tds: $0, beverage: effectiveBeverageWeight, dose: dose) }
    }

    func setWater(_ water: Equipment?) {
        waterID = water?.id
        waterName = water?.name ?? ""
    }
    var isReviewed: Bool { rating > 0 || !feedbackRaw.isEmpty || !tasteScoresRaw.isEmpty }
}

// MARK: - Custom recipes

@Model
final class SavedRecipe {
    var id: String = UUID().uuidString
    var data: Data = Data()
    var createdAt: Date = Date()

    init(recipe: Recipe) {
        self.id = recipe.id
        self.data = (try? JSONEncoder().encode(recipe)) ?? Data()
    }

    /// Decoded defensively: stored data is always re-validated before use.
    var recipe: Recipe? {
        get { (try? JSONDecoder().decode(Recipe.self, from: data))?.validated() }
        set { if let newValue, let d = try? JSONEncoder().encode(newValue.validated()) { data = d } }
    }
}
