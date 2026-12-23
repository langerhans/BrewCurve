import SwiftUI

extension Palette {
    /// What an SF Symbol stands for in this app decides its color, so the same thing looks the same everywhere.
    static func tint(_ symbol: String) -> Color { symbols[symbol] ?? .accentColor }

    private static let symbols: [String: Color] = [
        "scalemass": honey, "scalemass.fill": honey, "hourglass": honey, "snowflake": sky, "circle.grid.3x3.fill": mocha,
        "drop": sky, "drop.fill": sky, "drop.triangle": lagoon, "drop.triangle.fill": lagoon,
        "drop.degreesign": lagoon, "drop.halffull": mocha, "flask.fill": lagoon,
        "thermometer.medium": coral, "flame": coral, "flame.fill": coral, "bolt.fill": coral, "gauge.with.needle": coral,
        "leaf": leaf, "leaf.fill": leaf, "bag": leaf, "bag.fill": leaf,
        "cup.and.saucer": mocha, "cup.and.saucer.fill": mocha, "cup.and.heat.waves.fill": mocha,
        "doc.fill": slate, "gearshape.2.fill": slate, "gearshape": slate, "dial.medium": slate, "powerplug": slate,
        "externaldrive": slate, "wrench.and.screwdriver.fill": slate, "list.bullet": slate,
        "timer": plum, "calendar": plum, "paintpalette": plum, "hand.point.up.left.fill": plum,
        "bell": rose, "heart.fill": rose, "speaker.wave.2": rose,
        "star.fill": honey, "wand.and.stars": honey, "lightbulb": honey, "lightbulb.fill": honey, "sparkles": honey,
        "book.closed": lagoon, "book.closed.fill": lagoon, "arrow.left.arrow.right": lagoon,
        "chart.xyaxis.line": sky, "chart.bar.fill": sky, "list.number": plum, "square.and.pencil": slate,
    ]
}

extension BrewMethod {
    /// How it is drawn, in the app and in the widgets.
    var shape: BrewerShape { BrewerShape(rawValue: rawValue) ?? .universal }

    var tint: Color { shape.tint }

    /// For tight spots such as the filter bar.
    var shortName: String {
        switch self {
        case .hybrid: return tr("Switch")
        case .kalita: return tr("Flat")
        case .universal: return tr("Any")
        default: return displayName
        }
    }
}

extension StepKind {
    var tint: Color {
        switch self {
        case .bloom: return Palette.honey
        case .pour: return Palette.sky
        case .swirl, .stir: return Palette.plum
        case .closeValve, .openValve: return Palette.lagoon
        case .preinfuse: return Palette.sky
        default: return Palette.mocha
        }
    }
}

extension TasteFeedback {
    var tint: Color {
        switch self {
        case .perfect: return .green
        case .sour: return Palette.honey
        case .bitter: return Palette.coral
        case .weak: return Palette.sky
        case .strong: return Palette.rose
        case .astringent: return Palette.leaf
        case .flat: return Palette.slate
        }
    }
}

extension TasteAspect {
    var tint: Color {
        switch self {
        case .aroma: return Palette.plum
        case .sweetness: return Palette.rose
        case .acidity: return Palette.honey
        case .body: return Palette.mocha
        case .aftertaste: return Palette.lagoon
        }
    }
}

extension BeanVerdict {
    var tint: Color {
        switch self {
        case .standout: return Palette.honey
        case .solid: return Palette.lagoon
        case .ordinary: return Palette.slate
        }
    }
}

extension BuyAgain {
    var tint: Color {
        switch self {
        case .yes: return Palette.leaf
        case .maybe: return Palette.honey
        case .no: return Palette.coral
        }
    }
}

extension ProcessMethod {
    /// Backs beans without a photo, so the shelf isn't one shade of brown.
    var tint: Color { Palette.process(rawValue) }
}

// MARK: - Icons

/// An icon on a soft tile in its own color.
struct IconTile: View {
    let symbol: String
    var tint: Color?
    var size: CGFloat = 30

    var body: some View {
        let color = tint ?? Palette.tint(symbol)
        Image(systemName: symbol)
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.17), in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A list row's title with its icon tile.
struct TileLabel: View {
    let title: String
    let symbol: String
    var tint: Color?

    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: symbol, tint: tint)
            Text(title).foregroundStyle(Color.primary)
        }
    }
}

// MARK: - Segments

struct SegmentOption<Value: Hashable> {
    let value: Value
    let title: String
    let symbol: String
    var tint: Color = .accentColor
    /// A small dot at the icon (your own brewer).
    var marked = false
    var identifier: String?
}

