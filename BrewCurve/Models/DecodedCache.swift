import Foundation

/// Remembers what stored JSON decodes to. A brew keeps its recipe, grinder and curves as JSON, and the screens ask for
/// them on every redraw: three minutes of curve take several milliseconds to decode, the journal needs every recipe.
/// Changed data is another key, so nothing here can be out of date. Safe to use from any thread.
final class DecodedCache<Value: Decodable> {
    private final class Entry {
        let value: Value
        init(_ value: Value) { self.value = value }
    }

    private final class Key: NSObject {
        let data: Data
        init(_ data: Data) { self.data = data }
        override var hash: Int { data.hashValue }
        override func isEqual(_ object: Any?) -> Bool { (object as? Key)?.data == data }
    }

    private let cache = NSCache<Key, Entry>()

    /// `megabytes` of JSON kept at most; the system also empties the cache when memory runs low.
    init(megabytes: Int) {
        cache.totalCostLimit = megabytes * 1_048_576
    }

    /// Nil without data, or when it can't be read.
    func value(for data: Data?) -> Value? {
        guard let data else { return nil }
        let key = Key(data)
        if let known = cache.object(forKey: key) { return known.value }
        guard let value = try? JSONDecoder().decode(Value.self, from: data) else { return nil }
        cache.setObject(Entry(value), forKey: key, cost: data.count)
        return value
    }
}

enum BrewCache {
    static let recipes = DecodedCache<Recipe>(megabytes: 4)
    static let grinders = DecodedCache<GrinderSpec>(megabytes: 1)
    static let curves = DecodedCache<[WeightSample]>(megabytes: 4)
    static let machineCurves = DecodedCache<[MachineSample]>(megabytes: 4)
}
