import SwiftUI
import UIKit

// The app's colors and drawings, compiled into both the app and the widgets.

/// The app's colors next to the accent: every brewer, ingredient and taste has its own, the same on every screen.
enum Palette {
    static let honey = dynamic(0xC27A12, 0xF5B14C)
    static let coral = dynamic(0xD65A3C, 0xFF8A6B)
    static let rose = dynamic(0xCB4480, 0xF581AE)
    static let plum = dynamic(0x8A56CE, 0xBE97F8)
    static let sky = dynamic(0x2979CF, 0x6CB4FA)
    static let lagoon = dynamic(0x158B8B, 0x4FD0C8)
    static let leaf = dynamic(0x3A8F4E, 0x76CF88)
    static let mocha = dynamic(0x94623A, 0xD09B70)
    static let slate = dynamic(0x5C6B80, 0x9FB0C8)

    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? rgb(dark) : rgb(light) })
    }

    private static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Palette {
    static func color(_ hex: UInt32) -> Color { dynamic(hex, hex) }

    /// A bean's process (`ProcessMethod` raw value).
    static func process(_ raw: String) -> Color {
        switch raw {
        case "washed": return sky
        case "natural": return rose
        case "honey": return honey
        case "anaerobic": return plum
        default: return leaf
        }
    }
}

/// The brewers that can be drawn. Raw values as in `BrewMethod`.
enum BrewerShape: String {
    case v60, kalita, universal, espresso
    case hybrid = "switch"

    var tint: Color {
        switch self {
        case .v60: return Palette.honey
        case .hybrid: return Palette.lagoon
        case .kalita: return Palette.rose
        case .universal: return Palette.sky
        case .espresso: return Palette.mocha
        }
    }
}

/// Drawn on a 100 × 100 grid.
struct BrewerDrawing: View, Animatable {
    let shape: BrewerShape
    var level: Double
    let tint: Color
    /// Rinse water in the glass instead of coffee.
    var water = false

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    private static let coffee = Color(red: 0.55, green: 0.33, blue: 0.19)
    private static let crema = Color(red: 0.86, green: 0.62, blue: 0.36)
    private static let rinse = Color(red: 0.36, green: 0.65, blue: 0.88)
    private static let rinseTop = Color(red: 0.71, green: 0.86, blue: 0.97)

    var body: some View {
        Canvas { context, size in
            var layer = context
            layer.scaleBy(x: size.width / 100, y: size.height / 100)
            if shape == .espresso { drawCup(layer) } else { drawPourOver(layer) }
        }
    }

    private func polygon(_ points: [(Double, Double)]) -> Path {
        var path = Path()
        for (index, point) in points.enumerated() {
            let target = CGPoint(x: point.0, y: point.1)
            if index == 0 { path.move(to: target) } else { path.addLine(to: target) }
        }
        path.closeSubpath()
        return path
    }

    /// Coffee in a vessel between two heights, with a lighter line on top.
    private func fill(_ context: GraphicsContext, in vessel: Path, top: Double, bottom: Double) {
        var inside = context
        inside.clip(to: vessel)
        let amount = min(max(level, 0), 1.08)
        let surface = bottom - (bottom - top) * amount
        inside.fill(Path(CGRect(x: 0, y: surface, width: 100, height: 100)), with: .color(water ? Self.rinse : Self.coffee))
        inside.fill(Path(CGRect(x: 0, y: surface, width: 100, height: 3.5)), with: .color(water ? Self.rinseTop : Self.crema))
    }

