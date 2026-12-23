import SwiftUI
import WidgetKit

// What can be chosen under "Edit Widget" (the names shown there are in BrewCurveWidgets/WidgetIntents.swift).

/// What a tap on the widget opens.
enum WidgetTap: String, CaseIterable, Sendable {
    case start, brew, weigh, journal, beans

    var link: AppLink {
        switch self {
        case .start: return .start
        case .brew: return .brew
        case .weigh: return .weigh
        case .journal: return .journal
        case .beans: return .beans
        }
    }

    var title: String {
        switch self {
        case .start: return tr("Brew")
        case .brew: return tr("Brew tab")
        case .weigh: return tr("Weigh")
        case .journal: return tr("Journal")
        case .beans: return tr("Beans")
        }
    }

    var symbol: String {
        switch self {
        case .start: return "play.fill"
        case .brew: return "cup.and.saucer.fill"
        case .weigh: return "scalemass.fill"
        case .journal: return "book.closed.fill"
        case .beans: return "leaf.fill"
        }
    }

    var tint: Color {
        switch self {
        case .start, .brew: return Palette.mocha
        case .weigh: return Palette.honey
        case .journal: return Palette.lagoon
        case .beans: return Palette.leaf
        }
    }
}

/// The widget's color.
enum WidgetLook: String, CaseIterable, Sendable {
    /// The color of the brewer or bean it shows.
    case colorful
    /// The accent color chosen in the app.
    case accent
    case plain

    func tint(_ content: Color, _ snapshot: WidgetSnapshot?) -> Color {
        switch self {
        case .colorful: return content
        case .accent: return snapshot?.accentColor ?? Palette.dynamic(0xBC6A30, 0xE79756)
        case .plain: return .primary
        }
    }
}

/// The lower part of "Next brew".
enum NextBrewDetail: String, CaseIterable, Sendable {
    case beans, lastCup, today, nothing
}

/// The big number of "Coffee stats".
enum StatsNumber: String, CaseIterable, Sendable {
    case week, today, streak, rating
}

/// How "Coffee stats" draws the last seven days.
enum WeekStyle: String, CaseIterable, Sendable {
    case beans, bars
}

/// Which brew "Last cup" shows.
enum CupChoice: String, CaseIterable, Sendable {
    case latest, best
}

extension WidgetSnapshot {
    var accentColor: Color? { accent.map { Palette.dynamic($0.light, $0.dark) } }
}

extension WidgetSnapshot.BeanInfo {
    var tint: Color { process.map(Palette.process) ?? Palette.leaf }

    /// Fewer than 3 cups: time to order more.
    var isLow: Bool { (cupsLeft ?? Int.max) < 3 }

    /// "≈ 10 cups left", or grams before the first brew.
    var amountText: String {
        cupsLeft.map { tr($0 == 1 ? "≈ {n} cup left" : "≈ {n} cups left", ["n": $0]) } ?? tr("{n} g left", ["n": Int(remaining)])
    }

    /// "Frozen", "Ready in 9 days" or "16 d off roast"; nil without a roast date.
    func ageText(now: Date) -> String? {
        isFrozen == true ? tr("Frozen") : daysOffRoast(now: now).map { BeanAge.text($0) }
    }

    func freshnessText(now: Date) -> String? {
        if isFrozen == true { return tr("Frozen") }
        guard let days = daysOffRoast(now: now), let freshness = freshness(now: now) else { return nil }
        if freshness == .resting { return tr("Resting · ready in {n} d", ["n": BeanAge.restDays - days]) }
        return tr(freshness == .peak ? "In its prime · day {n}" : "Past its peak · day {n}", ["n": days])
    }
}

// MARK: - Building blocks

/// The widget's background: a card with its color coming in from the top left.
struct WidgetSurface: View {
    let tint: Color
    var plain = false

