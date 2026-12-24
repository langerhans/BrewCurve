import SwiftUI
import WidgetKit

// The widgets' contents. In the shared folder so the app can show them too (the UI tests take their screenshots there).

// MARK: - Next brew

struct NextBrewWidgetView: View {
    let snapshot: WidgetSnapshot?
    let date: Date
    let family: WidgetFamily
    var detail = NextBrewDetail.beans
    var look = WidgetLook.colorful

    /// What a tap starts: the recipe set up on the Brew tab.
    private var recipe: String? { snapshot?.setup?.recipeName ?? snapshot?.next?.recipeName ?? snapshot?.lastBrew?.recipeName }
    private var shape: BrewerShape { snapshot?.setup?.shape ?? snapshot?.lastBrew?.shape ?? .v60 }
    var tint: Color { look.tint(shape.tint, snapshot) }

    var body: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        default: small
        }
    }

    // Home Screen

    @ViewBuilder
    private var small: some View {
        if let recipe {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    WidgetBrewerTile(shape: shape, size: 42)
                    Spacer(minLength: 4)
                    badge
                }
                Spacer(minLength: 4)
                Text(recipe).font(.subheadline.weight(.bold)).lineLimit(2).minimumScaleFactor(0.85)
                if let line = amounts {
                    Text(line).font(.caption2.weight(.medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                detailRow.padding(.top, 6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            WidgetEmpty()
        }
    }

    @ViewBuilder
    private var medium: some View {
        if let recipe {
            HStack(spacing: 14) {
                BrewerDrawing(shape: shape, level: 0.65, tint: shape.tint)
                    .aspectRatio(1, contentMode: .fit)
                    .padding(8)
                    .background(shape.tint.opacity(0.2), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .frame(maxWidth: 104, maxHeight: 104)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(tr("Next brew")).font(.caption.weight(.semibold)).foregroundStyle(tint)
                        Spacer(minLength: 4)
                        badge
                    }
                    Text(recipe).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                    facts
                    Spacer(minLength: 0)
                    detailRow
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        } else {
            WidgetEmpty()
        }
    }

    /// Days off roast, or today's cups when no dated bean is shown.
    @ViewBuilder
    private var badge: some View {
        if detail == .beans, let days = snapshot?.bean?.daysOffRoast(now: date) {
            pill(BeanAge.count(days), symbol: "calendar")
        } else if let today = snapshot?.stats(now: date)?.brewsToday, today > 0, detail != .today {
            pill("\(today)", symbol: "cup.and.saucer.fill")
        }
    }

    private func pill(_ text: String, symbol: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 9, weight: .bold))
            Text(text).font(.caption2.weight(.bold)).monospacedDigit()
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(tint.opacity(0.18), in: Capsule())
    }

    /// "23 clicks · 15 g".
    private var amounts: String? {
        let parts = [snapshot?.setupGrind, snapshot?.setup.map { "\(Int($0.dose.rounded())) g" },
                     snapshot?.setup?.temperature.map { "\(Int($0.rounded()))°" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var facts: some View {
        HStack(spacing: 9) {
            if let setup = snapshot?.setup {
                WidgetFact(symbol: "scalemass.fill", text: "\(Int(setup.dose.rounded())) g", tint: Palette.honey)
                if let water = setup.water {
                    WidgetFact(symbol: "drop.fill", text: "\(Int(water.rounded())) g", tint: Palette.sky)
                }
            }
            if let grind = snapshot?.setupGrind {
                WidgetFact(symbol: "dial.medium", text: grind, tint: Palette.slate)
            } else if let temperature = snapshot?.setup?.temperature {
                WidgetFact(symbol: "thermometer.medium", text: "\(Int(temperature.rounded()))°", tint: Palette.coral)
            }
        }
    }

    /// The chosen detail; without a bean the last cup takes its place, so the widget is never half empty.
    @ViewBuilder
    private var detailRow: some View {
        switch detail {
        case .nothing: EmptyView()
        case .beans:
            if let bean = snapshot?.bean { beanRow(bean) } else { lastCupRow }
        case .lastCup: lastCupRow
        case .today: todayRow
        }
    }

    private func beanRow(_ bean: WidgetSnapshot.BeanInfo) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(bean.name).lineLimit(1)
                Spacer(minLength: 2)
                Text(bean.cupsLeft.map { "≈ \($0)×" } ?? "\(Int(bean.remaining)) g").foregroundStyle(.secondary).fixedSize()
            }
            .font(.caption2.weight(.semibold))
            WidgetBar(value: bean.fraction, tint: bean.isLow ? Palette.coral : bean.tint)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(bean.name), \(bean.amountText)")
    }

    @ViewBuilder
    private var lastCupRow: some View {
        if let last = snapshot?.lastBrew {
            VStack(alignment: .leading, spacing: 3) {
                if last.rating > 0 { WidgetStars(score: last.rating) }
                Text(tr("Last cup {ago}", ["ago": WidgetSnapshot.ago(last.date, now: date).lowercasedFirst]))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
            }
        } else {
            todayRow
        }
    }

    private var todayRow: some View {
        let today = snapshot?.stats(now: date)?.brewsToday ?? 0
        return HStack(spacing: 3) {
            ForEach(0..<min(max(today, 1), 5), id: \.self) { _ in
                BeanGlyph(filled: today > 0).frame(width: 13, height: 16)
            }
            Text(today == 0 ? tr("No coffee yet") : tr(today == 1 ? "{n} cup today" : "{n} cups today", ["n": today]))
                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    // Lock Screen

    private var inline: some View {
        Group {
            if let bean = snapshot?.bean {
                Label([bean.name, bean.daysOffRoast(now: date).map(BeanAge.count), snapshot?.setupGrind].compactMap { $0 }.joined(separator: " · "),
                      systemImage: "leaf.fill")
            } else if let brew = snapshot?.lastBrew {
                Label("\(brew.recipeName) · \(WidgetSnapshot.ago(brew.date, now: date))", systemImage: "drop.fill")
            } else {
                Label("BrewCurve", systemImage: "drop.fill")
            }
        }
    }

    private var circular: some View {
        Group {
            if let bean = snapshot?.bean {
                Gauge(value: bean.fraction) {
                    Image(systemName: "leaf.fill")
                } currentValueLabel: {
                    Text(bean.daysOffRoast(now: date).map(BeanAge.count) ?? "\(Int(bean.remaining))")
                        .font(.system(.body, design: .rounded).weight(.semibold))
                }
                .gaugeStyle(.accessoryCircular)
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "drop.fill").font(.title2)
                }
            }
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let recipe {
                Label(recipe, systemImage: "drop.fill").font(.headline).lineLimit(1).widgetAccentable()
                if let amounts { Text(amounts).font(.caption.weight(.semibold)).lineLimit(1) }
                switch detail {
                case .beans where snapshot?.bean != nil:
                    if let bean = snapshot?.bean {
                        Text([bean.name, bean.daysOffRoast(now: date).map(BeanAge.count)].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).lineLimit(1)
                    }
                case .today:
                    Text(tr("{n} today", ["n": snapshot?.stats(now: date)?.brewsToday ?? 0])).font(.caption)
                case .nothing: EmptyView()
                default:
                    if let last = snapshot?.lastBrew {
                        Text(tr("Last cup {ago}", ["ago": WidgetSnapshot.ago(last.date, now: date).lowercasedFirst])).font(.caption).lineLimit(1)
                    }
                }
            } else {
                Text("BrewCurve").font(.headline)
                Text(tr("Open the app once to see your next brew.")).font(.caption).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension String {
    /// "Yesterday" → "yesterday" in the middle of a line.
    var lowercasedFirst: String { String(prefix(1)).lowercased() + String(dropFirst()) }
}

// MARK: - Last cup

/// A brew with its pour curve: the latest, or the best rated one to brew again.
struct CupWidgetView: View {
    let snapshot: WidgetSnapshot?
    let date: Date
    let family: WidgetFamily
    var choice = CupChoice.latest
    var look = WidgetLook.colorful

    private var cup: WidgetSnapshot.LastBrew? { choice == .best ? snapshot?.best : snapshot?.lastBrew }
    var tint: Color { look.tint(cup?.shape.tint ?? Palette.honey, snapshot) }

    var body: some View {
        if let cup {
            switch family {
            case .accessoryRectangular: rectangular(cup)
            case .systemMedium: medium(cup)
            default: small(cup)
            }
        } else if family == .accessoryRectangular {
            Text(emptyText).font(.caption)
        } else {
            WidgetEmpty(text: emptyText)
        }
    }

    private var emptyText: String {
        if snapshot == nil { return tr("Open BrewCurve once to see your coffee here.") }
        return tr(choice == .best ? "Rate a brew and your best cup shows up here." : "Your next brew shows up here.")
    }

    private func small(_ cup: WidgetSnapshot.LastBrew) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                WidgetBrewerTile(shape: cup.shape, size: 30)
                Spacer(minLength: 4)
                if cup.rating > 0 {
                    HStack(spacing: 2) {
                        Image(systemName: "star.fill").foregroundStyle(Palette.honey)
                        Text(num1(cup.rating))
                    }
                    .font(.caption.weight(.bold))
                }
            }
            curve(cup)
            Text(cup.recipeName).font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.85)
            Text(caption(cup)).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private func medium(_ cup: WidgetSnapshot.LastBrew) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    WidgetBrewerTile(shape: cup.shape, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr(choice == .best ? "Best cup" : "Last cup")).font(.caption.weight(.semibold)).foregroundStyle(tint)
                        Text(WidgetSnapshot.ago(cup.date, now: date)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text(cup.recipeName).font(.subheadline.weight(.bold)).lineLimit(2).minimumScaleFactor(0.85)
                if let bean = cup.beanName { Text(bean).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                Spacer(minLength: 0)
                if cup.rating > 0 { WidgetStars(score: cup.rating, size: 13) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 7) {
                curve(cup)
                HStack(spacing: 8) {
                    if let dose = cup.dose { WidgetFact(symbol: "scalemass.fill", text: "\(Int(dose.rounded())) g", tint: Palette.honey) }
                    if let time = cup.time, time > 0 { WidgetFact(symbol: "timer", text: clock(time), tint: Palette.plum) }
                }
                if !cup.grind.isEmpty { WidgetFact(symbol: "dial.medium", text: cup.grind, tint: Palette.slate) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func rectangular(_ cup: WidgetSnapshot.LastBrew) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(cup.recipeName).font(.headline).lineLimit(1).widgetAccentable()
                Text([cup.rating > 0 ? "★ \(num1(cup.rating))" : nil, cup.grind.isEmpty ? nil : cup.grind]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).lineLimit(1)
                Text(WidgetSnapshot.ago(cup.date, now: date)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let points = cup.curve, points.count > 1 {
                WidgetCurve(points: points, tint: .primary).frame(width: 46)
            }
        }
    }

    /// The pour curve; without a scale the brewer is drawn in its place.
    @ViewBuilder
    private func curve(_ cup: WidgetSnapshot.LastBrew) -> some View {
        if let points = cup.curve, points.count > 1 {
            WidgetCurve(points: points, tint: tint).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Text(tr("No curve: brewed without a scale")).font(.caption2).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func caption(_ cup: WidgetSnapshot.LastBrew) -> String {
        // The best cup is there to be brewed again: its grind says more than its age.
        if choice == .best, !cup.grind.isEmpty { return "\(tr("Best cup")) · \(cup.grind)" }
        return WidgetSnapshot.ago(cup.date, now: date)
    }

    private func clock(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Coffee stats

struct StatsWidgetView: View {
    let snapshot: WidgetSnapshot?
    let date: Date
    let family: WidgetFamily
    var number = StatsNumber.week
    var week = WeekStyle.beans
    var look = WidgetLook.colorful

    private var stats: WidgetSnapshot.Stats? { snapshot?.stats(now: date) }
    var tint: Color { look.tint(Self.tint(number), snapshot) }

    private static func tint(_ number: StatsNumber) -> Color {
        switch number {
        case .week: return Palette.mocha
        case .today: return Palette.sky
        case .streak: return Palette.coral
        case .rating: return Palette.honey
        }
    }

    private static func symbol(_ number: StatsNumber) -> String {
        switch number {
        case .week, .today: return "cup.and.saucer.fill"
        case .streak: return "flame.fill"
        case .rating: return "star.fill"
        }
    }

    private func value(_ number: StatsNumber, _ stats: WidgetSnapshot.Stats) -> String {
        switch number {
        case .week: return "\(stats.weekTotal)"
        case .today: return "\(stats.brewsToday)"
        case .streak: return "\(stats.streak)"
        case .rating: return stats.averageRating.map(num1) ?? "–"
        }
    }

    private func label(_ number: StatsNumber, _ stats: WidgetSnapshot.Stats) -> String {
        switch number {
        case .week: return tr("this week")
        case .today: return tr("today")
        case .streak: return tr(stats.streak == 1 ? "day in a row" : "days in a row")
        case .rating: return tr("average")
        }
    }

    var body: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        case .systemLarge: large
        default: small
        }
    }

    // Home Screen

    @ViewBuilder
    private var small: some View {
        if let stats {
            VStack(alignment: .leading, spacing: 2) {
                bigNumber(stats)
                Text(others(stats)).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                WidgetWeek(perDay: stats.perDay, date: date, style: week, tint: tint, height: 24)
            }
        } else {
            WidgetEmpty()
        }
    }

    private func bigNumber(_ stats: WidgetSnapshot.Stats) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(value(number, stats)).font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                Spacer(minLength: 4)
                Image(systemName: Self.symbol(number)).font(.title3.weight(.semibold)).foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            Text(label(number, stats)).font(.caption.weight(.semibold))
        }
        .accessibilityElement(children: .combine)
    }

    /// The numbers that aren't the big one.
    private func others(_ stats: WidgetSnapshot.Stats) -> String {
        [number == .week ? nil : tr("{n} this week", ["n": stats.weekTotal]),
         number == .streak || stats.streak < 2 ? nil : tr("{n} days in a row", ["n": stats.streak]),
         number == .rating ? nil : stats.averageRating.map { "★ \(num1($0))" }]
            .compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder
    private var medium: some View {
        if let stats {
            VStack(spacing: 10) {
                tiles(stats)
                WidgetWeek(perDay: stats.perDay, date: date, style: week, tint: tint, height: 30).frame(maxHeight: .infinity)
            }
        } else {
            WidgetEmpty()
        }
    }

    /// All four numbers, the chosen one first and highlighted.
    private func tiles(_ stats: WidgetSnapshot.Stats) -> some View {
        HStack(spacing: 7) {
            ForEach([number] + StatsNumber.allCases.filter { $0 != number }, id: \.self) { item in
                let color = look == .colorful ? Self.tint(item) : tint
                VStack(spacing: 1) {
                    HStack(spacing: 3) {
                        Image(systemName: Self.symbol(item)).font(.system(size: 10, weight: .bold)).foregroundStyle(color)
                        Text(value(item, stats)).font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit()
                    }
                    Text(item == .streak ? tr("in a row") : label(item, stats)).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(color.opacity(item == number ? 0.26 : 0.11), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(value(item, stats)) \(label(item, stats))")
            }
        }
    }

    @ViewBuilder
    private var large: some View {
        if let stats {
            VStack(spacing: 12) {
                tiles(stats)
                WidgetWeek(perDay: stats.perDay, date: date, style: week, tint: tint, height: 38)
                if let cup = snapshot?.lastBrew { cupRow(cup) }
                if let bean = snapshot?.bean { beanRow(bean) }
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    WidgetLinkButton(tap: .start)
                    WidgetLinkButton(tap: .weigh)
                }
                .frame(height: 40)
            }
        } else {
            WidgetEmpty()
        }
    }

    private func cupRow(_ cup: WidgetSnapshot.LastBrew) -> some View {
        HStack(spacing: 10) {
            WidgetBrewerTile(shape: cup.shape, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(cup.recipeName).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text([cup.rating > 0 ? "★ \(num1(cup.rating))" : nil, WidgetSnapshot.ago(cup.date, now: date)]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let points = cup.curve, points.count > 1 {
                WidgetCurve(points: points, tint: cup.shape.tint).frame(width: 74, height: 34)
            }
        }
    }

    private func beanRow(_ bean: WidgetSnapshot.BeanInfo) -> some View {
        HStack(spacing: 10) {
            WidgetBeanPicture(bean: bean).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(bean.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text([bean.amountText, bean.ageText(now: date)].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                WidgetBar(value: bean.fraction, tint: bean.isLow ? Palette.coral : bean.tint)
            }
        }
    }

    // Lock Screen

    private var inline: some View {
        Group {
            if let stats {
                Label([tr(stats.weekTotal == 1 ? "{n} brew this week" : "{n} brews this week", ["n": stats.weekTotal]),
                       stats.averageRating.map { "★ \(num1($0))" }].compactMap { $0 }.joined(separator: " · "),
                      systemImage: "cup.and.saucer.fill")
            } else {
                Label(tr("Brew a coffee"), systemImage: "cup.and.saucer.fill")
            }
        }
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            CircleValue(symbol: Self.symbol(number), value: stats.map { value(number, $0) } ?? "–")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stats.map { "\(value(number, $0)) \(label(number, $0))" } ?? tr("Coffee stats"))
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let stats {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(value(number, stats)) \(label(number, stats))").font(.headline).lineLimit(1).widgetAccentable()
                    Spacer(minLength: 4)
                    if stats.streak > 1, number != .streak { Label("\(stats.streak)", systemImage: "flame.fill").font(.caption.weight(.semibold)) }
                }
                DayBars(perDay: stats.perDay, highlightToday: true).frame(height: 16)
                Text([stats.brewsToday > 0 ? tr("{n} today", ["n": stats.brewsToday]) : tr("None yet today"),
                      number == .rating ? nil : stats.averageRating.map { tr("★ {stars} avg", ["stars": num1($0)]) }]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).lineLimit(1)
            } else {
                Text(tr("Coffee stats")).font(.headline)
                Text(tr("Open BrewCurve once, then brew.")).font(.caption).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Beans left

struct BeansWidgetView: View {
    let snapshot: WidgetSnapshot?
    let date: Date
    let family: WidgetFamily
    /// The chosen bag; nil = the one on the Brew tab.
    var beanID: String?
    var look = WidgetLook.colorful

    /// The chosen bag, or the one on the Brew tab once the chosen one is finished.
    private var bean: WidgetSnapshot.BeanInfo? {
        beanID.flatMap { id in snapshot?.shelf?.first { $0.id == id } } ?? snapshot?.bean ?? snapshot?.shelf?.first
    }

    private var shelf: [WidgetSnapshot.BeanInfo] {
        guard let bean else { return [] }
        return [bean] + (snapshot?.shelf ?? []).filter { $0.id != bean.id }
    }

    var tint: Color { look.tint(bean?.tint ?? Palette.leaf, snapshot) }

    var body: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        default: small
        }
    }

    private var emptyText: String {
        tr(snapshot == nil ? "Open BrewCurve once to see your beans here." : "Add beans in BrewCurve and they show up here.")
    }

    // Home Screen

    @ViewBuilder
    private var small: some View {
        if let bean {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 8) {
                    WidgetBeanPicture(bean: bean, corner: 14).frame(width: 58, height: 58)
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: -3) {
                        Text(bean.cupsLeft.map(String.init) ?? "\(Int(bean.remaining))")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(bean.isLow ? Palette.coral : Color.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(tr(bean.cupsLeft == nil ? "g left" : (bean.cupsLeft == 1 ? "cup left" : "cups left")))
                            .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 4)
                Text(bean.name).font(.caption.weight(.bold)).lineLimit(2).minimumScaleFactor(0.85)
                WidgetBar(value: bean.fraction, tint: bean.isLow ? Palette.coral : (look == .plain ? bean.tint : tint)).padding(.vertical, 5)
                Text(bean.freshnessText(now: date) ?? bean.roaster).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
            }
        } else {
            WidgetEmpty(text: emptyText)
        }
    }

    /// Up to four open bags side by side.
    @ViewBuilder
    private var medium: some View {
        if shelf.isEmpty {
            WidgetEmpty(text: emptyText)
        } else {
            HStack(alignment: .top, spacing: 10) {
                ForEach(Array(shelf.prefix(4).enumerated()), id: \.offset) { _, bean in
                    VStack(alignment: .leading, spacing: 4) {
                        WidgetBeanPicture(bean: bean, corner: 14)
                            .overlay(alignment: .bottomLeading) {
                                if let days = bean.daysOffRoast(now: date) {
                                    Text(BeanAge.count(days))
                                        .font(.system(size: 9, weight: .bold, design: .rounded))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(.black.opacity(0.55), in: Capsule())
                                        .padding(5)
                                }
                            }
                        Text(bean.name).font(.caption2.weight(.bold)).lineLimit(1)
                        WidgetBar(value: bean.fraction, tint: bean.isLow ? Palette.coral : bean.tint, height: 4)
                        Text(bean.cupsLeft.map { tr($0 == 1 ? "{n} cup" : "{n} cups", ["n": $0]) } ?? "\(Int(bean.remaining)) g")
                            .font(.system(size: 10, weight: .medium)).foregroundStyle(bean.isLow ? Palette.coral : Color.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: 110)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(bean.name), \(bean.amountText)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // Lock Screen

    private var inline: some View {
        Group {
            if let bean {
                Label("\(bean.name) · \(bean.amountText)", systemImage: bean.isLow ? "exclamationmark.circle" : "leaf.fill")
            } else {
                Label(tr("No beans selected"), systemImage: "leaf")
            }
        }
    }

    private var circular: some View {
        Group {
            if let bean {
                Gauge(value: bean.fraction) {
                    Image(systemName: "leaf.fill")
                } currentValueLabel: {
                    VStack(spacing: -2) {
                        Text(bean.cupsLeft.map(String.init) ?? "\(Int(bean.remaining))")
                            .font(.system(.body, design: .rounded).weight(.bold))
                        Text(bean.cupsLeft == nil ? "g" : tr("cups")).font(.system(size: 8, weight: .semibold))
                    }
                }
                .gaugeStyle(.accessoryCircular)
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: "leaf").font(.title2)
                }
            }
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let bean {
                Label(bean.name, systemImage: "leaf.fill").font(.headline).lineLimit(1).widgetAccentable()
                Text(bean.isLow ? tr("Running low: {amount}", ["amount": bean.amountText]) : bean.amountText)
                    .font(.caption.weight(bean.isLow ? .bold : .regular)).lineLimit(1)
                if let fresh = bean.freshnessText(now: date) {
                    Text(fresh).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            } else {
                Text(tr("Beans left")).font(.headline)
                Text(emptyText).font(.caption).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Quick start

struct QuickWidgetView: View {
    let snapshot: WidgetSnapshot?
    let date: Date
    let family: WidgetFamily
    var first = WidgetTap.start
    var second = WidgetTap.weigh
    var third = WidgetTap.journal
    var look = WidgetLook.colorful

    private var setup: WidgetSnapshot.Setup? { snapshot?.setup }
    private var today: Int { snapshot?.stats(now: date)?.brewsToday ?? 0 }
    private var shape: BrewerShape { setup?.shape ?? .v60 }
    private var brews: Bool { first == .start || first == .brew }
    var tint: Color { look.tint(brews ? shape.tint : first.tint, snapshot) }

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        default: small
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                picture(size: 46)
                Spacer(minLength: 4)
                if today > 0 {
                    Text(tr(today == 1 ? "{n} cup" : "{n} cups", ["n": today])).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                }
            }
            if brews, let setup {
                Text(setup.recipeName).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
            Label(first.title, systemImage: first.symbol)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(tint.opacity(0.25), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .foregroundStyle(tint)
        }
    }

    @ViewBuilder
    private func picture(size: CGFloat) -> some View {
        if brews {
            WidgetBrewerTile(shape: shape, size: size)
        } else {
            Image(systemName: first.symbol)
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(tint.opacity(0.2), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        }
    }

    private var medium: some View {
        VStack(spacing: 10) {
            HStack(spacing: 11) {
                WidgetBrewerTile(shape: shape, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(setup?.recipeName ?? "BrewCurve").font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                    Text([setup.map { "\(Int($0.dose.rounded())) g" }, snapshot?.setupGrind,
                          today == 0 ? tr("no coffee yet today") : tr(today == 1 ? "{n} cup today" : "{n} cups today", ["n": today])]
                            .compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                ForEach(Array([first, second, third].enumerated()), id: \.offset) { _, tap in
                    WidgetLinkButton(tap: tap, tint: look == .colorful ? nil : tint)
                }
            }
        }
    }

    /// A tap does the first action; the circle shows how many cups today.
    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            CircleValue(symbol: first.symbol, value: "\(today)")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(first.title). \(tr("{n} today", ["n": today]))")
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(first.title, systemImage: first.symbol).font(.headline).widgetAccentable()
            if let setup {
                Text("\(setup.recipeName) · \(Int(setup.dose.rounded())) g").font(.caption).lineLimit(1)
            }
            Text(snapshot?.setupGrind ?? (today == 0 ? tr("No coffee yet today") : tr("{n} today", ["n": today])))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
