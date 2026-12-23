import SwiftUI
import UIKit

/// The live charts full screen in landscape: opened with the button on the charts or by turning the phone
/// (Settings → Landscape chart). Closes with the button or by turning the phone back.
///
/// The app stays in portrait and this view is turned by 90° instead. A real rotation lays the whole brew screen out
/// again and can't be animated together with it; turning a finished view is one smooth movement.
struct LandscapeChartView: View {
    let session: BrewSession
    var bestCup: [WeightSample] = []
    @Binding var isPresented: Bool
    @Environment(MachineManager.self) private var machine
    @Environment(PressureMonitor.self) private var monitor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Only after the phone was held in landscape does turning it back to portrait close the view.
    @State private var sawLandscape = false
    /// Turned into place. Animated from false to true and back.
    @State private var open = false
    /// 90° for the top of the phone on the left, −90° for the right.
    @State private var angle = 90.0
    /// The data while the view turns: a chart that redraws in between would make the movement stutter.
    @State private var held: Held?

    private struct Held {
        let samples: [WeightSample]
        let machineSamples: [MachineSample]
        let elapsed: Double
    }

    private static var turn: Animation { .spring(response: 0.46, dampingFraction: 0.86) }

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let width = proxy.size.width + insets.leading + insets.trailing
            let height = proxy.size.height + insets.top + insets.bottom
            ZStack {
                Color(.systemGroupedBackground)
                    .opacity(open ? 1 : 0)
                    .frame(width: width, height: height)
                panel(size: CGSize(width: height, height: width))
                    .scaleEffect(open ? 1 : width / max(height, 1))
                    .rotationEffect(.degrees(open ? angle : 0))
                    .offset(y: open ? 0 : height * 0.12)
                    .opacity(open ? 1 : 0)
            }
            .frame(width: width, height: height)
            .position(x: width / 2 - insets.leading, y: height / 2 - insets.top)
        }
        .accessibilityAddTraits(.isModal)
        .persistentSystemOverlays(.hidden)
        .onAppear(perform: show)
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            let orientation = UIDevice.current.orientation
            if orientation.isLandscape {
                sawLandscape = true
                withAnimation(Self.turn) { angle = Self.angle(for: orientation) }
            }
            if orientation == .portrait && sawLandscape { close() }
        }
    }

    /// The charts laid out in landscape, clear of the camera and the home indicator at both ends.
    private func panel(size: CGSize) -> some View {
        HStack(spacing: 16) {
            numbers.frame(width: min(size.width * 0.22, 200))
            charts(height: size.height - 28)
        }
        .padding(.horizontal, 62)
        .padding(.vertical, 14)
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .top) {
            if !session.isEspresso, session.phase == .brewing {
                StartLights(state: session.recipe.startLights(session.elapsed)).frame(maxWidth: size.width * 0.5).padding(.top, 8)
            }
        }
        .overlay(alignment: .topTrailing) {
            Button(action: close) {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .background(Color(.tertiarySystemFill), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(PressableButtonStyle())
            .padding(.top, 12)
            .padding(.trailing, 14)
            .accessibilityLabel("Close full screen chart")
        }
    }

    private static func angle(for orientation: UIDeviceOrientation) -> Double { orientation == .landscapeRight ? -90 : 90 }

    private func hold() {
        held = Held(samples: session.samples, machineSamples: session.machineSamples, elapsed: session.elapsed)
    }

    private func show() {
        let orientation = UIDevice.current.orientation
        sawLandscape = orientation.isLandscape
        angle = Self.angle(for: orientation)
        hold()
        // One pass to lay the charts out, then the movement.
        DispatchQueue.main.async {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Self.turn) {
                open = true
            } completion: {
                held = nil
            }
        }
    }

    private func close() {
        guard open else { return }
        hold()
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Self.turn) {
            open = false
        } completion: {
            isPresented = false
        }
    }

    private var samples: [WeightSample] { held?.samples ?? session.samples }
    private var machineSamples: [MachineSample] { held?.machineSamples ?? session.machineSamples }
    private var elapsed: Double { held?.elapsed ?? session.elapsed }

    private var numbers: some View {
        let pressure = liveShotPressure(session: session, machine: machine, monitor: monitor)
        let zone = PressureFocus.zone(pressure: pressure, target: session.recipe.pressure)
        return VStack(alignment: .leading, spacing: 10) {
            number("TIME", session.elapsed.mmss, color: session.isPastTargetTime && session.phase == .brewing ? .orange : .primary)
            if session.usesScale {
                number("WEIGHT", max(session.weight, 0).scaleReadout + " g")
                number("FLOW", String(format: "%.1f g/s", max(session.flowRate, 0)), color: AccentChoice.flowColor)
            }
            if session.hasPressure {
                number("PRESSURE", pressure.map { String(format: "%.1f bar", max($0, 0)) } ?? "–",
                       color: zone.color, size: session.pressureFocus ? 56 : 40)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func charts(height: CGFloat) -> some View {
        if session.hasPressure {
            let big = height * 0.62, small = max(height * 0.38 - 40, 60)
            VStack(spacing: 8) {
                if session.pressureFocus {
                    MachineChart(samples: machineSamples, targetPressure: session.recipe.pressure,
                                 currentTime: elapsed, height: big - 30, emphasis: true)
                    BrewChart(samples: samples, recipe: session.recipe, currentTime: elapsed, height: small, reference: bestCup)
                } else {
                    BrewChart(samples: samples, recipe: session.recipe, currentTime: elapsed, height: big - 30, reference: bestCup)
                    MachineChart(samples: machineSamples, targetPressure: session.recipe.pressure,
                                 currentTime: elapsed, height: small)
                }
            }
        } else {
            BrewChart(samples: samples, recipe: session.recipe, currentTime: elapsed, height: height - 50, reference: bestCup)
        }
    }

    private func number(_ title: String, _ value: String, color: Color = .primary, size: CGFloat = 40) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
    }
}
