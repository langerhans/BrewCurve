import Foundation
import SwiftData

/// Imports files the user picks: BrewCurve backups, recipe files, GaggiMate profiles and Beanconqueror backups,
/// and exports the BrewCurve backup. The file type is detected from the contents, so one "Import" button handles all.
@MainActor
enum DataImporter {
    struct Summary: Equatable {
        var recipesAdded = 0
        var recipesUpdated = 0
        var beans = 0
        var brewers = 0
        var grinders = 0
        var brews = 0
        /// Brews that were already imported earlier.
        var skippedBrews = 0

        var message: String {
            var parts: [String] = []
            func add(_ count: Int, _ text: String) {
                if count > 0 { parts.append(text) }
            }
            add(recipesAdded, tr(recipesAdded == 1 ? "{n} new recipe" : "{n} new recipes", ["n": recipesAdded]))
            add(recipesUpdated, tr(recipesUpdated == 1 ? "{n} updated recipe" : "{n} updated recipes", ["n": recipesUpdated]))
            add(brews, tr(brews == 1 ? "{n} brew" : "{n} brews", ["n": brews]))
            add(beans, tr(beans == 1 ? "{n} bean" : "{n} beans", ["n": beans]))
            add(grinders, tr(grinders == 1 ? "{n} grinder" : "{n} grinders", ["n": grinders]))
            add(brewers, tr(brewers == 1 ? "{n} brewer" : "{n} brewers", ["n": brewers]))
            var text = parts.isEmpty ? tr("Nothing new to import.") : tr("Imported {items}.", ["items": parts.joined(separator: ", ")])
            if skippedBrews > 0 {
                text += " " + tr(skippedBrews == 1 ? "{n} brew was already in your journal." : "{n} brews were already in your journal.",
                                 ["n": skippedBrews])
            }
            return text
        }
    }

    enum ImportError: LocalizedError {
        case tooLarge
        case noProfiles

        var errorDescription: String? {
            switch self {
            case .tooLarge: return tr("This file is too large to import.")
            case .noProfiles: return tr("No brew profiles found. Utility profiles like flush or descale aren't imported.")
            }
        }
    }

    static let maxFileSize = 200 * 1024 * 1024
    private static let beanconquerorPrefix = "beanconqueror:"

    /// Reads a file from the document picker (security-scoped URL) and imports it.
    static func importFile(at url: URL, into context: ModelContext) throws -> Summary {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maxFileSize {
            throw ImportError.tooLarge
        }
        return try importData(Data(contentsOf: url), into: context)
    }

    static func importData(_ data: Data, into context: ModelContext) throws -> Summary {
        guard data.count <= maxFileSize else { throw ImportError.tooLarge }
        if ZipArchive.isZip(data) {
            return try importBeanconqueror(BeanconquerorBackup.parse(data), into: context)
        }
        if let object = try? JSONSerialization.jsonObject(with: data) {
            if BeanconquerorBackup.looksLikeBackup(object), let dict = object as? [String: Any] {
                return try importBeanconqueror(BeanconquerorBackup.parse(dict), into: context)
            }
            if BrewCurveBackup.looksLikeBackup(object) {
                return try importBackup(BrewCurveBackup.decode(data), into: context)
            }
            if GaggiMateProfile.looksLikeProfiles(object) {
                let recipes = GaggiMateProfile.recipes(from: object)
                guard !recipes.isEmpty else { throw ImportError.noProfiles }
                return try importRecipes(recipes, into: context)
            }
        }
        return try importRecipes(RecipeFile.decode(data), into: context)
    }

    // MARK: BrewCurve backup