    private func drawPourOver(_ context: GraphicsContext) {
        // The dripper.
        let flat = shape == .kalita
        let dripper = flat ? polygon([(20, 9), (80, 9), (68, 42), (32, 42)]) : polygon([(17, 9), (83, 9), (58, 44), (42, 44)])
        var handle = Path()
        handle.addArc(center: CGPoint(x: 78, y: 23), radius: 9, startAngle: .degrees(-70), endAngle: .degrees(100), clockwise: false)
        context.stroke(handle, with: .color(tint.opacity(0.75)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        context.fill(dripper, with: .color(tint))
        // Its ribs.
        var ribs = Path()
        let lines: [(Double, Double)] = flat ? [(36, 41), (50, 50), (64, 59)] : [(34, 45), (50, 50), (66, 55)]
        for line in lines {
            ribs.move(to: CGPoint(x: line.0, y: 15))
            ribs.addLine(to: CGPoint(x: line.1, y: 37))
        }
        context.stroke(ribs, with: .color(.white.opacity(0.45)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
        // Rim and foot.
        context.fill(Path(roundedRect: CGRect(x: 13, y: 6, width: 74, height: 7), cornerRadius: 3.5), with: .color(tint))
        context.fill(Path(roundedRect: CGRect(x: 13, y: 6, width: 74, height: 7), cornerRadius: 3.5), with: .color(.white.opacity(0.25)))
        if shape == .hybrid {
            context.fill(Path(roundedRect: CGRect(x: 31, y: 42, width: 38, height: 11), cornerRadius: 4), with: .color(tint))
            context.fill(Path(roundedRect: CGRect(x: 64, y: 44, width: 17, height: 6), cornerRadius: 3), with: .color(.white.opacity(0.8)))
        } else {
            context.fill(Path(roundedRect: CGRect(x: 28, y: 43, width: 44, height: 6), cornerRadius: 3), with: .color(tint))
        }
        // The glass below.
        var glass = Path()
        glass.move(to: CGPoint(x: 36, y: 56))
        glass.addLine(to: CGPoint(x: 64, y: 56))
        glass.addCurve(to: CGPoint(x: 74, y: 94), control1: CGPoint(x: 80, y: 68), control2: CGPoint(x: 84, y: 94))
        glass.addLine(to: CGPoint(x: 26, y: 94))
        glass.addCurve(to: CGPoint(x: 36, y: 56), control1: CGPoint(x: 16, y: 94), control2: CGPoint(x: 20, y: 68))
        glass.closeSubpath()
        context.fill(glass, with: .color(Color.primary.opacity(0.13)))
        fill(context, in: glass, top: 60, bottom: 94)
        context.stroke(glass, with: .color(Color.primary.opacity(0.3)), style: StrokeStyle(lineWidth: 2.4, lineJoin: .round))
    }

    private func drawCup(_ context: GraphicsContext) {
        // The portafilter with its two streams.
        context.fill(Path(roundedRect: CGRect(x: 22, y: 8, width: 56, height: 13), cornerRadius: 5), with: .color(tint))
        context.fill(Path(roundedRect: CGRect(x: 40, y: 20, width: 20, height: 7), cornerRadius: 3), with: .color(tint.opacity(0.8)))
        for x in [43.0, 54.0] {
            context.fill(Path(roundedRect: CGRect(x: x, y: 27, width: 3.4, height: 28), cornerRadius: 1.7), with: .color(Self.crema))
        }
        var handle = Path()
        handle.addArc(center: CGPoint(x: 76, y: 60), radius: 10, startAngle: .degrees(-80), endAngle: .degrees(95), clockwise: false)
        context.stroke(handle, with: .color(tint), style: StrokeStyle(lineWidth: 5.5, lineCap: .round))
        var cup = Path()
        cup.move(to: CGPoint(x: 22, y: 45))
        cup.addLine(to: CGPoint(x: 78, y: 45))
        cup.addCurve(to: CGPoint(x: 60, y: 84), control1: CGPoint(x: 78, y: 70), control2: CGPoint(x: 72, y: 84))
        cup.addLine(to: CGPoint(x: 40, y: 84))
        cup.addCurve(to: CGPoint(x: 22, y: 45), control1: CGPoint(x: 28, y: 84), control2: CGPoint(x: 22, y: 70))
        cup.closeSubpath()
        context.fill(cup, with: .color(Color.primary.opacity(0.13)))
        fill(context, in: cup, top: 50, bottom: 84)
        context.stroke(cup, with: .color(tint), style: StrokeStyle(lineWidth: 3.5, lineJoin: .round))
        context.fill(Path(roundedRect: CGRect(x: 18, y: 88, width: 64, height: 6), cornerRadius: 3), with: .color(tint))
    }
}

/// One coffee bean.
struct BeanGlyph: View {
    var color = Color(red: 0.62, green: 0.38, blue: 0.21)
    var filled = true

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(x: size.width * 0.16, y: size.height * 0.04, width: size.width * 0.68, height: size.height * 0.92)
            let bean = Path(ellipseIn: rect)
            guard filled else {
                context.stroke(bean, with: .color(Color.secondary.opacity(0.35)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                return
            }
            context.fill(bean, with: .color(color))
            var crease = Path()
            crease.move(to: CGPoint(x: rect.midX, y: rect.minY + 1))
            crease.addCurve(to: CGPoint(x: rect.midX, y: rect.maxY - 1),
                            control1: CGPoint(x: rect.minX + rect.width * 0.12, y: rect.minY + rect.height * 0.36),
                            control2: CGPoint(x: rect.maxX - rect.width * 0.12, y: rect.minY + rect.height * 0.64))
            context.stroke(crease, with: .color(.black.opacity(0.4)), style: StrokeStyle(lineWidth: max(size.width * 0.07, 1.2), lineCap: .round))
        }
        .rotationEffect(.degrees(24))
        .accessibilityHidden(true)
    }
}

/// A coffee bag in one color with a bean on its label.
struct BagDrawing: View {
    let tint: Color
    let bean: Color
    let side: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: side * 0.07, style: .continuous)
                .fill(tint.gradient)
                .frame(width: side * 0.52, height: side * 0.74)
            // The folded top.
            RoundedRectangle(cornerRadius: side * 0.03, style: .continuous)
                .fill(Color.black.opacity(0.2))
                .frame(width: side * 0.52, height: side * 0.12)
            Circle()
                .fill(Color.white.opacity(0.9))
                .frame(width: side * 0.34, height: side * 0.34)
                .overlay { BeanGlyph(color: bean).frame(width: side * 0.22, height: side * 0.24) }
                .offset(y: side * 0.24)
        }
        .rotationEffect(.degrees(-4))
        .shadow(color: .black.opacity(0.18), radius: side * 0.04, y: side * 0.03)
    }
}

/// Points in 0…1 (x to the right, y up).
struct CurveShape: Shape {
    let points: [CGPoint]
    let closed: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard points.count > 1, let first = points.first, let last = points.last else { return path }
        func place(_ point: CGPoint) -> CGPoint {
            CGPoint(x: rect.minX + point.x * rect.width, y: rect.maxY - point.y * rect.height)
        }
        path.move(to: place(first))
        for point in points.dropFirst() { path.addLine(to: place(point)) }
        if closed {
            path.addLine(to: CGPoint(x: place(last).x, y: rect.maxY))
            path.addLine(to: CGPoint(x: place(first).x, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}
