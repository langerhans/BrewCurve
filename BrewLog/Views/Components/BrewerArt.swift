import SwiftUI

/// The brewer as a small drawing with coffee in it: V60 cone, Switch with its lever, flat bottom or espresso cup.
struct BrewerArt: View {
    let method: BrewMethod
    /// How full the glass is (0…1).
    var level: Double = 0.6
    var size: CGFloat = 56
    /// Fills up from empty when it appears.
    var fills = true
    /// Rinse water in the glass instead of coffee.
    var water = false
    @State private var shown = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        BrewerDrawing(shape: method.shape, level: fills && !reduceMotion ? shown : level, tint: method.tint, water: water)
            .frame(width: size, height: size)
            .onAppear {
                guard fills, shown == 0 else { return }
                withAnimation(.spring(response: 1.1, dampingFraction: 0.62).delay(0.1)) { shown = level }
            }
            .onChange(of: level) { _, new in
                withAnimation(.spring(response: 0.8, dampingFraction: 0.6)) { shown = new }
            }
            .accessibilityHidden(true)
    }
}

/// `BrewerArt` on a tile in the brewer's color.
struct BrewerTile: View {
    let method: BrewMethod
    var level: Double = 0.6
    var size: CGFloat = 58

    var body: some View {
        BrewerArt(method: method, level: level, size: size * 0.8)
            .frame(width: size, height: size)
            .background(
                LinearGradient(colors: [method.tint.opacity(0.32), method.tint.opacity(0.12)], startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
    }
}

/// A coffee bag in the color of the process with a bean in the color of the roast, for beans without a photo.
struct BeanBagArt: View {
    let roast: RoastLevel
    let process: ProcessMethod

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                LinearGradient(colors: [process.tint.opacity(0.42), process.tint.opacity(0.16)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                BagDrawing(tint: process.tint, bean: BeanPlaceholder.tint(roast), side: side)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .accessibilityHidden(true)
    }
}