    /// Merges a backup: what isn't there yet (by id) is added, nothing is replaced or deleted.
    static func importBackup(_ backup: BrewCurveBackup, into context: ModelContext) throws -> Summary {
        var summary = Summary()
        var beans: [UUID: Bean] = [:]
        for bean in try context.fetch(FetchDescriptor<Bean>()) { beans[bean.id] = bean }
        var gear = try Set(context.fetch(FetchDescriptor<Equipment>()).map(\.id))
        var brews = try Set(context.fetch(FetchDescriptor<Brew>()).map(\.id))
        let uuid = BrewCurveBackup.uuid(for:)

        for record in backup.beans {
            let id = uuid(record.id)
            if let existing = beans[id] {
                // Nothing is replaced, but a photo the bean doesn't have yet is added.
                if existing.photo == nil, let photo = backup.photos[record.id] { existing.photo = photo }
                continue
            }
            let bean = Bean(name: record.name, roaster: record.roaster)
            bean.id = id
            bean.origin = record.origin
            bean.varietal = record.varietal
            bean.process = record.process
            bean.roastLevel = record.roastLevel
            bean.roastDate = record.roastDate
            bean.tastingNotes = record.tastingNotes
            bean.notes = record.notes
            bean.bagWeight = record.bagWeight
            bean.remaining = record.remaining
            bean.isArchived = record.isArchived
            bean.createdAt = record.createdAt
            bean.externalID = record.externalId
            bean.verdict = record.verdict
            bean.buyAgain = record.buyAgain
            bean.frozenAt = record.frozenAt
            bean.price = record.price
            if let photo = backup.photos[record.id] { bean.photo = photo }
            context.insert(bean)
            beans[id] = bean
            summary.beans += 1
        }

        for record in backup.equipment {
            let id = uuid(record.id)
            guard !gear.contains(id) else { continue }
            let item = Equipment(name: record.name, type: record.type, method: record.method,
                                 filterFlow: record.filterFlow, idealRoast: record.idealRoast,
                                 grinder: record.grinder, notes: record.notes)
            item.id = id
            item.isFavorite = record.isFavorite ?? false
            item.waterHardness = record.waterHardness
            item.waterAlkalinity = record.waterAlkalinity
            item.createdAt = record.createdAt
            item.externalID = record.externalId
            context.insert(item)
            gear.insert(id)
            if record.type == .grinder { summary.grinders += 1 }
            if record.type == .brewer { summary.brewers += 1 }
        }

        for record in backup.brews {
            let id = uuid(record.id)
            guard !brews.contains(id) else {
                summary.skippedBrews += 1
                continue
            }
            let brew = Brew()
            context.insert(brew)
            brew.id = id
            brew.date = record.date
            brew.recipeID = record.recipeId
            brew.recipeName = record.recipeName
            brew.recipe = record.recipe
            brew.dose = record.dose
            brew.targetWater = record.targetWater
            brew.finalWeight = record.finalWeight
            brew.totalTime = record.totalTime
            brew.waterTemp = record.waterTemp
            brew.grindSetting = record.grindSetting
            brew.grindValue = record.grindValue
            brew.suggestedGrind = record.suggestedGrind
            brew.brewerID = record.brewerId.map(uuid)
            brew.brewerName = record.brewerName
            brew.grinderID = record.grinderId.map(uuid)
            brew.grinderName = record.grinderName
            brew.grinderSpec = record.grinderSpec
            brew.filterID = record.filterId.map(uuid)
            brew.filterName = record.filterName
            brew.filterFlowRaw = record.filterFlow?.rawValue
            brew.filterIdealRoastRaw = record.filterIdealRoast?.rawValue
            brew.bean = record.beanId.flatMap { beans[uuid($0)] }
            brew.usedScale = record.usedScale
            brew.tds = record.tds
            brew.beverageWeight = record.beverageWeight
            brew.milkWeight = record.milkWeight
            brew.recirculated = record.recirculated ?? false
            brew.waterID = record.waterId.map(uuid)
            brew.waterName = record.waterName
            brew.score = record.stars ?? Double(record.rating)
            for (key, value) in record.tasteScores ?? [:] {
                if let aspect = TasteAspect(rawValue: key) { brew.tasteScores[aspect] = value }
            }
            brew.feedback = Set(record.feedback)
            brew.notes = record.notes
            brew.externalID = record.externalId
            if let samples = backup.samples[record.id], !samples.isEmpty { brew.samples = samples }
            brew.machineSamples = backup.machine[record.id] ?? []
            brews.insert(id)
            summary.brews += 1
        }

        try context.save()
        if !backup.customRecipes.isEmpty {
            summary.recipesAdded = try importRecipes(backup.customRecipes, into: context, replace: false).recipesAdded
        }
        return summary
    }

