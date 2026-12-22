import SwiftUI

// MARK: - Card

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct SectionHeader: View {
    let title: String
    var trailing: String?
    var symbol: String?

    var body: some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol).font(.subheadline.weight(.bold)).foregroundStyle(Palette.tint(symbol))
            }
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let trailing {
                Text(trailing).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - Stat pill

struct StatView: View {
    let value: String
    let label: String
    var symbol: String?

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.caption).foregroundStyle(Palette.tint(symbol)) }
                Text(value)
                    .font(.headline)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Taste profile

struct TasteProfileView: View {
    let profile: TasteProfile
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 10) {
            row("Acidity", profile.acidity, Palette.honey)
            row("Sweetness", profile.sweetness, Palette.rose)
            row("Body", profile.body, Palette.mocha)
            row("Clarity", profile.clarity, Palette.lagoon)
        }
        .onAppear { shown = true }
    }

    private func row(_ label: String, _ value: Int, _ color: Color) -> some View {
        HStack {
            Text(label).font(.subheadline).foregroundStyle(.secondary).frame(width: 84, alignment: .leading)
            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { index in
                    Capsule()
                        .fill(Color(.tertiarySystemFill))
                        .overlay {
                            if index <= value {
                                Capsule().fill(color.gradient)
                                    .scaleEffect(x: shown || reduceMotion ? 1 : 0, anchor: .leading)
                                    .animation(.spring(response: 0.4, dampingFraction: 0.7).delay(0.15 + Double(index) * 0.06), value: shown)
                            }
                        }
                        .frame(height: 10)
                }
            }
        }
    }
}

// MARK: - Stars

