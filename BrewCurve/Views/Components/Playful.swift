import SwiftUI

// The playful bits: the carafe that fills while pouring, a splash at the target, coffee beans for a five-star cup.
// All of them stand still with Reduce Motion.

/// Fills with the current pour, with small waves while water runs. The countdown to the next step stands inside.
struct CarafeView: View {
    /// 0 = nothing poured yet, 1 = at the target.
    let level: Double
    /// g/s, makes the waves higher.
    let flow: Double
    let color: Color
    /// The rim turns orange in the last seconds before the next step.
    let hurry: Bool
    /// 3, 2, 1 in big instead of `time`.
    var count: Int?
    let time: String?
    let timeIsOver: Bool
    let label: String
    /// Counts up when the target is reached: drops jump out.
    let splash: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Waves only while water runs: a calm surface needs no redrawing.
    private var still: Bool { reduceMotion || flow < 0.3 }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { timeline in
            let phase: Double = still ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3_600)
            let height = still ? 0 : 0.8 + min(flow, 12) * 0.3
            ZStack {
                CarafeShape().fill(Color(.tertiarySystemFill))
                ZStack {
                    WaveShape(level: level, height: height, phase: -phase * 3, offset: 3).fill(color.opacity(0.45))
                    WaveShape(level: level, height: height, phase: phase * 4, offset: 0).fill(color.gradient)
                }
                .clipShape(CarafeShape())
            }
        }
        .overlay(alignment: .top) {
            Capsule().fill(hurry ? Color.orange : Color.secondary).frame(width: 58, height: 5).offset(y: 7)
        }
        // Dark text on the glass, white text where the coffee stands.
        .overlay {
            text(timeIsOver ? .orange : .primary, .primary)
                .mask(alignment: .top) { Rectangle().frame(height: Self.size.height * surface) }
        }
        .overlay {
            text(.white, .white)
                .shadow(color: .black.opacity(0.4), radius: 2)
                .mask(alignment: .bottom) { Rectangle().frame(height: Self.size.height * (1 - surface)) }
        }
        .overlay(alignment: .top) {
            ParticleBurst(kind: .drops(color), trigger: splash).frame(width: 150, height: 130).offset(y: -46)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Next: {step}", ["step": label]))
        .accessibilityValue(time ?? "")
    }

    private static let size = CGSize(width: 104, height: 118)
    private var surface: Double { WaveShape.surface(level) }

    private func text(_ timeColor: Color, _ labelColor: Color) -> some View {
        VStack(spacing: 0) {
            if let count {
                Text("\(count)")
                    .font(.system(size: 42, weight: .heavy, design: .rounded))
                    .foregroundStyle(timeColor)
                    .frame(height: 38)
                    .id(count)
                    .transition(reduceMotion ? .identity : .scale(scale: 1.8).combined(with: .opacity))
            } else if let time {
                Text(time).font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(timeColor)
            }
            Text(label).font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(labelColor)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 14)
        .offset(y: 16)
        .frame(width: Self.size.width, height: Self.size.height)
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: count)
    }
}

private struct CarafeShape: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x / 112 * rect.width, y: rect.minY + y / 126 * rect.height)
        }
        var path = Path()
        path.move(to: p(30, 10))
        path.addLine(to: p(82, 10))
        path.addLine(to: p(78, 34))
        path.addCurve(to: p(100, 78), control1: p(92, 44), control2: p(100, 60))
        path.addCurve(to: p(78, 116), control1: p(100, 102), control2: p(88, 116))
        path.addLine(to: p(34, 116))
        path.addCurve(to: p(12, 78), control1: p(24, 116), control2: p(12, 102))
        path.addCurve(to: p(34, 34), control1: p(12, 60), control2: p(20, 44))
        path.closeSubpath()
        return path
    }
}

private struct WaveShape: Shape {
    let level: Double
    let height: Double
    let phase: Double
    let offset: Double

    /// Where the coffee stands, from the top (0...1): from the bottom of the carafe up to its rim, full at the target.
    static func surface(_ level: Double) -> Double { 0.92 - 0.83 * min(max(level, 0), 1) }

    func path(in rect: CGRect) -> Path {
        let surface: Double = Double(rect.height) * Self.surface(level) - offset
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        guard level > 0.005 else { return Path() }
        for x in stride(from: 0.0, through: Double(rect.width) + 4, by: 4) {
            let y: Double = surface + sin(x / 14 + phase) * height
            path.addLine(to: CGPoint(x: Double(rect.minX) + x, y: Double(rect.minY) + y))
        }
        path.addLine(to: CGPoint(x: rect.maxX + 4, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// One short burst whenever `trigger` changes. Never takes touches, never shown with Reduce Motion.
struct ParticleBurst: View {
    enum Kind {
        case drops(Color)
        case beans
    }

    let kind: Kind
    let trigger: Int

    private struct Particle {
        let dx = Double.random(in: -1...1)
        let up = Double.random(in: 0.5...1)
        let spin = Double.random(in: -4...4)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?
    @State private var particles: [Particle] = []

    private var duration: Double { if case .beans = kind { return 1.5 } else { return 0.75 } }

    var body: some View {
        ZStack {
            if let start {
                TimelineView(.animation) { timeline in
                    Canvas { context, size in
                        draw(context, size, progress: timeline.date.timeIntervalSince(start) / duration)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: trigger) {
            guard trigger > 0, !reduceMotion else { return }
            let count: Int
            if case .beans = kind { count = 22 } else { count = 9 }
            particles = (0..<count).map { _ in Particle() }
            start = Date()
            try? await Task.sleep(for: .seconds(duration))
            if !Task.isCancelled { start = nil }
        }
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, progress: Double) {
        guard (0..<1).contains(progress) else { return }
        for particle in particles {
            var layer = context
            // Up and back down on a parabola that ends below where it started.
            let rise: Double = 4 * progress * (1 - progress) * particle.up - 0.5 * progress * progress
            let x: Double = Double(size.width) * (0.5 + 0.45 * particle.dx * progress)
            let y: Double = Double(size.height) * (0.6 - 0.5 * rise)
            layer.translateBy(x: x, y: y)
            layer.opacity = min((1 - progress) * 2.5, 1)
            switch kind {
            case .drops(let color):
                layer.fill(Path(ellipseIn: CGRect(x: -3.5, y: -5, width: 7, height: 10)), with: .color(color))
            case .beans:
                layer.rotate(by: .radians(particle.spin * progress + particle.dx * 3))
                layer.fill(Path(ellipseIn: CGRect(x: -6, y: -8.5, width: 12, height: 17)), with: .color(Color(red: 0.62, green: 0.38, blue: 0.21)))
                var crease = Path()
                crease.move(to: CGPoint(x: 0, y: -8))
                crease.addCurve(to: CGPoint(x: 0, y: 8), control1: CGPoint(x: -5, y: -2), control2: CGPoint(x: 5, y: 2))
                layer.stroke(crease, with: .color(Color(red: 0.32, green: 0.18, blue: 0.09)), lineWidth: 1.8)
            }
        }
    }
}
