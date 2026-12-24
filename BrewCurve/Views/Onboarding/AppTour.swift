import SwiftUI

/// One stop of the app tour: a highlighted element (or none) with a short explanation.
struct TourStep: Equatable {
    /// The `tourAnchor` id of the element to highlight; nil = a card without a highlight.
    var anchor: String?
    var title: String
    var text: String
    /// The user taps the highlighted element to go on (it does what it always does), instead of "Next".
    var tapToContinue = false
}

/// The guided tour of the Brew tab after the setup assistant: dims the screen except one element, explains it,
/// and goes on with "Next" or when you tap the element. Elements report their place with `.tourAnchor(_:)`.
@Observable
final class AppTour {
    static let shared = AppTour()

    private(set) var steps: [TourStep] = []
    private(set) var index = 0
    /// Where each visible element is, in window coordinates. While a screen is rebuilt (a new tour, the other mode) the
    /// old copy of an element is still around next to the new one, so every copy keeps its own entry, the newest last.
    private var places: [String: [Place]] = [:]

    /// Elements in the navigation bar. The bar is there as long as the Brew tab is, but the system rebuilds its items and
    /// may say they disappeared while they are still shown. So they keep their last place, and a step for one never waits.
    static let barAnchors: Set<String> = ["brew.mode", "brew.scale"]

    private struct Place: Equatable {
        let owner: UUID
        var frame: CGRect
    }

    func frame(of anchor: String) -> CGRect? { places[anchor]?.last?.frame }

    var isRunning: Bool { index < steps.count }
    var current: TourStep? { isRunning ? steps[index] : nil }

    /// The frame of the current step's element, if it is on screen.
    var currentFrame: CGRect? { current?.anchor.flatMap(frame(of:)) }

    /// The step waits for its element: after tapping into another screen the tour hides until you're back.
    var isWaiting: Bool {
        guard let current, let anchor = current.anchor, !Self.barAnchors.contains(anchor) else { return false }
        return frame(of: anchor) == nil
    }

    func start(espresso: Bool) {
        steps = Self.steps(espresso: espresso)
        index = 0
    }

    func next() {
        guard isRunning else { return }
        Haptics.tap()
        index += 1
    }

    func stop() {
        steps = []
        index = 0
    }

    /// The highlighted element was tapped.
    func tapped(_ anchor: String) {
        guard let current, current.anchor == anchor, current.tapToContinue else { return }
        index += 1
    }

    func report(_ anchor: String, frame: CGRect, from owner: UUID) {
        guard frame.width > 1, frame.height > 1 else { return }
        let place = Place(owner: owner, frame: frame)
        if let index = places[anchor]?.firstIndex(where: { $0.owner == owner }) {
            if places[anchor]?[index] != place { places[anchor]?[index] = place }
        } else {
            places[anchor, default: []].append(place)
        }
    }

    /// This copy of the element went away; others with the same id stay, and so does the last one of a bar item.
    func remove(_ anchor: String, from owner: UUID) {
        if Self.barAnchors.contains(anchor), places[anchor]?.count == 1 { return }
        guard places[anchor]?.contains(where: { $0.owner == owner }) == true else { return }
        places[anchor]?.removeAll { $0.owner == owner }
    }

    static func steps(espresso: Bool) -> [TourStep] {
        var steps = [
            TourStep(anchor: "brew.mode", title: tr("Filter or espresso"),
                     text: tr("Switch what you brew here. Each side remembers its own brewer, recipe and dose.")),
            TourStep(anchor: "brew.scale", title: tr("Your scale"),
                     text: tr("Shows the live weight once a scale is connected. Tap it to weigh something quickly, hold it to tare.")),
        ]
        if espresso {
            steps.append(TourStep(anchor: "brew.machine", title: tr("Your machine"),
                                  text: tr("Temperature, pressure and mode, live from the machine. Flush and nudge the temperature here. Tap the gear to connect it.")))
        } else {
            steps.append(TourStep(anchor: "brew.scaleCard", title: tr("Connect the scale"),
                                  text: tr("Tap here to connect your Bluetooth scale. Without one, BrewCurve runs as a timer.")))
        }
        steps += [
            TourStep(anchor: "brew.recipe", title: tr("Pick a recipe"),
                     text: tr("Tap the recipe to see all recipes for your gear, choose one and come back."), tapToContinue: true),
            TourStep(anchor: "brew.dose", title: tr(espresso ? "Dose and yield" : "Coffee and water"),
                     text: tr(espresso ? "Set the dose; the yield follows the recipe's ratio."
                                    : "Set the coffee; the water and every pour scale with it.")),
            TourStep(anchor: "brew.start", title: tr(espresso ? "Pull the shot" : "Start brewing"),
                     text: tr(espresso ? "Tap Pull shot and start the machine. BrewCurve weighs the shot and stops it at the yield."
                                    : "Put the brewer on the scale and tap Start. BrewCurve shows every pour, pings at the target and counts down to the next one.")),
            TourStep(anchor: nil, title: tr("After every brew"),
                     text: tr("Rate how it tasted and get a tip for next time, like “grind 2 clicks finer”. Every brew lands in the Journal, your bags in Beans, your gear and backups in Gear.")),
        ]
        return steps
    }
}

