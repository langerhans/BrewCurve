import Foundation

/// The roasters of the beans you already have, for the Roaster field of a new bean: a dropdown of all of them and,
/// while you type, the ones whose name contains what you typed (names starting with it first).
enum RoasterSuggestions {
    /// Each roaster once (spelling of its most used entry), the most used first, then by name.
    static func all(_ roasters: [String]) -> [String] {
        var counts: [String: (name: String, count: Int)] = [:]
        for raw in roasters {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let key = name.lowercased()
            counts[key] = (counts[key]?.name ?? name, (counts[key]?.count ?? 0) + 1)
        }
        return counts.values
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .map(\.name)
    }

    /// The known roasters matching what was typed; nothing to suggest when it already is one of them exactly.
    static func matching(_ known: [String], query: String, limit: Int = 6) -> [String] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return Array(known.prefix(limit)) }
        if known.contains(where: { $0.lowercased() == q }) { return [] }
        let hits = known.filter { $0.lowercased().contains(q) }
        let prefix = hits.filter { $0.lowercased().hasPrefix(q) }
        return Array((prefix + hits.filter { !$0.lowercased().hasPrefix(q) }).prefix(limit))
    }
}