/// Icons with their names side by side over the full width. The highlight slides to the chosen one in its color and
/// the icon hops. `stacked` puts the name under the icon, for more than three options.
struct SegmentBar<Value: Hashable>: View {
    let options: [SegmentOption<Value>]
    let selection: Value
    var stacked = false
    let onPick: (Value) -> Void
    @Namespace private var highlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                segment(option)
            }
        }
        .padding(4)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: stacked ? 20 : 16, style: .continuous))
        .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.68), value: selection)
    }

    private func segment(_ option: SegmentOption<Value>) -> some View {
        let selected = option.value == selection
        return Button {
            onPick(option.value)
            Haptics.tap()
        } label: {
            content(option, selected: selected)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 5)
                .padding(.vertical, stacked ? 9 : 10)
                .foregroundStyle(selected ? option.tint : Color.secondary)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: stacked ? 16 : 12, style: .continuous)
                            .fill(option.tint.opacity(0.2))
                            .matchedGeometryEffect(id: "selected", in: highlight)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel(option.marked ? tr("{name}, your brewer", ["name": option.title]) : option.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(option.identifier ?? option.title)
    }

    @ViewBuilder
    private func content(_ option: SegmentOption<Value>, selected: Bool) -> some View {
        if stacked {
            VStack(spacing: 5) {
                icon(option, selected: selected).frame(height: 22)
                title(option).font(.caption.weight(.semibold))
            }
        } else {
            HStack(spacing: 6) {
                icon(option, selected: selected)
                title(option)
            }
            .font(.subheadline.weight(.semibold))
        }
    }

    private func title(_ option: SegmentOption<Value>) -> some View {
        Text(option.title).lineLimit(1).minimumScaleFactor(0.75)
    }

    private func icon(_ option: SegmentOption<Value>, selected: Bool) -> some View {
        Image(systemName: option.symbol)
            .font(stacked ? .body.weight(.semibold) : .subheadline.weight(.semibold))
            .symbolEffect(.bounce, value: selected && !reduceMotion)
            .overlay(alignment: .topTrailing) {
                if option.marked {
                    Circle().fill(option.tint).frame(width: 7, height: 7).offset(x: 8, y: -3)
                }
            }
    }
}

// MARK: - Amounts

/// A setting with its value between big round − and + buttons; the number rolls. Hold a button to keep going.
struct AmountStepper: View {
    let title: String
    let symbol: String
    let text: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    var body: some View {
        HStack(spacing: 10) {
            IconTile(symbol: symbol)
            Text(title).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            button("minus", -step).accessibilityLabel(tr("Less {what}", ["what": title]))
            Text(text)
                .font(.headline)
                .monospacedDigit()
                .contentTransition(.numericText(value: value))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 70)
            button("plus", step).accessibilityLabel(tr("More {what}", ["what": title]))
        }
    }

    private func button(_ symbol: String, _ delta: Double) -> some View {
        let next = min(max(value + delta, range.lowerBound), range.upperBound)
        return Button {
            withAnimation(.snappy(duration: 0.2)) { value = next }
            Haptics.tap()
        } label: {
            Image(systemName: symbol)
                .font(.subheadline.weight(.bold))
                .frame(width: 40, height: 40)
                .background(Color(.tertiarySystemFill), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle())
        .buttonRepeatBehavior(.enabled)
        .disabled(next == value)
    }
}

// MARK: - Motion

private struct RiseIn: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .scaleEffect(shown || reduceMotion ? 1 : 0.94)
            .offset(y: shown || reduceMotion ? 0 : 22)
            .onAppear {
                guard !shown else { return }
                withAnimation(.spring(response: 0.5, dampingFraction: 0.74).delay(Double(min(index, 7)) * 0.045)) { shown = true }
            }
    }
}

/// A tab's content comes up with a little spring when its tab is chosen.
private struct TabEntrance: ViewModifier {
    let isActive: Bool
    @State private var settled = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(settled ? 1 : 0.975)
            .opacity(settled ? 1 : 0.35)
            .onChange(of: isActive) { _, active in
                guard active, !reduceMotion else { return }
                var jump = Transaction()
                jump.disablesAnimations = true
                withTransaction(jump) { settled = false }
                DispatchQueue.main.async {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) { settled = true }
                }
            }
    }
}

extension View {
    /// Comes in from below with a small spring, one card after the other (`index`).
    func riseIn(_ index: Int = 0) -> some View { modifier(RiseIn(index: index)) }

    func tabEntrance(_ isActive: Bool) -> some View { modifier(TabEntrance(isActive: isActive)) }

    /// A card that grows into its page when tapped (iOS 18 and later; before that the page slides in as usual).
    @ViewBuilder
    func zoomSource(_ id: some Hashable, in space: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            matchedTransitionSource(id: id, in: space)
        } else {
            self
        }
    }

    /// The page that `zoomSource` with the same id grows into.
    @ViewBuilder
    func zoomTarget(_ id: some Hashable, in space: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            navigationTransition(.zoom(sourceID: id, in: space))
        } else {
            self
        }
    }
}