extension View {
    /// Marks an element the app tour can highlight. `active: false` for a copy that isn't shown (e.g. the other mode).
    func tourAnchor(_ id: String, active: Bool = true) -> some View {
        modifier(TourAnchorModifier(id: id, active: active))
    }
}

private struct TourAnchorModifier: ViewModifier {
    let id: String
    let active: Bool
    /// Whether the element is on screen; a pushed page's slide animation still moves it after it disappeared.
    @State private var visible = false
    @State private var owner = UUID()
    private var tour: AppTour { .shared }

    private func report(_ frame: CGRect) {
        guard active, visible || AppTour.barAnchors.contains(id) else { return }
        tour.report(id, frame: frame, from: owner)
    }

    private func withdraw() {
        tour.remove(id, from: owner)
    }

    func body(content: Content) -> some View {
        content
            .background {
                // A background reader also reports again when the screen comes back (after a pushed page).
                GeometryReader { proxy in
                    Color.clear
                        .onAppear {
                            visible = true
                            report(proxy.frame(in: .global))
                        }
                        .onChange(of: proxy.frame(in: .global)) { _, frame in report(frame) }
                        .onChange(of: active) { _, isActive in
                            if isActive { report(proxy.frame(in: .global)) } else { withdraw() }
                        }
                        .onDisappear {
                            visible = false
                            withdraw()
                            // Tapping it opened another screen: that counts as the tap.
                            if active { tour.tapped(id) }
                        }
                }
            }
            .simultaneousGesture(TapGesture().onEnded { if active { tour.tapped(id) } })
    }
}

/// The dimmed screen with a hole around the highlighted element and the explanation card. Taps in the hole reach
/// the element; taps elsewhere are held back so the tour isn't lost by accident.
struct AppTourOverlay: View {
    @Bindable var tour: AppTour

    var body: some View {
        GeometryReader { proxy in
            if let step = tour.current, !tour.isWaiting {
                let origin = proxy.frame(in: .global).origin
                let screen = CGRect(origin: .zero, size: proxy.size).insetBy(dx: 4, dy: 4)
                // The element plus a margin, but never past the screen's edges.
                let raw = tour.currentFrame.map { $0.offsetBy(dx: -origin.x, dy: -origin.y).insetBy(dx: -8, dy: -8) }
                let visible = raw.map { $0.intersection(screen) }.flatMap { $0.isNull || $0.isEmpty ? nil : $0 }
                let offscreen = raw.map { r in (visible?.width ?? 0) < r.width * 0.6 } ?? false
                // A bar item in an odd place gets no highlight, but its card still shows.
                let inBar = step.anchor.map(AppTour.barAnchors.contains) ?? false
                let hole = offscreen ? nil : visible
                // Mostly off screen (a page sliding in or out): wait until it's back.
                if !offscreen || inBar {
                ZStack(alignment: .topLeading) {
                    TourDim(hole: hole)
                        .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                        .contentShape(TourDim(hole: hole), eoFill: true)
                        .onTapGesture {}
                    if let hole {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 2.5)
                            .frame(width: hole.width, height: hole.height)
                            .offset(x: hole.minX, y: hole.minY)
                            .allowsHitTesting(false)
                    }
                    card(step, hole: hole, in: proxy.size)
                }
                .transition(.opacity)
                .id(tour.index)
                }
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.25), value: tour.index)
        .animation(.easeInOut(duration: 0.25), value: tour.isWaiting)
    }

    private func card(_ step: TourStep, hole: CGRect?, in size: CGSize) -> some View {
        let width = min(size.width - 32, 380)
        // Below the element when there is room, else above it; without an element in the middle.
        let below = hole.map { $0.maxY + 14 < size.height - 260 } ?? true
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(tr("{n} of {total}", ["n": tour.index + 1, "total": tour.steps.count]))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Button(tr("Skip tour")) { tour.stop() }
                    .font(.caption.weight(.semibold))
                    .accessibilityIdentifier("tour.skip")
            }
            Text(step.title).font(.title3.bold())
            Text(step.text).font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if step.tapToContinue {
                HStack {
                    Label(tr("Tap the highlighted card"), systemImage: "hand.tap.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Spacer()
                    Button(tr("Next")) { tour.next() }.font(.subheadline)
                }
            } else {
                Button { tour.next() } label: {
                    Text(tr(tour.index + 1 == tour.steps.count ? "Let's brew" : "Next"))
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("tour.next")
            }
        }
        .padding(16)
        .frame(width: width, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: hole == nil ? .center : (below ? .top : .bottom))
        .padding(.top, hole.map { below ? $0.maxY + 14 : 0 } ?? 0)
        .padding(.bottom, hole.map { below ? 0 : max(size.height - $0.minY + 14, 0) } ?? 0)
    }
}

/// The whole screen minus a rounded hole (even-odd).
private struct TourDim: Shape {
    var hole: CGRect?

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        if let hole { path.addRoundedRect(in: hole, cornerSize: CGSize(width: 16, height: 16), style: .continuous) }
        return path
    }
}
