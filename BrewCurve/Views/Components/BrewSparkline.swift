import SwiftUI

/// The weight curve of a brew, tiny, for the journal. Draws itself from left to right.
struct BrewSparkline: View {
    let id: UUID
    let data: Data?
    let tint: Color
    @State private var points: [CGPoint] = []
    @State private var drawn = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            CurveShape(points: points, closed: true)
                .fill(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                .opacity(drawn)
            CurveShape(points: points, closed: false)
                .trim(from: 0, to: drawn)
                .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
        .task(id: id) {
            if let cached = SparklineCache.points(for: id, bytes: data?.count ?? 0) {
                points = cached
                drawn = 1
                return
            }
            guard let data else { return }
            // Off the main thread: a long brew has a few thousand samples.
            let decoded = await Task.detached(priority: .utility) { SparklineCache.decode(data) }.value
            guard !Task.isCancelled else { return }
            SparklineCache.store(decoded, for: id, bytes: data.count)
            points = decoded
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.7)) { drawn = 1 }
        }
    }
}

enum SparklineCache {
    private final class Entry {
        let points: [CGPoint]
        let bytes: Int
        init(points: [CGPoint], bytes: Int) {
            self.points = points
            self.bytes = bytes
        }
    }

    private static let cache: NSCache<NSUUID, Entry> = {
        let cache = NSCache<NSUUID, Entry>()
        cache.countLimit = 400
        return cache
    }()

    /// `bytes` is the size of the stored curve: a changed one is decoded again.
    static func points(for id: UUID, bytes: Int) -> [CGPoint]? {
        guard let entry = cache.object(forKey: id as NSUUID), entry.bytes == bytes else { return nil }
        return entry.points
    }

    static func store(_ points: [CGPoint], for id: UUID, bytes: Int) {
        cache.setObject(Entry(points: points, bytes: bytes), forKey: id as NSUUID)
    }

    static func decode(_ data: Data) -> [CGPoint] {
        reduce((try? JSONDecoder().decode([WeightSample].self, from: data)) ?? [])
    }

    /// At most `count` + 1 points, scaled to 0…1. Nothing for a brew without weight.
    static func reduce(_ samples: [WeightSample], count: Int = 40) -> [CGPoint] {
        guard samples.count > 1, let end = samples.last?.t, end > 0,
              let peak = samples.map(\.w).max(), peak > 1 else { return [] }
        let stride = max(samples.count / count, 1)
        var picked = Swift.stride(from: 0, to: samples.count, by: stride).map { samples[$0] }
        if let last = samples.last, picked.last != last { picked.append(last) }
        return picked.map { CGPoint(x: min(max($0.t / end, 0), 1), y: min(max($0.w / peak, 0), 1)) }
    }
}