    /// Everything as one BrewCurve backup file, the format shared with Android and the web app.
    static func exportBackup(from context: ModelContext, exportedAt: Date = Date(), includePhotos: Bool = true,
                             pretty: Bool = false) throws -> Data {
        let id = BrewCurveBackup.idString
        var backup = BrewCurveBackup()
        let beans = try context.fetch(FetchDescriptor<Bean>(sortBy: [SortDescriptor(\.createdAt)]))
        backup.beans = beans.map {
            BrewCurveBackup.BeanRecord(
                id: id($0.id), name: $0.name, roaster: $0.roaster, origin: $0.origin, varietal: $0.varietal,
                process: $0.process, roastLevel: $0.roastLevel, roastDate: $0.roastDate, tastingNotes: $0.tastingNotes,
                notes: $0.notes, bagWeight: $0.bagWeight, remaining: $0.remaining, isArchived: $0.isArchived,
                createdAt: $0.createdAt, externalId: $0.externalID, verdict: $0.verdict, buyAgain: $0.buyAgain,
                frozenAt: $0.frozenAt, price: $0.price)
        }
        for bean in beans where includePhotos {
            if let photo = bean.photo, BrewCurveBackup.isPhoto(photo) { backup.photos[id(bean.id)] = photo }
        }
        backup.equipment = try context.fetch(FetchDescriptor<Equipment>(sortBy: [SortDescriptor(\.createdAt)])).map {
            BrewCurveBackup.GearRecord(
                id: id($0.id), name: $0.name, type: $0.type, notes: $0.notes, method: $0.method,
                filterFlow: $0.filterFlow, idealRoast: $0.idealRoast, grinder: $0.grinderSpec,
                waterHardness: $0.waterHardness, waterAlkalinity: $0.waterAlkalinity, isFavorite: $0.isFavorite, createdAt: $0.createdAt, externalId: $0.externalID)
        }
        for brew in try context.fetch(FetchDescriptor<Brew>(sortBy: [SortDescriptor(\.date)])) {
            backup.add(brew)
        }
        backup.customRecipes = try context.fetch(FetchDescriptor<SavedRecipe>(sortBy: [SortDescriptor(\.createdAt)]))
            .compactMap(\.recipe)
        return try backup.encoded(exportedAt: exportedAt, pretty: pretty)
    }

    /// Suggested file name without extension, e.g. "brewcurve-backup-2026-10-17" (same as the web app).
    static func backupFileName(date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return "brewcurve-backup-\(formatter.string(from: date))"
    }

    // MARK: Recipes

    /// Adds recipes. One of your own with the same id is updated from a recipe file, but stays as it is when a backup
    /// is merged (`replace` false).
    static func importRecipes(_ recipes: [Recipe], into context: ModelContext, replace: Bool = true) throws -> Summary {
        var summary = Summary()
        var saved: [String: SavedRecipe] = [:]
        for item in try context.fetch(FetchDescriptor<SavedRecipe>()) { saved[item.id] = item }

        for var recipe in recipes {
            recipe.isCustom = true
            // A file can't replace a built-in recipe. It becomes a copy instead.
            if RecipeLibrary.preset(id: recipe.id) != nil { recipe.id = "custom-\(UUID().uuidString)" }
            if let existing = saved[recipe.id] {
                guard replace else { continue }
                existing.recipe = recipe
                summary.recipesUpdated += 1
            } else {
                let item = SavedRecipe(recipe: recipe)
                context.insert(item)
                saved[recipe.id] = item
                summary.recipesAdded += 1
            }
        }
        try context.save()
        return summary
    }

    // MARK: Beanconqueror

