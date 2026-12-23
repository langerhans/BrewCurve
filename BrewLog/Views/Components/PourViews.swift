import SwiftUI

/// The bed from above with the stream on it: wandering in circles, or standing in the middle with rings around it.
struct PourPattern: View {
    let style: PourStyle
    var size: CGFloat = 46
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let bed = Color(red: 0.43, green: 0.27, blue: 0.15)
    private static let stream = Color(red: 0.89, green: 0.95, blue: 1)
    private static let trail = Color(red: 0.56, green: 0.82, blue: 0.98)
    /// One turn, and the way from the middle to the edge (then back again).
    private static let turn = 1.5
    private static let sweep = 4.5

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let time: Double = reduceMotion ? 3.4 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3_600)
            Canvas { context, canvas in
                var layer = context
                // Drawn on a 100 × 100 grid around the middle.
                layer.translateBy(x: canvas.width / 2, y: canvas.height / 2)
                layer.scaleBy(x: canvas.width / 100, y: canvas.height / 100)
                layer.fill(Self.circle(.zero, 47), with: .color(Color(.tertiarySystemFill)))
                layer.fill(Self.circle(.zero, 40), with: .color(Self.bed))
                if style == .circular { drawCircles(layer, time) } else { drawStraight(layer, time) }
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel(style.label)
    }

    private static func circle(_ center: CGPoint, _ radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
    }

    /// Where the stream is: turning steadily, slowly out to the edge and back.
    private static func position(_ time: Double) -> CGPoint {
        let angle: Double = time / turn * 2 * .pi
        let radius: Double = 17 - 13 * cos(time / sweep * .pi)
        return CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
    }

    private func drawCircles(_ context: GraphicsContext, _ time: Double) {
        var guide = Path()
        for step in 0...60 {
            let part = Double(step) / 60
            let radius: Double = 5 + part * 25
            let point = CGPoint(x: cos(part * 5 * .pi) * radius, y: sin(part * 5 * .pi) * radius)
            if step == 0 { guide.move(to: point) } else { guide.addLine(to: point) }
        }
        context.stroke(guide, with: .color(.white.opacity(0.16)), style: StrokeStyle(lineWidth: 4, lineCap: .round))
        for step in (1..<16).reversed() {
            let age = Double(step)
            context.fill(Self.circle(Self.position(time - age * 0.05), 7 - age * 0.25),
                         with: .color(Self.trail.opacity(0.55 * (1 - age / 16))))
        }
        context.fill(Self.circle(Self.position(time), 8), with: .color(Self.stream))
    }

    private func drawStraight(_ context: GraphicsContext, _ time: Double) {
        for ring in 0..<3 {
            let part: Double = (time / 1.8 + Double(ring) / 3).truncatingRemainder(dividingBy: 1)
            context.stroke(Self.circle(.zero, 9 + 25 * part), with: .color(Self.trail.opacity(0.9 * (1 - part))), lineWidth: 1 + 3 * part)
        }
        context.fill(Self.circle(.zero, 9.8 + sin(time * 5) * 0.9), with: .color(Self.stream))
    }
}

/// 3-2-1 before a step, like start lights along the top of the card: yellow, orange, red, then all green.
struct StartLights: View {
    let state: StartLightState

    private static let colors: [Color] = [.yellow, .orange, .red]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<3, id: \.self) { index in
                let lit = index < state.on
                let color: Color = state.go ? .green : Self.colors[index]
                Capsule()
                    .fill(lit ? color : Color(.tertiarySystemFill))
                    .frame(height: 8)
                    .shadow(color: lit ? color.opacity(0.9) : .clear, radius: 7)
            }
        }
        .opacity(state.on > 0 ? 1 : 0)
        .animation(.easeOut(duration: 0.12), value: state)
        .accessibilityHidden(true)
    }
}