/// Five stars in half steps: tap the left half of a star for the half. The same value again clears the rating.
struct StarRating: View {
    @Binding var score: Double
    var size: CGFloat = 34
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...5, id: \.self) { index in
                Image(systemName: StarsLabel.symbol(index, score: score))
                    .font(.system(size: size))
                    .foregroundStyle(Double(index) - 0.5 <= score ? Color.orange : Color.secondary.opacity(0.4))
                    .symbolEffect(.bounce, value: reduceMotion || Double(index) - 0.5 > score ? 0 : score)
                    .frame(width: size + 14, height: size + 14)
                    .overlay {
                        HStack(spacing: 0) {
                            half(Double(index) - 0.5)
                            half(Double(index))
                        }
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rating")
        .accessibilityValue(score > 0 ? "\(StarScore.text(score)) of 5 stars" : "Not rated")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: score = min(score + 0.5, 5)
            case .decrement: score = max(score - 0.5, 0)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("rating.stars")
    }

    private func half(_ value: Double) -> some View {
        Button {
            score = score == value ? 0 : value
            Haptics.tap()
        } label: {
            Color.clear.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct StarsLabel: View {
    let score: Double

    var body: some View {
        HStack(spacing: 1) {
            ForEach(1...5, id: \.self) { index in
                Image(systemName: Self.symbol(index, score: score))
                    .font(.system(size: 9))
                    .foregroundStyle(Double(index) - 0.5 <= score ? Color.orange : Color.secondary.opacity(0.3))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(StarScore.text(score)) of 5 stars")
    }

    static func symbol(_ index: Int, score: Double) -> String {
        if Double(index) <= score { return "star.fill" }
        return Double(index) - 0.5 <= score ? "star.leadinghalf.filled" : "star"
    }
}

// MARK: - Chips

struct Chip: View {
    let title: String
    var symbol: String?
    var isSelected: Bool
    var tint: Color = .accentColor

    var body: some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol).foregroundStyle(tint).symbolEffect(.bounce, value: isSelected)
            }
            Text(title)
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(isSelected ? tint.opacity(0.18) : Color(.tertiarySystemFill), in: Capsule())
        .overlay(Capsule().strokeBorder(isSelected ? tint : .clear, lineWidth: 1.5))
        .foregroundStyle(isSelected ? tint : .primary)
    }
}

/// Simple wrapping layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    /// Rounding differences must not start a new row that `sizeThatFits` didn't count.
    private static var slack: CGFloat { 0.5 }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth + Self.slack, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        // The full width: placed in only the widest row, a chip that just fit would wrap and run over what's below.
        return CGSize(width: maxWidth.isFinite ? maxWidth : widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX + Self.slack, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Menu picker row

struct PickerOption: Identifiable, Hashable {
    let id: UUID
    let name: String
    /// A heading the option is listed under (a bean's roaster); nil = no headings.
    var group: String? = nil

    /// A bean: its name, listed under its roaster.
    static func bean(_ bean: Bean) -> PickerOption {
        PickerOption(id: bean.id, name: bean.name, group: bean.roaster.trimmingCharacters(in: .whitespaces))
    }

    /// Options under their headings: headings alphabetical (case-insensitive, the first spelling wins), options
    /// without one last under "Other", each group's options by name.
    static func grouped(_ options: [PickerOption]) -> [(title: String, options: [PickerOption])] {
        var order: [String] = []
        var groups: [String: (title: String, options: [PickerOption])] = [:]
        for option in options {
            let title = option.group ?? ""
            let key = title.lowercased()
            if groups[key] == nil { order.append(key); groups[key] = (title, []) }
            groups[key]?.options.append(option)
        }
        return order
            .sorted { a, b in a.isEmpty != b.isEmpty ? !a.isEmpty : a < b }
            .compactMap { key in groups[key].map { group in
                (group.title.isEmpty ? "Other" : group.title,
                 group.options.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })
            } }
    }
}

/// A compact "Title ……… Selection ⌃⌄" row. Long names truncate to one line instead of wrapping.
struct MenuPickerRow: View {
    let title: String
    let symbol: String
    let options: [PickerOption]
    @Binding var selection: UUID?
    var noneLabel = "None"

    private var selectedName: String {
        options.first { $0.id == selection }?.name ?? noneLabel
    }

    var body: some View {
        HStack(spacing: 10) {
            IconTile(symbol: symbol)
            Text(title).fixedSize()
            Spacer(minLength: 8)
            Menu {
                Picker(title, selection: $selection) {
                    Text(noneLabel).tag(UUID?.none)
                    if options.contains(where: { $0.group != nil }) {
                        // Beans: under their roaster, so name and roaster don't run together.
                        ForEach(PickerOption.grouped(options), id: \.title) { group in
                            Section(group.title) {
                                ForEach(group.options) { option in
                                    Text(option.name).tag(Optional(option.id))
                                }
                            }
                        }
                    } else {
                        ForEach(options) { option in
                            Text(option.name).tag(Optional(option.id))
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(selectedName)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .fontWeight(.medium)
                .foregroundStyle(Color.accentColor)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("picker.\(title)")
        }
        .font(.subheadline)
    }
}

// MARK: - Method badge

/// The Tare button for every place that shows the scale's weight outside of a brew (Brew tab, scale sheet): 44 pt high,
/// so it is easy to hit with wet hands.
struct TareChip: View {
    var action: () -> Void
    @State private var taps = 0

    var body: some View {
        Button {
            action()
            taps += 1
            Haptics.tap()
        } label: {
            Label("Tare", systemImage: "arrow.down.to.line")
                .symbolEffect(.bounce, value: taps)
                .font(.subheadline.weight(.semibold))
                .fixedSize()
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .background(Color.accentColor.opacity(0.16), in: Capsule())
                .foregroundStyle(Color.accentColor)
                .contentShape(Capsule())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel("Tare the scale")
        .accessibilityIdentifier("scale.tare")
    }
}

/// A big secondary action next to the main button of a screen (Tare, Back, Skip …): icon over title, equally wide in a
/// row. `tinted` marks the one used most.
struct ActionTile: View {
    let title: String
    let symbol: String
    var tinted = false
    let action: () -> Void
    @State private var taps = 0

    var body: some View {
        Button {
            action()
            taps += 1
        } label: {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .symbolEffect(.bounce, value: taps)
                    .frame(height: 24)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(tinted ? Color.accentColor.opacity(0.18) : Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .foregroundStyle(tinted ? Color.accentColor : Color.primary)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle())
    }
}

/// Gives a little while pressed, so a tap is felt right away.
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Springy(configuration: configuration)
    }

    /// Gives way quickly and springs back. Only dims with Reduce Motion.
    private struct Springy: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
                .opacity(configuration.isPressed ? 0.85 : 1)
                .animation(configuration.isPressed ? .easeOut(duration: 0.08) : .spring(response: 0.35, dampingFraction: 0.45),
                           value: configuration.isPressed)
        }
    }
}

struct MethodBadge: View {
    let method: BrewMethod
    var body: some View {
        Label(method.displayName, systemImage: method.symbol)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(method.tint.opacity(0.16), in: Capsule())
            .foregroundStyle(method.tint)
    }
}

extension FindingLevel {
    var symbol: String {
        switch self {
        case .good: return "checkmark.circle.fill"
        case .info: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        }
    }
    var color: Color {
        switch self {
        case .good: return .green
        case .info: return .blue
        case .warning: return .orange
        }
    }
}

extension Double {
    /// Avoids a flickering "-0.0" from scale noise around zero.
    var noiseFree: Double { abs(self) < 0.05 ? 0 : self }
    var grams: String { String(format: "%.0f g", noiseFree) }
    var grams1: String { String(format: "%.1f g", noiseFree) }
    /// Live scale readout without unit, e.g. "123.4".
    var scaleReadout: String { String(format: "%.1f", noiseFree) }
}

/// A small capsule switch with a thumb that slides (tap or drag), e.g. Filter | Espresso, Journal | Stats.
/// All options are as wide as the widest, so the thumb keeps its size when it moves.
/// The thumb slides first and the selection follows when it has arrived, so the content swap doesn't cut
/// the animation short.
struct CapsuleOption<Value: Hashable> {
    let value: Value
    let title: String
    let symbol: String
}

struct CapsuleSwitch<Value: Hashable>: View {
    let options: [CapsuleOption<Value>]
    @Binding var selection: Value
    /// How long the selection waits for the thumb to arrive. 0 when the content behind doesn't rebuild
    /// (Brew's Filter | Espresso keeps both screens), so the switch is instant.
    var commitDelay: Double = 0.26
    /// For a tight spot like the toolbar next to a wide button: only the selected option shows its title, the others
    /// just their icon. Touching or dragging the switch shows every title until shortly after you let go.
    var compact = false
    /// Compact: the finger is on the switch (or just left it), so every title shows.
    @State private var expanded = false
    @State private var collapse: DispatchWorkItem?
    /// Compact: where each option sits in the row, for the thumb and the drag.
    @State private var frames: [Int: CGRect] = [:]
    /// The option the thumb is on; ahead of `selection` while the thumb slides.
    @State private var shown: Value?
    /// Thumb position (leading edge) while the finger drags it.
    @State private var dragX: CGFloat?
    @State private var commit: DispatchWorkItem?

    private static var slide: Animation { .spring(response: 0.3, dampingFraction: 0.86) }
    private static var inset: CGFloat { 3 }
    private var current: Value { shown ?? selection }
    private var currentIndex: Int { options.firstIndex { $0.value == current } ?? 0 }

    @ViewBuilder var body: some View {
        if compact { compactBody } else { fullBody }
    }

    private var fullBody: some View {
        EqualWidthRow {
            ForEach(options, id: \.value) { option in label(option) }
        }
        // Sized in the same layout pass as the labels, so the thumb is right from the first frame.
        .background {
            GeometryReader { proxy in thumb(segment: segmentWidth(proxy.size.width)) }
        }
        .padding(Self.inset)
        .background(Color(.tertiarySystemFill), in: Capsule())
        .overlay {
            GeometryReader { proxy in
                Color.clear
                    .contentShape(Capsule())
                    .gesture(drag(segment: segmentWidth(proxy.size.width - 2 * Self.inset)))
            }
        }
        .fixedSize()
        .onChange(of: selection) { _, new in
            // Changed from outside (not by a pending pick): follow it.
            if commit == nil { shown = new }
        }
        .onDisappear {
            commit?.cancel()
            commit = nil
        }
    }

    private func segmentWidth(_ total: CGFloat) -> CGFloat { total / CGFloat(max(options.count, 1)) }

    @ViewBuilder private func label(_ option: CapsuleOption<Value>) -> some View {
        if compact { compactLabel(option) } else { fullLabel(option) }
    }

    private func fullLabel(_ option: CapsuleOption<Value>) -> some View {
        let selected = option.value == current
        return Label(option.title, systemImage: option.symbol)
            .labelStyle(.titleAndIcon)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(selected ? Color.white : Color.secondary)
            .animation(.easeOut(duration: 0.18), value: selected)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : [.isButton])
            .accessibilityAction { pick(option.value) }
    }

    // MARK: Compact

    @Namespace private var thumbSpace

    /// Icon plus a title that folds to zero width (same views throughout, so the change animates smoothly instead of
    /// swapping label styles). The thumb sits behind the selected option and moves with the layout.
    private func compactLabel(_ option: CapsuleOption<Value>) -> some View {
        let selected = option.value == current
        let showTitle = selected || expanded
        return HStack(spacing: showTitle ? 6 : 0) {
            Image(systemName: option.symbol)
            Text(option.title)
                .fixedSize()
                .frame(width: showTitle ? nil : 0, alignment: .leading)
                .opacity(showTitle ? 1 : 0)
                .clipped()
        }
        .font(.subheadline.weight(.semibold))
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .foregroundStyle(selected ? Color.white : Color.secondary)
        .background {
            if selected && dragX == nil {
                Capsule()
                    .fill(Color.accentColor.gradient)
                    .matchedGeometryEffect(id: "thumb", in: thumbSpace)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : [.isButton])
        .accessibilityAction { pick(option.value) }
    }

    private static var space: String { "capsuleSwitch" }

    private var compactBody: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element.value) { index, option in
                label(option)
                    .fixedSize()
                    .background {
                        GeometryReader { proxy in
                            Color.clear.preference(key: SegmentFrames.self, value: [index: proxy.frame(in: .named(Self.space))])
                        }
                    }
            }
        }
        .coordinateSpace(name: Self.space)
        .onPreferenceChange(SegmentFrames.self) { frames = $0 }
        .background(alignment: .topLeading) { compactThumb }
        .padding(Self.inset)
        .background(Color(.tertiarySystemFill), in: Capsule())
        .overlay {
            Color.clear
                .contentShape(Capsule())
                .gesture(compactDrag)
        }
        .fixedSize()
        .onChange(of: selection) { _, new in
            if commit == nil { shown = new }
        }
        .onDisappear {
            commit?.cancel()
            commit = nil
            collapse?.cancel()
            collapse = nil
            expanded = false
        }
    }

    /// While dragging: the thumb follows the finger (the same matched view, so letting go glides into place).
    @ViewBuilder private var compactThumb: some View {
        if let dragX {
            let frame = frames[currentIndex] ?? .zero
            Capsule()
                .fill(Color.accentColor.gradient)
                .matchedGeometryEffect(id: "thumb", in: thumbSpace)
                .frame(width: frame.width, height: frame.height)
                .padding(.leading, min(max(dragX - frame.width / 2, 0), max(rowWidth - frame.width, 0)))
                .padding(.top, frame.minY)
        }
    }

    private var rowWidth: CGFloat { frames.values.map(\.maxX).max() ?? 0 }

    /// The option under a point of the row (the nearest one past either end).
    private func index(at x: CGFloat) -> Int {
        let sorted = frames.sorted { $0.key < $1.key }
        if let hit = sorted.first(where: { x < $0.value.maxX }) { return hit.key }
        return max(options.count - 1, 0)
    }

    private var compactDrag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                collapse?.cancel()
                collapse = nil
                if !expanded { withAnimation(.smooth(duration: 0.3)) { expanded = true } }
                guard dragX != nil || abs(value.translation.width) > 6 else { return }
                withAnimation(.interactiveSpring(response: 0.15)) { dragX = value.location.x - Self.inset }
            }
            .onEnded { value in
                let target = index(at: value.location.x - Self.inset)
                withAnimation(Self.slide) { dragX = nil }
                if options.indices.contains(target) { pick(options[target].value) }
                // Keep the titles a moment, so a tap shows what it switched to.
                let work = DispatchWorkItem {
                    collapse = nil
                    withAnimation(.smooth(duration: 0.4)) { expanded = false }
                }
                collapse = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
            }
    }

    /// The accent capsule under the selected option; follows the finger while dragging.
    private func thumb(segment: CGFloat) -> some View {
        let x = dragX ?? CGFloat(currentIndex) * segment
        return Capsule()
            .fill(Color.accentColor.gradient)
            .frame(width: segment)
            .offset(x: x)
            .animation(dragX == nil ? Self.slide : .interactiveSpring(response: 0.15), value: x)
    }

    private func drag(segment: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                // A tap shouldn't make the thumb jump to the finger first: only follow a real drag.
                guard segment > 0, dragX != nil || abs(value.translation.width) > 6 else { return }
                let total = segment * CGFloat(options.count)
                dragX = min(max(value.location.x - segment / 2, 0), total - segment)
            }
            .onEnded { value in
                guard segment > 0 else { return }
                let index = min(max(Int(value.location.x / segment), 0), options.count - 1)
                dragX = nil
                pick(options[index].value)
            }
    }

    private func pick(_ value: Value) {
        // Already there or on its way (a drag released on the same option just snaps back).
        guard value != current else { return }
        commit?.cancel()
        commit = nil
        withAnimation(Self.slide) { shown = value }
        Haptics.tap()
        // Back to the screen that is showing: nothing to swap.
        guard value != selection else { return }
        if commitDelay <= 0 {
            selection = value
            return
        }
        // Let the thumb arrive before the content behind it changes. A newer pick cancels this one,
        // so quick taps back and forth don't swap the screen twice.
        let work = DispatchWorkItem {
            commit = nil
            selection = value
        }
        commit = work
        DispatchQueue.main.asyncAfter(deadline: .now() + commitDelay, execute: work)
    }
}

/// Where each option of a compact `CapsuleSwitch` sits.
private struct SegmentFrames: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Lays its children out side by side, each as wide as the widest.
private struct EqualWidthRow: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let width = sizes.map(\.width).max() ?? 0
        return CGSize(width: width * CGFloat(subviews.count), height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let width = bounds.width / CGFloat(subviews.count)
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + width * (CGFloat(index) + 0.5), y: bounds.midY),
                          anchor: .center, proposal: ProposedViewSize(width: width, height: bounds.height))
        }
    }
}