    static func importBeanconqueror(_ backup: BeanconquerorBackup, into context: ModelContext) throws -> Summary {
        var summary = Summary()
        let prefix = beanconquerorPrefix
        let existingGear = try context.fetch(FetchDescriptor<Equipment>())
        let importedBrews = try Set(context.fetch(FetchDescriptor<Brew>()).compactMap(\.externalID))

        var beans: [String: Bean] = [:]
        for bean in try context.fetch(FetchDescriptor<Bean>()) {
            if let id = bean.externalID { beans[id] = bean }
        }
        var gear: [String: Equipment] = [:]
        for item in existingGear {
            if let id = item.externalID { gear[id] = item }
        }

        /// Gear with the same name that is already in BrewCurve is reused instead of added twice.
        func existing(_ type: EquipmentType, named name: String) -> Equipment? {
            existingGear.first { $0.type == type && $0.name.caseInsensitiveCompare(name) == .orderedSame }
        }

        for mill in backup.mills {
            let key = prefix + mill.uuid
            let name = mill.name.sanitized(maxLength: InputLimits.maxNameLength)
            guard gear[key] == nil, !name.isEmpty else { continue }
            if let match = existing(.grinder, named: name) {
                gear[key] = match
                continue
            }
            // Use the preset's scale when the grinder is a known model, e.g. "Comandante C40".
            let preset = EquipmentPreset.grinders.first {
                name.localizedCaseInsensitiveContains($0.name) || (name.count >= 4 && $0.name.localizedCaseInsensitiveContains(name))
            }
            let grinder = Equipment(name: name, type: .grinder, grinder: preset?.grinder ?? GrinderSpec(),
                                    notes: mill.note.sanitized(maxLength: InputLimits.maxLongText))
            grinder.externalID = key
            context.insert(grinder)
            gear[key] = grinder
            summary.grinders += 1
        }

        let usedPreparations = Set(backup.brews.map(\.preparationID))
        for preparation in backup.preparations where !preparation.finished || usedPreparations.contains(preparation.uuid) {
            let key = prefix + preparation.uuid
            let name = preparation.name.sanitized(maxLength: InputLimits.maxNameLength)
            guard gear[key] == nil, !name.isEmpty else { continue }
            if let match = existing(.brewer, named: name) {
                gear[key] = match
                continue
            }
            let brewer = Equipment(name: name, type: .brewer, method: BeanconquerorBackup.method(from: preparation.type))
            brewer.externalID = key
            context.insert(brewer)
            gear[key] = brewer
            summary.brewers += 1
        }

        for item in backup.beans {
            let key = prefix + item.uuid
            guard beans[key] == nil else { continue }
            let name = item.name.sanitized(maxLength: InputLimits.maxNameLength)
            let bean = Bean(name: name.isEmpty ? tr("Imported beans") : name,
                            roaster: item.roaster.sanitized(maxLength: InputLimits.maxNameLength))
            bean.origin = [item.country, item.region]
                .map { $0.sanitized(maxLength: InputLimits.maxNameLength) }
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
            bean.varietal = item.variety.sanitized(maxLength: InputLimits.maxNameLength)
            if let process = BeanconquerorBackup.process(from: item.processing) { bean.process = process }
            if let roast = BeanconquerorBackup.roastLevel(from: item.roast) { bean.roastLevel = roast }
            bean.roastDate = item.roastingDate
            bean.tastingNotes = item.aromatics.sanitized(maxLength: InputLimits.maxShortText)
            bean.notes = item.note.sanitized(maxLength: InputLimits.maxLongText)
            bean.bagWeight = item.weight > 0 ? item.weight.clamped(1, InputLimits.maxBagWeight) : 250
            let used = backup.brews.filter { $0.beanID == item.uuid }.map(\.dose).reduce(0, +)
            bean.remaining = item.finished ? 0 : max(0, bean.bagWeight - used.clamped(0, InputLimits.maxBagWeight))
            bean.isArchived = item.finished
            bean.createdAt = item.roastingDate ?? Date()
            bean.externalID = key
            context.insert(bean)
            beans[key] = bean
            summary.beans += 1
        }

        for item in backup.brews {
            let key = prefix + item.uuid
            guard !importedBrews.contains(key) else {
                summary.skippedBrews += 1
                continue
            }
            let brew = Brew()
            context.insert(brew)
            brew.externalID = key
            brew.date = item.date.timeIntervalSince1970 > 0 ? item.date : Date()
            let brewer = gear[prefix + item.preparationID]
            brew.recipeID = "beanconqueror"
            brew.recipeName = brewer?.name ?? "Beanconqueror"
            brew.brewerID = brewer?.id
            brew.brewerName = brewer?.name ?? ""
            brew.dose = item.dose.clamped(0, InputLimits.maxDose)
            // Espresso is measured in the cup (beverage weight), filter coffee by the water poured.
            let espresso = brewer?.method?.isEspresso ?? false
            let primary = espresso ? item.beverage : item.water
            let fallback = espresso ? item.water : item.beverage
            let water = (primary > 0 ? primary : fallback).clamped(0, InputLimits.maxWater)
            brew.targetWater = water
            brew.finalWeight = water
            brew.totalTime = item.time.clamped(0, InputLimits.maxBrewSeconds)
            brew.waterTemp = item.temperature.clamped(0, 100)
            if item.tds > 0 { brew.tds = item.tds.clamped(0, Extraction.Limits.maxTDS) }
            if !espresso, item.beverage > 0, item.water > 0 { brew.beverageWeight = item.beverage.clamped(0, InputLimits.maxWater) }
            brew.grindSetting = item.grindSize.sanitized(maxLength: InputLimits.maxShortText)
            if let grinder = gear[prefix + item.millID] {
                brew.setGrinder(grinder)
                brew.grindValue = BeanconquerorBackup.grindValue(from: item.grindSize)
            }
            brew.bean = beans[prefix + item.beanID]
            brew.rating = backup.stars(for: item.rating)
            brew.notes = item.note.sanitized(maxLength: InputLimits.maxLongText)
            summary.brews += 1
        }

        try context.save()
        return summary
    }
}

