import Foundation
import Observation
import SwiftData

/// Deleted brews, kept for 30 days so a slip of the finger costs nothing. Each one is a small backup file of its own
/// (`BrewCurveBackup`), outside the database: nothing else in the app has to know about deleted brews.
@MainActor
@Observable
final class BrewTrash {
    static let shared = BrewTrash(folder: URL.applicationSupportDirectory.appending(path: "DeletedBrews"))
    nonisolated static let days = 30

    struct Entry: Codable, Identifiable, Equatable {
        let id: UUID
        let deletedAt: Date
        let date: Date
        let recipeName: String
        let beanName: String
        /// Grams that went back into the bag with it (a discarded brew); taken out again when it is restored.
        let putBack: Double
        let backup: Data

        func daysLeft(now: Date = Date()) -> Int {
            max(0, BrewTrash.days - Int(now.timeIntervalSince(deletedAt) / 86_400))
        }
    }

    /// The newest first.
    private(set) var entries: [Entry] = []
    /// What the Undo banner offers for a few seconds.
    private(set) var justDeleted: [Entry] = []
    /// Brews were just kept because their trash file couldn't be written (storage full); shown as long as the banner.
    private(set) var deleteFailed = false

    @ObservationIgnored private let folder: URL
    @ObservationIgnored private var bannerTask: Task<Void, Never>?

    init(folder: URL, now: Date = Date()) {
        self.folder = folder
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        entries = files
            .compactMap { file in (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Entry.self, from: $0) } }
            .sorted { $0.deletedAt > $1.deletedAt }
        purge(now: now)
    }

    /// `putBack`: the coffee goes back into its bag (the brew never really happened).
    /// A brew that can't be put in the trash isn't deleted.
    func delete(_ brews: [Brew], from context: ModelContext, putBack: Bool = false, now: Date = Date()) {
        var deleted: [Entry] = []
        var failed = false
        for brew in brews {
            var backup = BrewCurveBackup()
            backup.add(brew)
            guard let data = try? backup.encoded() else {
                failed = true
                continue
            }
            let entry = Entry(id: brew.id, deletedAt: now, date: brew.date, recipeName: brew.recipeName,
                              beanName: brew.bean?.displayName ?? "", putBack: putBack && brew.bean != nil ? brew.dose : 0, backup: data)
            do { try store(entry) } catch {
                failed = true
                continue
            }
            deleted.append(entry)
            if putBack, let bean = brew.bean { bean.remaining += brew.dose }
            ReviewReminder.shared.cancel(brewID: brew.id)
            context.delete(brew)
        }
        try? context.save()
        entries = deleted + entries.filter { old in !deleted.contains { $0.id == old.id } }
        purge(now: now)
        showBanner(deleted, failed: failed)
    }

    func restore(_ restored: [Entry], into context: ModelContext) {
        for entry in restored {
            guard let backup = try? BrewCurveBackup.decode(entry.backup),
                  (try? DataImporter.importBackup(backup, into: context)) != nil else { continue }
            if entry.putBack > 0 {
                let id = entry.id
                let brew = try? context.fetch(FetchDescriptor<Brew>(predicate: #Predicate { $0.id == id })).first
                if let bean = brew?.bean { bean.remaining = max(0, bean.remaining - entry.putBack) }
                try? context.save()
            }
            remove(entry)
        }
    }

    /// For good.
    func remove(_ entry: Entry) {
        try? FileManager.default.removeItem(at: file(entry))
        entries.removeAll { $0.id == entry.id }
        justDeleted.removeAll { $0.id == entry.id }
    }

    func undo(into context: ModelContext) {
        bannerTask?.cancel()
        restore(justDeleted, into: context)
        justDeleted = []
        deleteFailed = false
    }

    private func purge(now: Date) {
        for entry in entries where entry.daysLeft(now: now) == 0 { remove(entry) }
    }

    private func file(_ entry: Entry) -> URL { folder.appending(path: "\(entry.id.uuidString).json") }

    private func store(_ entry: Entry) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(entry).write(to: file(entry), options: .atomic)
    }

    private func showBanner(_ deleted: [Entry], failed: Bool) {
        justDeleted = deleted
        deleteFailed = failed
        bannerTask?.cancel()
        bannerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            self?.justDeleted = []
            self?.deleteFailed = false
        }
    }
}
