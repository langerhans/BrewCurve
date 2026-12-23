import SwiftUI

// The seasonal look (Season): a hat on the titles, snow or leaves behind the Brew tab's cards, and what flies out of a
// tapped title. Everything can be switched off in Settings → Appearance and stands still with Reduce Motion.

/// The look worn now, nil when it is switched off. Follows the date when the app comes back to the front.
@propertyWrapper
struct ActiveSeason: DynamicProperty {
    @AppStorage(SettingsKey.seasonal) private var on = true
    @AppStorage(SettingsKey.seasonTheme) private var theme = ""
    @Environment(\.scenePhase) private var phase

    init() {}

    var wrappedValue: Season? {
        _ = phase
        guard on else { return nil }
        return Season(rawValue: theme) ?? Season.on(Date())
    }

    /// The wish for today's greeting; a look picked by hand always has its wish.
    var projectedValue: String? {
        guard let season = wrappedValue else { return nil }
        return season.wish(on: Season(rawValue: theme) == nil ? Date() : nil)
    }
}

/// A title with the season's hat on its first letter. A tap makes the hat hop and throws a handful of the season;
/// five quick taps fill the screen.
struct SeasonTitle: View {
    let text: String
    var font: Font = .title.bold()
    var hatSize: CGFloat = 34
    /// Never smaller than the font: the navigation bar offers too little room and would shrink it.
    var fullSize = false

    @ActiveSeason private var season
    @AppStorage(SettingsKey.seasonHats) private var hats = true
    @AppStorage(SettingsKey.seasonTaps) private var taps = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hops = 0
    @State private var recent: [Date] = []

    private struct Pose {
        var lift: CGFloat = 0
        var turn: Double = 0
    }

    var body: some View {
        Text(text)
            .font(font)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .fixedSize(horizontal: fullSize, vertical: fullSize)
            .overlay(alignment: .topLeading) {
                if hats, let season { hat(season.look.hat) }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 1, coordinateSpace: .global) { place in tap(at: place) }
    }

