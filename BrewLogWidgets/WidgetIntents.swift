import AppIntents
import WidgetKit

// What "Edit Widget" offers. Every setting has a default, so widgets placed before 3.1 keep working.

extension WidgetTap: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Action"
    static let caseDisplayRepresentations: [WidgetTap: DisplayRepresentation] = [
        .start: "Start the brew",
        .brew: "Open the Brew tab",
        .weigh: "Quick weigh",
        .journal: "Open the journal",
        .beans: "Open the beans",
    ]
}

extension WidgetLook: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Color"
    static let caseDisplayRepresentations: [WidgetLook: DisplayRepresentation] = [
        .colorful: "Matches the coffee",
        .accent: "App color",
        .plain: "Plain",
    ]
}

extension NextBrewDetail: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Detail"
    static let caseDisplayRepresentations: [NextBrewDetail: DisplayRepresentation] = [
        .beans: "Beans",
        .lastCup: "Last cup",
        .today: "Cups today",
        .nothing: "Nothing",
    ]
}

extension StatsNumber: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Number"
    static let caseDisplayRepresentations: [StatsNumber: DisplayRepresentation] = [
        .week: "Cups this week",
        .today: "Cups today",
        .streak: "Days in a row",
        .rating: "Average rating",
    ]
}

extension WeekStyle: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Week"
    static let caseDisplayRepresentations: [WeekStyle: DisplayRepresentation] = [
        .beans: "Beans",
        .bars: "Bars",
    ]
}

extension CupChoice: AppEnum {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Cup"
    static let caseDisplayRepresentations: [CupChoice: DisplayRepresentation] = [
        .latest: "Latest",
        .best: "Best rated",
    ]
}

/// An open bag to choose from.
struct BeanChoice: AppEntity {
    let id: String
    let name: String
    let roaster: String

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Beans"
    static var defaultQuery = BeanChoiceQuery()

    var displayRepresentation: DisplayRepresentation {
        roaster.isEmpty ? DisplayRepresentation(title: "\(name)") : DisplayRepresentation(title: "\(name)", subtitle: "\(roaster)")
    }
}

struct BeanChoiceQuery: EntityQuery {
    private var all: [BeanChoice] {
        (SharedStore.load()?.shelf ?? []).compactMap { bean in
            bean.id.map { BeanChoice(id: $0, name: bean.name, roaster: bean.roaster) }
        }
    }

    func entities(for identifiers: [String]) async throws -> [BeanChoice] {
        let open = all
        // A finished bag stays chosen; the widget shows the one on the Brew tab instead.
        return identifiers.map { id in open.first { $0.id == id } ?? BeanChoice(id: id, name: "Finished beans", roaster: "") }
    }

    func suggestedEntities() async throws -> [BeanChoice] { all }
}

struct NextBrewIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Next brew" }
    static var description: IntentDescription { "The recipe set up on the Brew tab." }

    @Parameter(title: "Below the recipe", default: .beans)
    var detail: NextBrewDetail

    @Parameter(title: "On tap", default: .start)
    var tap: WidgetTap

    @Parameter(title: "Color", default: .colorful)
    var look: WidgetLook
}

struct CupIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Last cup" }
    static var description: IntentDescription { "A brew with its pour curve." }

    @Parameter(title: "Cup", default: .latest)
    var cup: CupChoice

    @Parameter(title: "On tap", default: .journal)
    var tap: WidgetTap

    @Parameter(title: "Color", default: .colorful)
    var look: WidgetLook
}

struct StatsIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Coffee stats" }
    static var description: IntentDescription { "Your cups, streak and ratings." }

    @Parameter(title: "Main number", default: .week)
    var number: StatsNumber

    @Parameter(title: "Week as", default: .beans)
    var week: WeekStyle

    @Parameter(title: "On tap", default: .start)
    var tap: WidgetTap

    @Parameter(title: "Color", default: .colorful)
    var look: WidgetLook
}

struct BeansIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Beans left" }
    static var description: IntentDescription { "Without a choice it shows the beans on the Brew tab." }

    @Parameter(title: "Beans")
    var bean: BeanChoice?

    @Parameter(title: "On tap", default: .beans)
    var tap: WidgetTap

    @Parameter(title: "Color", default: .colorful)
    var look: WidgetLook
}

struct QuickIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Quick start" }
    static var description: IntentDescription { "Small and Lock Screen widgets have the first button, the medium one has all three." }

    @Parameter(title: "First button", default: .start)
    var first: WidgetTap

    @Parameter(title: "Second button", default: .weigh)
    var second: WidgetTap

    @Parameter(title: "Third button", default: .journal)
    var third: WidgetTap

    @Parameter(title: "Color", default: .colorful)
    var look: WidgetLook
}