extension BrewCurveBackup {
    /// A brew with its curves. Its bean, gear and photo are not included, only their ids.
    mutating func add(_ brew: Brew) {
        let id = BrewCurveBackup.idString
        let key = id(brew.id)
        let half = brew.score != Double(brew.rating)
        let scores = Dictionary(uniqueKeysWithValues: brew.tasteScores.map { ($0.key.rawValue, $0.value) })
        brews.append(BrewRecord(
            id: key, date: brew.date, recipeId: brew.recipeID, recipeName: brew.recipeName, recipe: brew.recipe,
            dose: brew.dose, targetWater: brew.targetWater, finalWeight: brew.finalWeight, totalTime: brew.totalTime,
            waterTemp: brew.waterTemp, grindSetting: brew.grindSetting, grindValue: brew.grindValue,
            suggestedGrind: brew.suggestedGrind, brewerId: brew.brewerID.map(id), brewerName: brew.brewerName,
            grinderId: brew.grinderID.map(id), grinderName: brew.grinderName, grinderSpec: brew.grinderSpec,
            filterId: brew.filterID.map(id), filterName: brew.filterName, filterFlow: brew.filterFlow,
            filterIdealRoast: brew.filterIdealRoast, beanId: brew.bean.map { id($0.id) }, usedScale: brew.usedScale,
            tds: brew.tds, beverageWeight: brew.beverageWeight, milkWeight: brew.milkWeight,
            recirculated: brew.recirculated ? true : nil, waterId: brew.waterID.map(id), waterName: brew.waterName,
            rating: brew.rating, stars: half ? brew.score : nil,
            tasteScores: scores.isEmpty ? nil : scores, feedback: brew.feedback.sorted { $0.rawValue < $1.rawValue }, notes: brew.notes,
            externalId: brew.externalID))
        let curve = brew.samples
        if !curve.isEmpty { samples[key] = curve }
        let machineCurve = brew.machineSamples
        if !machineCurve.isEmpty { machine[key] = machineCurve }
    }
}
