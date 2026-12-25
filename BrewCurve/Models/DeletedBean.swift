import Foundation
import SwiftData

/// A bean that was just deleted, held in memory so Undo can bring it back. Deleting it clears the link of its brews,
/// so those are remembered too.
@MainActor
struct DeletedBean {
    let name: String
    private let copy: Bean
    private let brewIDs: [UUID]

    /// Deletes the bean.
    init(deleting bean: Bean, from context: ModelContext) {
        name = bean.name
        copy = bean.detachedCopy()
        brewIDs = (bean.brews ?? []).map(\.id)
        context.delete(bean)
        try? context.save()
    }

    func restore(into context: ModelContext) {
        let id = copy.id
        // An import or Git sync may have brought it back in the meantime.
        let existing = try? context.fetch(FetchDescriptor<Bean>(predicate: #Predicate { $0.id == id })).first
        let bean = existing ?? copy
        if existing == nil { context.insert(bean) }
        let ids = brewIDs
        let brews = (try? context.fetch(FetchDescriptor<Brew>(predicate: #Predicate { ids.contains($0.id) }))) ?? []
        // A brew that got other beans since then keeps them.
        for brew in brews where brew.bean == nil { brew.bean = bean }
        try? context.save()
    }
}

private extension Bean {
    /// Everything but the brews, outside the database.
    func detachedCopy() -> Bean {
        let copy = Bean(name: name, roaster: roaster)
        copy.id = id
        copy.origin = origin
        copy.varietal = varietal
        copy.processRaw = processRaw
        copy.roastLevelRaw = roastLevelRaw
        copy.roastDate = roastDate
        copy.tastingNotes = tastingNotes
        copy.notes = notes
        copy.bagWeight = bagWeight
        copy.remaining = remaining
        copy.price = price
        copy.isArchived = isArchived
        copy.frozenAt = frozenAt
        copy.createdAt = createdAt
        copy.externalID = externalID
        copy.verdictRaw = verdictRaw
        copy.buyAgainRaw = buyAgainRaw
        copy.photo = photo
        return copy
    }
}
