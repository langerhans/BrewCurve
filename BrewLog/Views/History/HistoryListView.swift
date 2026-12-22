import SwiftUI
import SwiftData

struct HistoryListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Brew.date, order: .reverse) private var brews: [Brew]
    @State private var search = ""
    @State private var filter = JournalFilter()
    @State private var showImport = false
    @AppStorage("journal.view") private var view = "journal"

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
        NavigationStack {
            Group {
                if view == "stats" && !brews.isEmpty {
                    StatsView()
                } else if brews.isEmpty {
                    ContentUnavailableView {
                        Label("No coffee here yet", systemImage: "cup.and.saucer")
                    } description: {
                        Text("Time for the first one. Every brew you finish is saved here with its pour curve, rating and suggestions.")
                    } actions: {
                        Button("Import from Beanconqueror") { showImport = true }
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
                                Label("No matching brews", systemImage: "line.3.horizontal.decrease.circle")
                            } actions: {
                                Button("Show all") {
                                    filter = JournalFilter()
                                    search = ""
                                }
                            }
                            .listRowBackground(Color.clear)
                        }
                        ForEach(filtered) { brew in
                            NavigationLink {
                                BrewDetailView(brew: brew)
                            } label: {
                                BrewRow(brew: brew)
                            }
                        }
                        .onDelete(perform: delete)
                    }
                    .searchable(text: $search, prompt: "Recipe, bean, roaster, notes")
                }
            }
            .navigationTitle("Journal")
            .toolbar {
                if !brews.isEmpty {
                    ToolbarItem(placement: .principal) {
                        CapsuleSwitch(options: [CapsuleOption(value: "journal", title: "Journal", symbol: "list.bullet"),
                                                CapsuleOption(value: "stats", title: "Stats", symbol: "chart.bar.fill")],
                                      selection: $view)
                            .accessibilityIdentifier("journal.view")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { showImport = true } label: {
                            Label("Import Beanconqueror backup…", systemImage: "square.and.arrow.down")
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("More")
                }
            }
            .fileImport(isPresented: $showImport)
        }
    }

    private func delete(at offsets: IndexSet) {
        let shown = filtered
        for index in offsets { context.delete(shown[index]) }
        try? context.save()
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
            Picker("Brews", selection: $filter.kind) {
                ForEach(JournalFilter.Kind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("journal.filter.kind")
            HStack(spacing: 8) {
                if !beans.isEmpty {
                    beanMenu.accessibilityIdentifier("journal.filter.bean")
                }
                if recipes.count > 1 {
                    menu(title: "Recipe", symbol: "book.closed", options: recipes, selection: $filter.recipe)
                }
                Button {
                    filter.toReview.toggle()
                    Haptics.tap()
                } label: {
                    FilterField(title: "To review", symbol: filter.toReview ? "star.fill" : "star",
                                isActive: filter.toReview, showsChevron: false)
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    /// The beans grouped under their roaster; the chip shows just the bean's name.
    private var beanMenu: some View {
        let groups = JournalFilter.beansByRoaster(beans)
        let chosen = beans.first { $0.display == filter.bean }
        return Menu {
            Button("Any bean") { filter.bean = nil }
            ForEach(groups, id: \.roaster) { group in
                Section(group.roaster.isEmpty ? "No roaster" : group.roaster) {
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
            FilterField(title: chosen?.name ?? "Bean", symbol: "leaf", isActive: filter.bean != nil)
        }
    }

    private func menu(title: String, symbol: String, options: [String], selection: Binding<String?>) -> some View {
        Menu {
            Button("Any \(title.lowercased())") { selection.wrappedValue = nil }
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
            Image(systemName: symbol).font(.caption.weight(.semibold))
            Text(title).lineLimit(1).truncationMode(.tail)
            if showsChevron {
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).opacity(0.7)
            }
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 36)
        .foregroundStyle(isActive ? Color.accentColor : .primary)
        .background(isActive ? Color.accentColor.opacity(0.16) : Color(.tertiarySystemFill),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(isActive ? Color.accentColor : .clear, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct BrewRow: View {
    let brew: Brew

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tint.opacity(0.15))
                    .frame(width: 46, height: 46)
                Image(systemName: icon).foregroundStyle(tint)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(brew.recipeName).font(.headline)
                // The bean, then its roaster a shade lighter, so the two don't run together.
                Group {
                    if let bean = brew.bean {
                        Text(bean.name).foregroundStyle(.secondary)
                            + Text(bean.roaster.isEmpty ? "" : "  ·  \(bean.roaster)").foregroundStyle(.tertiary)
                    } else {
                        Text("No beans").foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline)
                .lineLimit(1)
                HStack(spacing: 8) {
                    Text(brew.date.formatted(.relative(presentation: .named)))
                    Text("·")
                    Text(brew.totalTime.mmss)
                    if !brew.grindDisplay.isEmpty {
                        Text("·")
                        Text(brew.grindDisplay)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                if brew.score > 0 { StarsLabel(score: brew.score) }
                if !brew.isReviewed {
                    Text("Review").font(.caption2.weight(.bold)).foregroundStyle(Color.accentColor)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var icon: String {
        if brew.feedback.contains(.perfect) { return "checkmark.seal.fill" }
        if let first = brew.feedback.sorted(by: { $0.rawValue < $1.rawValue }).first { return first.emoji }
        return "cup.and.saucer.fill"
    }

    private var tint: Color {
        if brew.feedback.contains(.perfect) { return .green }
        if !brew.feedback.isEmpty { return .orange }
        return .accentColor
    }
}