    var body: some View {
        ZStack {
            Color(uiColor: .secondarySystemGroupedBackground)
            if !plain {
                LinearGradient(colors: [tint.opacity(0.36), tint.opacity(0.07)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }
}

/// The brewer with coffee in it, on a tile in its color.
struct WidgetBrewerTile: View {
    let shape: BrewerShape
    var size: CGFloat = 40
    var level = 0.65

    var body: some View {
        BrewerDrawing(shape: shape, level: level, tint: shape.tint)
            .frame(width: size * 0.82, height: size * 0.82)
            .frame(width: size, height: size)
            .background(shape.tint.opacity(0.22), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A bean's photo, or a drawn bag in the color of its process. Fills the space it gets.
struct WidgetBeanPicture: View {
    let bean: WidgetSnapshot.BeanInfo
    var corner: CGFloat = 12

    var body: some View {
        GeometryReader { geo in
            Group {
                if let image = bean.photo.flatMap(SharedStore.photo) {
                    Image(uiImage: image).resizable().inFullColor().scaledToFill()
                } else {
                    ZStack {
                        bean.tint.opacity(0.25)
                        BagDrawing(tint: bean.tint, bean: Palette.color(bean.roastColor ?? 0xC2874A), side: min(geo.size.width, geo.size.height))
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        }
        .accessibilityHidden(true)
    }
}

extension Image {
    /// Photos keep their colors on a tinted Home Screen (iOS 18), instead of turning into a white square.
    @ViewBuilder
    func inFullColor() -> some View {
        if #available(iOS 18.0, *) {
            self.widgetAccentedRenderingMode(.fullColor)
        } else {
            self
        }
    }
}

/// How much is left, as a rounded bar.
struct WidgetBar: View {
    let value: Double
    let tint: Color
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { geo in
            Capsule().fill(Color.primary.opacity(0.13))
                .overlay(alignment: .leading) {
                    Capsule().fill(tint).frame(width: max(geo.size.width * min(max(value, 0), 1), height))
                }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Five stars with halves.
struct WidgetStars: View {
    let score: Double
    var size: CGFloat = 11

    var body: some View {
        HStack(spacing: 1) {
            ForEach(1...5, id: \.self) { star in
                Image(systemName: score >= Double(star) ? "star.fill" : (score >= Double(star) - 0.5 ? "star.leadinghalf.filled" : "star"))
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(score >= Double(star) - 0.5 ? Palette.honey : Color.secondary.opacity(0.5))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("{stars} stars", ["stars": num1(score)]))
    }
}

/// A brew's weight curve.
struct WidgetCurve: View {
    let points: [CGPoint]
    let tint: Color

    var body: some View {
        ZStack {
            CurveShape(points: points, closed: true)
                .fill(LinearGradient(colors: [tint.opacity(0.4), tint.opacity(0.03)], startPoint: .top, endPoint: .bottom))
            CurveShape(points: points, closed: false)
                .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
        .padding(.top, 2)
        .accessibilityHidden(true)
    }
}

/// A value with its icon, e.g. a drop and "250 g".
struct WidgetFact: View {
    let symbol: String
    let text: String
    let tint: Color

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(text).lineLimit(1)
        }
        .font(.caption.weight(.medium))
        .minimumScaleFactor(0.8)
    }
}

/// The last seven days, today last: a bean for every day with a brew, or bars.
struct WidgetWeek: View {
    let perDay: [Int]
    let date: Date
    let style: WeekStyle
    let tint: Color
    var height: CGFloat = 22

    var body: some View {
        VStack(spacing: 3) {
            Group {
                switch style {
                case .bars:
                    DayBars(perDay: perDay, highlightToday: true, tint: tint)
                case .beans:
                    HStack(spacing: 0) {
                        ForEach(Array(perDay.enumerated()), id: \.offset) { _, count in
                            BeanGlyph(filled: count > 0)
                                .aspectRatio(0.8, contentMode: .fit)
                                .overlay(alignment: .topTrailing) {
                                    if count > 1 {
                                        Text("\(count)")
                                            .font(.system(size: 8, weight: .heavy, design: .rounded))
                                            .foregroundStyle(.white)
                                            .frame(minWidth: 12, minHeight: 12)
                                            .background(Palette.coral, in: Circle())
                                            .offset(x: 4, y: -3)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .frame(height: height)
            HStack(spacing: 0) {
                ForEach(Array(labels.enumerated()), id: \.offset) { index, label in
                    Text(label)
                        .font(.system(size: 9, weight: index == 6 ? .heavy : .medium, design: .rounded))
                        .foregroundStyle(index == 6 ? AnyShapeStyle(tint) : AnyShapeStyle(.secondary))
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Brews per day this week: {counts}", ["counts": perDay.map(String.init).joined(separator: ", ")]))
    }

    /// Weekday initials for the last 7 days, today last.
    private var labels: [String] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: date)
        return (0..<7).reversed().map { offset in
            let day = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
            return String(day.formatted(.dateTime.weekday(.narrow).locale(Lang.locale)))
        }
    }
}

/// Brews per day as small bars, today last.
struct DayBars: View {
    let perDay: [Int]
    var highlightToday = false
    var tint: Color = .primary

    var body: some View {
        GeometryReader { geo in
            let top = max(perDay.max() ?? 0, 1)
            HStack(alignment: .bottom, spacing: max(geo.size.width * 0.03, 2)) {
                ForEach(Array(perDay.enumerated()), id: \.offset) { index, count in
                    let isToday = highlightToday && index == perDay.count - 1
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(tint.opacity(count == 0 ? 0.2 : (isToday ? 1 : 0.6)))
                        .frame(height: count == 0 ? 3 : max(geo.size.height * CGFloat(count) / CGFloat(top), 4))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }
        .accessibilityLabel(tr("Brews per day this week: {counts}", ["counts": perDay.map(String.init).joined(separator: ", ")]))
    }
}

/// A symbol over a number for the circular Lock Screen widgets, with room to the edge like the system widgets.
struct CircleValue: View {
    let symbol: String
    let value: String

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
            Text(value)
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
        }
        .padding(8)
    }
}

/// A button in medium and large widgets (small ones have a single tap target for the whole widget).
struct WidgetLinkButton: View {
    let tap: WidgetTap
    var tint: Color?

    var body: some View {
        let color = tint ?? tap.tint
        Link(destination: tap.link.url) {
            Label(tap.title, systemImage: tap.symbol)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 6)
                .background(color.opacity(0.22), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .foregroundStyle(color)
        }
    }
}

/// Before the app has shared anything (or without the App Group).
struct WidgetEmpty: View {
    var text = tr("Open BrewCurve once to see your coffee here.")

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetBrewerTile(shape: .v60, size: 44)
            Text(text).font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
