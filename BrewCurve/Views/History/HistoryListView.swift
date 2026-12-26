import SwiftUI
import SwiftData

struct HistoryListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Brew.date, order: .reverse) private var brews: [Brew]
    @State private var search = ""
    @State private var filter = JournalFilter()
    @State private var showImport = false
    @State private var showDeleted = false
    @AppStorage("journal.view") private var view = "journal"
    @Namespace private var cards

    private var filtered: [Brew] {
        let chosen = filter.isActive
            ? brews.filter {
                filter.matches(isEspresso: $0.isEspresso, isReviewed: $0.isReviewed, bean: $0.bean?.displayName,
                               recipe: $0.recipeName)
            }
            : brews
        guard !search.isEmpty else { return chosen }
        return chosen.filter {
            $0.recipeName.localizedCaseInsensitiveContains(search)
                || ($0.bean?.name.localizedCaseInsensitiveContains(search) ?? false)
                || ($0.bean?.roaster.localizedCaseInsensitiveContains(search) ?? false)
                || $0.notes.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        let filtered = filtered
        NavigationStack {
            Group {
                if view == "stats" && !brews.isEmpty {
                    StatsView().transition(.move(edge: .trailing).combined(with: .opacity))
                } else if brews.isEmpty {
                    ContentUnavailableView {
                        Label(tr("No coffee here yet"), systemImage: "cup.and.saucer")
                    } description: {
                        Text(tr("Time for the first one. Every brew you finish is saved here with its pour curve, rating and suggestions."))
                    } actions: {
                        Button(tr("Import from Beanconqueror")) { showImport = true }
                    }
                } else {
                    List {
                        Section {
                            JournalFilterBar(filter: $filter,
                                             beans: brews.compactMap { brew in
                                                 brew.bean.map { JournalFilter.BeanOption(name: $0.name, roaster: $0.roaster,
                                                                                          display: $0.displayName) }
                                             },
                                             recipes: JournalFilter.options(brews.map(\.recipeName)))
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        if filtered.isEmpty {
                            ContentUnavailableView {
                                Label(tr("No matching brews"), systemImage: "line.3.horizontal.decrease.circle")
                            } actions: {
                                Button(tr("Show all")) {
                                    filter = JournalFilter()
                                    search = ""
                                }
                            }
                            .listRowBackground(Color.clear)
                        }
                        if !filter.isActive && search.isEmpty {
                            Section { LastWeekCard(brews: brews) }
                        }
                        ForEach(JournalSections.group(filtered, date: \.date)) { section in
                            Section {
                                ForEach(section.items) { brew in
                                    NavigationLink {
                                        BrewDetailView(brew: brew).zoomTarget(brew.id, in: cards)
                                    } label: {
                                        BrewRow(brew: brew).zoomSource(brew.id, in: cards)
                                    }
                                    .listRowBackground(BeanRowBackground(color: brew.bean?.color))
                                    // Not `onDelete`: that takes the row away even if the brew had to be kept.
                                    .swipeActions {
                                        Button(tr("Delete"), systemImage: "trash") { delete(brew) }.tint(.red)
                                    }
                                }
                            } header: {
                                HStack {
                                    Text(section.title).foregroundStyle(Color.primary)
                                    Spacer()
                                    Text("\(section.items.count)").foregroundStyle(.secondary).monospacedDigit()
                                }
                                .font(.headline)
                                .textCase(nil)
                            }
                        }
                    }
                    .listSectionSpacing(.compact)
                    .animation(.spring(response: 0.4, dampingFraction: 0.8), value: filter)
                    .searchable(text: $search, prompt: tr("Recipe, bean, roaster, notes"))
                    .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: view)
            .seasonTitle(tr("Journal"))
            .toolbar {
                if !brews.isEmpty {
                    ToolbarItem(placement: .principal) {
                        CapsuleSwitch(options: [CapsuleOption(value: "journal", title: tr("Journal"), symbol: "list.bullet"),
                                                CapsuleOption(value: "stats", title: tr("Stats"), symbol: "chart.bar.fill")],
                                      selection: $view)
                            .accessibilityIdentifier("journal.view")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { showImport = true } label: {
                            Label(tr("Import Beanconqueror backup…"), systemImage: "square.and.arrow.down")
                        }
                        Button { showDeleted = true } label: { Label(tr("Recently deleted"), systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel(tr("More"))
                }
            }
            .fileImport(isPresented: $showImport)
            .sheet(isPresented: $showDeleted) {
                NavigationStack { RecentlyDeletedView() }.appTint()
            }
        }
    }

    private func delete(_ brew: Brew) {
        withAnimation { BrewTrash.shared.delete([brew], from: context) }
    }
}

/// The journal's filters in two tidy rows: All / Filter / Espresso as one segmented control, then three equal fields
/// for one bean, one recipe and the brews still to review.
private struct JournalFilterBar: View {
    @Binding var filter: JournalFilter
    let beans: [JournalFilter.BeanOption]
    let recipes: [String]

    var body: some View {
        VStack(spacing: 10) {
            SegmentBar(options: JournalFilter.Kind.allCases.map(Self.option), selection: filter.kind) { filter.kind = $0 }
            HStack(spacing: 8) {
                if !beans.isEmpty {
                    beanMenu.accessibilityIdentifier("journal.filter.bean")
                }
                if recipes.count > 1 {
                    menu(title: tr("Recipe"), anyTitle: tr("Any recipe"), symbol: "book.closed", options: recipes, selection: $filter.recipe)
                }
                Button {
                    filter.toReview.toggle()
                    Haptics.tap()
                } label: {
                    FilterField(title: tr("To review"), symbol: filter.toReview ? "star.fill" : "star",
                                isActive: filter.toReview, showsChevron: false)
                }
            }
        }
        .buttonStyle(PressableButtonStyle())
        .padding(.vertical, 6)
    }

    private static func option(_ kind: JournalFilter.Kind) -> SegmentOption<JournalFilter.Kind> {
        let id = "journal.filter.\(kind.rawValue)"
        switch kind {
        case .all: return SegmentOption(value: kind, title: kind.title, symbol: "square.grid.2x2", identifier: id)
        case .filter: return SegmentOption(value: kind, title: kind.title, symbol: "drop.fill", tint: Palette.sky, identifier: id)
        case .espresso:
            return SegmentOption(value: kind, title: kind.title, symbol: "cup.and.saucer.fill", tint: Palette.mocha, identifier: id)
        }
    }

    /// The beans grouped under their roaster; the chip shows just the bean's name.
    private var beanMenu: some View {
        let groups = JournalFilter.beansByRoaster(beans)
        let chosen = beans.first { $0.display == filter.bean }
        return Menu {
            Button(tr("Any bean")) { filter.bean = nil }
            ForEach(groups, id: \.roaster) { group in
                Section(group.roaster.isEmpty ? tr("No roaster") : group.roaster) {
                    ForEach(group.beans, id: \.display) { bean in
                        Button {
                            filter.bean = bean.display
                        } label: {
                            if filter.bean == bean.display { Label(bean.name, systemImage: "checkmark") } else { Text(bean.name) }
                        }
                    }
                }
            }
        } label: {
            FilterField(title: chosen?.name ?? tr("Bean"), symbol: "leaf", isActive: filter.bean != nil)
        }
    }

    private func menu(title: String, anyTitle: String, symbol: String, options: [String],
                      selection: Binding<String?>) -> some View {
        Menu {
            Button(anyTitle) { selection.wrappedValue = nil }
            Divider()
            ForEach(options, id: \.self) { option in
                Button {
                    selection.wrappedValue = option
                } label: {
                    if selection.wrappedValue == option { Label(option, systemImage: "checkmark") } else { Text(option) }
                }
            }
        } label: {
            FilterField(title: selection.wrappedValue ?? title, symbol: symbol, isActive: selection.wrappedValue != nil)
        }
    }
}

/// One filter as an equal-width field: icon, what's chosen (or the filter's name) and a chevron for menus.
/// Active filters are tinted.
private struct FilterField: View {
    let title: String
    let symbol: String
    let isActive: Bool
    var showsChevron = true

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isActive ? Color.accentColor : Palette.tint(symbol))
            Text(title).lineLimit(1).truncationMode(.tail)
            if showsChevron {
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).opacity(0.7)
            }
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 42)
        .foregroundStyle(isActive ? Color.accentColor : .primary)
        .background(isActive ? Color.accentColor.opacity(0.16) : Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(isActive ? Color.accentColor : .clear, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// The last seven days as coffee beans, with the number of cups and their average rating.
private struct LastWeekCard: View {
    let brews: [Brew]
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let days = LastWeek.days(brews.prefix(80).map(\.date))
        let cups = days.map(\.cups).reduce(0, +)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(cups)").font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                Text(tr(cups == 1 ? "cup in 7 days" : "cups in 7 days")).font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                if let average = averageRating(since: days.first?.date) {
                    Image(systemName: "star.fill").foregroundStyle(Palette.honey)
                    Text(num1(average)).font(.headline).monospacedDigit()
                }
            }
            HStack(spacing: 0) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    column(day, index: index).frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr(cups == 1 ? "{n} cup in the last 7 days" : "{n} cups in the last 7 days", ["n": cups]))
        .onAppear { shown = true }
    }

    private func column(_ day: LastWeek.Day, index: Int) -> some View {
        let visible = shown || reduceMotion
        return VStack(spacing: 5) {
            BeanGlyph(filled: day.cups > 0)
                .frame(width: 26, height: 32)
                .overlay(alignment: .topTrailing) {
                    if day.cups > 1 {
                        Text("\(day.cups)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .background(Color.accentColor, in: Capsule())
                            .offset(x: 8, y: -4)
                    }
                }
                .scaleEffect(visible ? 1 : 0.2)
                .rotationEffect(.degrees(visible ? 0 : -80))
                .animation(.spring(response: 0.45, dampingFraction: 0.55).delay(Double(index) * 0.05), value: shown)
            Text(day.date.formatted(.dateTime.weekday(.narrow).locale(Lang.locale)))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(index == 6 ? Color.accentColor : Color.secondary)
        }
    }

    private func averageRating(since start: Date?) -> Double? {
        guard let start else { return nil }
        let scores = brews.prefix(80).filter { $0.date >= start && $0.score > 0 }.map(\.score)
        return scores.isEmpty ? nil : scores.reduce(0, +) / Double(scores.count)
    }
}

/// One brew: the bag's photo or the brewer filled to its rating, what it was, and the curve of the pour.
private struct BrewRow: View {
    let brew: Brew

    var body: some View {
        let method = brew.recipe?.method ?? .universal
        HStack(spacing: 14) {
            picture(method)
            VStack(alignment: .leading, spacing: 3) {
                Text(brew.recipeName).font(.headline).lineLimit(1)
                // The bean, then its roaster a shade lighter, so the two don't run together.
                Group {
                    if let bean = brew.bean {
                        Text(bean.name).foregroundStyle(.secondary)
                            + Text(bean.roaster.isEmpty ? "" : "  ·  \(bean.roaster)").foregroundStyle(.tertiary)
                    } else {
                        Text(tr("No beans")).foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline)
                .lineLimit(1)
                // Too narrow for everything: the time of day goes, not the grind.
                ViewThatFits(in: .horizontal) {
                    facts(withClock: true)
                    facts(withClock: false)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 6) {
                if brew.score > 0 {
                    StarsLabel(score: brew.score)
                } else if !brew.isReviewed {
                    Text(tr("Review|verb"))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.16), in: Capsule())
                }
                BrewSparkline(id: brew.id, data: brew.samplesData, tint: method.tint)
                    .frame(width: 52, height: 24)
            }
        }
        .padding(.vertical, 4)
    }

    private func facts(withClock: Bool) -> some View {
        HStack(spacing: 8) {
            if withClock { Text(brew.date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Lang.locale))) }
            HStack(spacing: 3) {
                Image(systemName: "timer").foregroundStyle(Palette.plum)
                Text(brew.totalTime.mmss)
            }
            if !brew.grindDisplay.isEmpty {
                HStack(spacing: 3) {
                    Image(systemName: "dial.medium").foregroundStyle(Palette.slate)
                    Text(brew.grindDisplay)
                }
            }
        }
    }

    @ViewBuilder
    private func picture(_ method: BrewMethod) -> some View {
        if let bean = brew.bean, bean.photo != nil {
            BeanThumbnail(photo: bean.photo, roast: bean.roastLevel, process: bean.process, size: 60)
                .overlay(alignment: .bottomTrailing) { badge(method) }
        } else {
            BrewerTile(method: method, level: brew.score > 0 ? brew.score / 5 : 0.5, size: 60)
                .overlay(alignment: .bottomTrailing) { badge(nil) }
        }
    }

    /// What stood out: got the best out of it, a taste to fix, or (on a photo) the brewer.
    @ViewBuilder
    private func badge(_ method: BrewMethod?) -> some View {
        let taste = brew.feedback.contains(.perfect) ? TasteFeedback.perfect
            : brew.feedback.sorted { $0.rawValue < $1.rawValue }.first
        if let taste {
            badgeIcon(taste.emoji, taste.tint)
        } else if let method {
            badgeIcon(method.symbol, method.tint)
        }
    }

    private func badgeIcon(_ symbol: String, _ tint: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(tint)
            .frame(width: 22, height: 22)
            .background(Color(.secondarySystemGroupedBackground), in: Circle())
            .overlay(Circle().strokeBorder(tint.opacity(0.5), lineWidth: 1))
            .offset(x: 5, y: 5)
    }
}
