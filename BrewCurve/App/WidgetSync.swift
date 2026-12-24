import Foundation
import SwiftData
import WidgetKit

/// Keeps the Home and Lock Screen widgets up to date (see `WidgetSnapshot`).
enum WidgetSync {
    /// The widgets show (and "Brew" starts) the mode selected on the Brew tab.
    @MainActor
    static func update(context: ModelContext, pourOver: BrewSetup, espresso: BrewSetup) {
        let mode = BrewMode(rawValue: UserDefaults.standard.string(forKey: SettingsKey.brewMode) ?? "") ?? .filter
        update(context: context, setup: mode == .espresso ? espresso : pourOver)
    }

    /// Called when the app goes to the background and after a brew is saved.
    @MainActor
    static func update(context: ModelContext, setup: BrewSetup) {
        let selectedBeanID = setup.beanID
        var last = FetchDescriptor<Brew>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        last.fetchLimit = 1
        let brew = (try? context.fetch(last))?.first

        // The bean selected on the Brew tab, else the one of the last brew.
        var bean = brew?.bean
        if let selectedBeanID {
            let id = selectedBeanID
            var selected = FetchDescriptor<Bean>(predicate: #Predicate { $0.id == id })
            selected.fetchLimit = 1
            if let found = (try? context.fetch(selected))?.first, !found.isArchived { bean = found }
        }

        let weekAgo = Date().addingTimeInterval(-7 * 86_400)
        let recent = FetchDescriptor<Brew>(predicate: #Predicate { $0.date >= weekAgo })
        // Enough history for the streak and the 7-day chart.
        let since = Date().addingTimeInterval(-120 * 86_400)
        let history = (try? context.fetch(FetchDescriptor<Brew>(predicate: #Predicate { $0.date >= since }))) ?? []
        // The open bags, the shown one first.
        var open = FetchDescriptor<Bean>(predicate: #Predicate { !$0.isArchived }, sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        open.fetchLimit = 12
        var shelf = (try? context.fetch(open)) ?? []
        if let bean, !bean.isArchived { shelf = [bean] + shelf.filter { $0.id != bean.id } }
        let photos = copyPhotos(of: shelf + (bean.map { [$0] } ?? []))
        let best = history.filter { $0.score > 0 }.max { ($0.score, $0.date) < ($1.score, $1.date) }
        let accent = AccentChoice.current.hex
        let snapshot = WidgetSnapshot(
            lastBrew: brew.map(cup),
            bean: bean.map { info($0, photo: photos[$0.id]) },
            next: bean.flatMap(nextBrew),
            brewsThisWeek: (try? context.fetchCount(recent)) ?? 0,
            activity: history.sorted { $0.date > $1.date }.prefix(400).map { WidgetSnapshot.Activity(date: $0.date, rating: $0.score) },
            setup: WidgetSnapshot.Setup(recipeName: setup.recipe.name, dose: setup.dose, method: setup.recipe.method.rawValue,
                                        water: setup.recipe.dose > 0 ? setup.recipe.water * setup.dose / setup.recipe.dose : nil,
                                        temperature: setup.waterTemp),
            best: best.map(cup),
            shelf: shelf.map { info($0, photo: photos[$0.id]) },
            accent: WidgetSnapshot.Accent(light: accent.light, dark: accent.dark),
            language: Lang.current)

        // Widget reloads are budgeted by iOS: only when something changed.
        if var previous = SharedStore.load() {
            previous.updated = snapshot.updated
            if previous == snapshot { return }
        }
        SharedStore.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func cup(_ brew: Brew) -> WidgetSnapshot.LastBrew {
        let curve = SparklineCache.reduce(brew.samples)
        return WidgetSnapshot.LastBrew(recipeName: brew.recipeName, date: brew.date, rating: brew.score,
                                       grind: brew.grindDisplay, ratio: brew.ratio, method: brew.recipe?.method.rawValue,
                                       dose: brew.dose, water: brew.finalWeight, time: brew.totalTime,
                                       beanName: brew.bean?.name, curve: curve.isEmpty ? nil : curve)
    }

    private static func info(_ bean: Bean, photo: String?) -> WidgetSnapshot.BeanInfo {
        WidgetSnapshot.BeanInfo(name: bean.name, roaster: bean.roaster, roastDate: bean.isFrozen ? nil : bean.roastDate,
                                remaining: bean.remaining, bagWeight: bean.bagWeight,
                                lastDose: (bean.brews ?? []).max(by: { $0.date < $1.date })?.dose,
                                id: bean.id.uuidString, process: bean.process.rawValue,
                                roastColor: BeanPlaceholder.hex(bean.roastLevel), photo: photo, isFrozen: bean.isFrozen)
    }

    /// Puts a small copy of each photo where the widgets can read it (they can't open the app's database) and
    /// removes copies no bean uses anymore. Returns the file names by bean.
    private static func copyPhotos(of beans: [Bean]) -> [UUID: String] {
        guard let folder = SharedStore.photoFolder else { return [:] }
        let files = FileManager.default
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        var names: [UUID: String] = [:]
        for bean in beans where names[bean.id] == nil {
            guard let photo = bean.photo else { continue }
            // The size in the name: a changed photo gets a new file.
            let name = "\(bean.id.uuidString)-\(photo.count).jpg"
            let url = folder.appendingPathComponent(name)
            if !files.fileExists(atPath: url.path) {
                guard let image = BeanPhoto.image(from: photo), let small = BeanPhoto.jpeg(from: image, maxPixels: 360) else { continue }
                do { try small.write(to: url, options: .atomic) } catch { continue }
            }
            names[bean.id] = name
        }
        let used = Set(names.values)
        for old in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where !used.contains(old) {
            try? files.removeItem(at: folder.appendingPathComponent(old))
        }
        return names
    }

    /// The bean's last brew: its recipe and the grind to use next (the review's suggestion, else the same grind).
    private static func nextBrew(for bean: Bean) -> WidgetSnapshot.NextBrew? {
        guard let last = (bean.brews ?? []).max(by: { $0.date < $1.date }) else { return nil }
        var grind = last.grindDisplay
        if let suggested = last.suggestedGrind { grind = (last.grinderSpec ?? GrinderSpec()).format(suggested) }
        return WidgetSnapshot.NextBrew(recipeName: last.recipeName, grind: grind)
    }
}