    private func hat(_ name: String) -> some View {
        Image(name)
            .resizable()
            .scaledToFit()
            .frame(width: hatSize, height: hatSize)
            .keyframeAnimator(initialValue: Pose(), trigger: hops) { view, pose in
                view.rotationEffect(.degrees(-16 + pose.turn), anchor: .bottom).offset(y: pose.lift)
            } keyframes: { _ in
                KeyframeTrack(\.lift) {
                    CubicKeyframe(-hatSize * 0.8, duration: 0.24)
                    SpringKeyframe(0, duration: 0.5, spring: .bouncy)
                }
                KeyframeTrack(\.turn) {
                    CubicKeyframe(42, duration: 0.24)
                    CubicKeyframe(-8, duration: 0.26)
                    CubicKeyframe(0, duration: 0.24)
                }
            }
            // On the letter's corner, so the letter can still be read.
            .offset(x: -hatSize * 0.42, y: -hatSize * 0.66)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func tap(at place: CGPoint) {
        guard taps, let season else { return }
        Haptics.tap()
        guard !reduceMotion else { return }
        hops += 1
        SeasonStage.shared.toss(season.look.burst, from: place)
        let now = Date()
        recent = recent.filter { now.timeIntervalSince($0) < 2.5 } + [now]
        if recent.count >= 5 {
            recent = []
            SeasonStage.shared.storm(season.look.burst)
        }
    }
}

extension View {
    /// A tab's title. From iOS 26 on it can wear the season's hat; before, the system draws large titles by itself.
    func seasonTitle(_ title: String) -> some View { modifier(SeasonTitleBar(title: title)) }
}

private struct SeasonTitleBar: ViewModifier {
    let title: String
    @ActiveSeason private var season

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .toolbar {
                if #available(iOS 26.0, *) {
                    if season != nil {
                        ToolbarItem(placement: .largeTitle) {
                            SeasonTitle(text: title, font: .largeTitle.bold(), hatSize: 38, fullSize: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
    }
}

/// Snow, leaves or petals drifting down behind the cards.
struct SeasonFalling: View {
    let isActive: Bool

    @ActiveSeason private var season
    @AppStorage(SettingsKey.seasonFalling) private var on = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var bits: [Bit] = (0..<34).map { _ in Bit() }

    private struct Bit {
        let left = Double.random(in: 0...1)
        let start = Double.random(in: 0...1)
        let seconds = Double.random(in: 11...23)
        let sway = Double.random(in: 10...36)
        let size = Double.random(in: 0...1)
        let alpha = Double.random(in: 0.45...0.9)
    }

    private var shown: Season? {
        guard on, !reduceMotion, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return nil }
        return season
    }

    var body: some View {
        if let kinds = shown?.look.falling, !kinds.isEmpty {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !isActive || phase != .active)) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate
                Canvas { context, size in
                    draw(kinds, at: time, in: context, size: size)
                } symbols: {
                    SeasonSymbols(kinds: kinds)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func draw(_ kinds: [String], at time: Double, in context: GraphicsContext, size: CGSize) {
        // Small dots of snow can be many; leaves and hearts only a few.
        let count = kinds.contains("bit_snow") ? 34 : 14
        for (index, bit) in bits.prefix(count).enumerated() {
            let kind = kinds[index % kinds.count]
            guard let image = context.resolveSymbol(id: kind) else { continue }
            let way = (time / bit.seconds + bit.start).truncatingRemainder(dividingBy: 1)
            let swing = sin((way * 2 + bit.start) * 2 * .pi)
            let x = bit.left * size.width + swing * bit.sway
            let y = way * (size.height + 60) - 30
            let width = kind == "bit_snow" ? 4 + bit.size * 5 : 11 + bit.size * 9
            var layer = context
            layer.opacity = bit.alpha
            layer.translateBy(x: x, y: y)
            layer.rotate(by: .degrees(kind == "bit_bat" ? swing * 14 : way * 360))
            layer.scaleBy(x: width / SeasonSymbols.side, y: width / SeasonSymbols.side)
            layer.draw(image, at: .zero)
        }
    }
}

private struct SeasonSymbols: View {
    static let side: CGFloat = 32
    let kinds: [String]

    var body: some View {
        ForEach(Array(Set(kinds)).sorted(), id: \.self) { kind in
            Image(kind).resizable().scaledToFit().frame(width: Self.side, height: Self.side).tag(kind)
        }
    }
}

/// Snow lying on the start button.
struct SnowOnTop: View {
    @ActiveSeason private var season
    @AppStorage(SettingsKey.seasonFalling) private var on = true

    var body: some View {
        if on, season?.look.snow == true {
            HStack(alignment: .top) {
                Image("drift").resizable().frame(width: 104, height: 41.6)
                Spacer(minLength: 0)
                Image("drift").resizable().frame(width: 82, height: 32.8).scaleEffect(x: -1)
            }
            .padding(.horizontal, -2)
            .offset(y: -5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// What flies out of a tapped title, over the whole app (`SeasonStageView` in the root view).
@MainActor
@Observable
final class SeasonStage {
    static let shared = SeasonStage()

    struct Piece {
        let kind: String
        let start: CGPoint
        /// Points per second.
        let speed: CGVector
        let gravity: Double
        /// Degrees per second.
        let spin: Double
        let size: Double
        let delay: Double
        let life: Double
        let fades: Bool
    }

    struct Show: Identifiable {
        let id = UUID()
        let begin = Date()
        let pieces: [Piece]
    }

    private(set) var shows: [Show] = []

    /// A handful thrown up from the title.
    func toss(_ kinds: [String], from place: CGPoint) {
        play((0..<14).map { index in
            Piece(kind: kinds[index % kinds.count], start: place,
                  speed: CGVector(dx: Double.random(in: -120...120), dy: Double.random(in: -210 ... -90)),
                  gravity: 420, spin: Double.random(in: -360...360), size: Double.random(in: 12...24),
                  delay: 0, life: Double.random(in: 1.2...1.8), fades: true)
        })
    }

    /// Five quick taps: a few seconds of the season over the whole screen.
    func storm(_ kinds: [String]) {
        let screen = UIScreen.main.bounds
        play((0..<70).map { index in
            let life = Double.random(in: 1.8...3.6)
            return Piece(kind: kinds[index % kinds.count], start: CGPoint(x: Double.random(in: 0...screen.width), y: -40),
                         speed: CGVector(dx: Double.random(in: -20...45), dy: (screen.height + 80) / life),
                         gravity: 0, spin: Double.random(in: -240...240), size: Double.random(in: 14...34),
                         delay: Double.random(in: 0...2.2), life: life, fades: false)
        })
    }

    private func play(_ pieces: [Piece]) {
        guard shows.count < 6 else { return }
        let show = Show(pieces: pieces)
        shows.append(show)
        let length = pieces.map { $0.delay + $0.life }.max() ?? 0
        Task {
            try? await Task.sleep(for: .seconds(length))
            shows.removeAll { $0.id == show.id }
        }
    }
}

struct SeasonStageView: View {
    private var stage: SeasonStage { .shared }

    var body: some View {
        if !stage.shows.isEmpty {
            TimelineView(.animation) { timeline in
                Canvas { context, _ in
                    for show in stage.shows {
                        draw(show, seconds: timeline.date.timeIntervalSince(show.begin), in: context)
                    }
                } symbols: {
                    SeasonSymbols(kinds: stage.shows.flatMap { $0.pieces.map(\.kind) })
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func draw(_ show: SeasonStage.Show, seconds: Double, in context: GraphicsContext) {
        for piece in show.pieces {
            let time = seconds - piece.delay
            guard time >= 0, time <= piece.life, let image = context.resolveSymbol(id: piece.kind) else { continue }
            var layer = context
            if piece.fades { layer.opacity = min(1, (piece.life - time) / 0.5) }
            layer.translateBy(x: piece.start.x + piece.speed.dx * time,
                              y: piece.start.y + piece.speed.dy * time + piece.gravity * time * time / 2)
            layer.rotate(by: .degrees(piece.spin * time))
            layer.scaleBy(x: piece.size / SeasonSymbols.side, y: piece.size / SeasonSymbols.side)
            layer.draw(image, at: .zero)
        }
    }
}
