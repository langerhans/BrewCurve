import SwiftUI
import SwiftData

struct BeanListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Bean.createdAt, order: .reverse) private var beans: [Bean]
    @State private var showNew = false
    /// The bean just marked finished by a swipe, with what it had left, for the Undo banner.
    @State private var undo: (bean: Bean, remaining: Double)?
    @State private var undoTask: Task<Void, Never>?
    @AppStorage(SettingsKey.beansAsTiles) private var asTiles = true
    @AppStorage(SettingsKey.finishedBeansFolded) private var finishedFolded = false
    @Namespace private var cards

    var body: some View {
        NavigationStack {
            Group {
                if beans.isEmpty {
                    ContentUnavailableView {
                        Label("The shelf is empty", systemImage: "leaf")
                    } description: {
                        Text("Add the coffees you're brewing to track freshness, remaining weight and the best grind for each.")
                    } actions: {
                        Button("Add beans") { showNew = true }.buttonStyle(.borderedProminent)
                    }
                } else if asTiles {
                    tiles
                } else {
                    list
                }
            }
            .navigationTitle("Beans")
            .overlay(alignment: .bottom) { undoBanner }
            .animation(.spring(response: 0.4, dampingFraction: 0.75), value: undo?.bean.id)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { asTiles.toggle() }
                    } label: {
                        Image(systemName: asTiles ? "list.bullet" : "square.grid.2x2")
                    }
                    .accessibilityLabel(asTiles ? "Show as list" : "Show as tiles")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNew = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showNew) {
                NavigationStack { BeanEditorView(bean: nil) }
            }
        }
    }

    private var list: some View {
        List {
            let active = beans.filter { !$0.isArchived }
            let archived = beans.filter(\.isArchived)
            if !active.isEmpty {
                Section {
                    ForEach(active) { bean in
                        link(bean) { BeanRow(bean: bean) }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button { finish(bean) } label: { Label("Finished", systemImage: "checkmark.circle") }
                                    .tint(.green)
                            }
                    }
                    .onDelete { delete(active, $0) }
                } header: {
                    ShelfHeader(title: "On the shelf", count: active.count).textCase(nil)
                }
            }
            if !archived.isEmpty {
                Section {
                    if !finishedFolded {
                        ForEach(archived) { bean in
                            link(bean) { BeanRow(bean: bean) }
                                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                    Button { restore(bean) } label: { Label("Restore", systemImage: "arrow.uturn.backward.circle") }
                                        .tint(.accentColor)
                                }
                        }
                        .onDelete { delete(archived, $0) }
                    }
                } header: {
                    finishedHeader(archived.count).textCase(nil)
                }
            }
        }
    }

    private func link(_ bean: Bean, @ViewBuilder label: () -> some View) -> some View {
        NavigationLink {
            BeanDetailView(bean: bean).zoomTarget(bean.id, in: cards)
        } label: {
            label().zoomSource(bean.id, in: cards)
        }
    }

    /// Two columns of tiles with the bag's photo on top. Long press: Finished / Restore, Delete.
    private var tiles: some View {
        ScrollView {
            let active = beans.filter { !$0.isArchived }
            let archived = beans.filter(\.isArchived)
            VStack(alignment: .leading, spacing: 12) {
                if !active.isEmpty {
                    ShelfHeader(title: "On the shelf", count: active.count).padding(.top, 8)
                    grid(active)
                }
                if !archived.isEmpty {
                    finishedHeader(archived.count).padding(.top, 14)
                    if !finishedFolded {
                        grid(archived).transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 100)
        }
        .background(Color(.systemGroupedBackground))
    }

    /// Tap to fold the finished beans away (remembered).
    private func finishedHeader(_ count: Int) -> some View {
        Button {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { finishedFolded.toggle() }
            Haptics.tap()
        } label: {
            ShelfHeader(title: "Finished", count: count, folded: finishedFolded)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityValue(finishedFolded ? "Collapsed" : "Expanded")
        .accessibilityIdentifier("beans.finished")
    }

    private func grid(_ list: [Bean]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(Array(list.enumerated()), id: \.element.id) { index, bean in
                link(bean) { BeanTile(bean: bean) }
                    .buttonStyle(PressableButtonStyle())
                    .contextMenu {
                        if bean.isArchived {
                            Button("Restore", systemImage: "arrow.uturn.backward.circle") { restore(bean) }
                        } else {
                            Button("Finished", systemImage: "checkmark.circle") { finish(bean) }
                        }
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            context.delete(bean)
                            try? context.save()
                        }
                    }
                    .riseIn(index)
            }
        }
    }

    /// "Blackberry Dust finished · Undo" for a few seconds after a swipe.
    @ViewBuilder
    private var undoBanner: some View {
        if let undo {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("\(undo.bean.name) finished").font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 8)
                Button("Undo") { undoFinish() }
                    .font(.subheadline.weight(.bold))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: Capsule())
            .padding(.horizontal)
            .padding(.bottom, 90)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// Swipe right: the bag is empty. Remaining goes to 0 and the bean moves to Finished; Undo puts both back.
    private func finish(_ bean: Bean) {
        undo = (bean, bean.remaining)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) {
            bean.remaining = 0
            bean.isArchived = true
        }
        try? context.save()
        Haptics.tap()
        undoTask?.cancel()
        undoTask = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { undo = nil }
        }
    }

    private func undoFinish() {
        guard let undo else { return }
        undo.bean.remaining = undo.remaining
        undo.bean.isArchived = false
        try? context.save()
        undoTask?.cancel()
        self.undo = nil
    }

    private func restore(_ bean: Bean) {
        bean.isArchived = false
        try? context.save()
        Haptics.tap()
    }

    private func delete(_ list: [Bean], _ offsets: IndexSet) {
        for index in offsets { context.delete(list[index]) }
        try? context.save()
    }
}

/// A finished bean: the average rating of its rated brews instead of age and what's left.
private struct BeanRatingLine: View {
    let bean: Bean

    var body: some View {
        let ratings = (bean.brews ?? []).map(\.score).filter { $0 > 0 }
        let count = bean.brews?.count ?? 0
        HStack(spacing: 6) {
            if ratings.isEmpty {
                Text("Not rated")
            } else {
                let average = ratings.reduce(0, +) / Double(ratings.count)
                StarsLabel(score: StarScore.snapped(average))
                Text(String(format: "%.1f", average)).fontWeight(.semibold).foregroundStyle(.primary)
            }
            Text("· \(count) \(count == 1 ? "brew" : "brews")")
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .lineLimit(1)
    }
}

/// "On the shelf · 4"; with `folded` it carries a chevron and opens and closes its beans.
private struct ShelfHeader: View {
    let title: String
    let count: Int
    var folded: Bool?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: folded == nil ? "leaf.fill" : "checkmark.circle.fill")
                .foregroundStyle(folded == nil ? Palette.leaf : Palette.slate)
            Text(title).foregroundStyle(Color.primary)
            Text("\(count)").foregroundStyle(.secondary).monospacedDigit()
            Spacer()
            if let folded {
                Image(systemName: "chevron.down")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(folded ? -90 : 0))
            }
        }
        .font(.headline)
        .frame(minHeight: 36)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
    }
}

/// How much of the bag is left: green, then honey, then coral when it runs out.
struct RemainingBar: View {
    let remaining: Double
    let bag: Double

    var body: some View {
        let share = bag > 0 ? min(max(remaining / bag, 0), 1) : 0
        let color = share > 0.4 ? Palette.leaf : (share > 0.15 ? Palette.honey : Palette.coral)
        Capsule()
            .fill(Color(.tertiarySystemFill))
            .overlay {
                GeometryReader { geo in
                    Capsule().fill(color.gradient).frame(width: share > 0 ? max(geo.size.width * share, 7) : 0)
                }
            }
            .frame(height: 7)
            .animation(.spring(response: 0.6, dampingFraction: 0.75), value: share)
            .accessibilityHidden(true)
    }
}

/// The bag's photo over the full width, or the drawn bag.
private struct BeanPicture: View {
    let bean: Bean

    var body: some View {
        // The color takes the size, so a tall photo can't push the tile apart.
        Color.clear
            .overlay {
                if let photo = bean.photo, let image = BeanPhotoCache.image(for: photo) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    BeanBagArt(roast: bean.roastLevel, process: bean.process)
                }
            }
            .clipped()
    }
}

/// A bean as a tile: the bag large, then name, roaster and what's left (finished: its average rating).
private struct BeanTile: View {
    let bean: Bean

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BeanPicture(bean: bean)
                .frame(height: 128)
                .saturation(bean.isArchived ? 0.6 : 1)
                .overlay(alignment: .topTrailing) { verdict }
                .overlay(alignment: .bottomLeading) { age }
            VStack(alignment: .leading, spacing: 5) {
                Text(bean.name)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                Text(bean.roaster.isEmpty ? bean.origin : bean.roaster)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if bean.isArchived {
                    BeanRatingLine(bean: bean)
                } else {
                    HStack {
                        Text(bean.remaining.grams + " left").foregroundStyle(.primary)
                        Spacer(minLength: 4)
                        Text(bean.roastLevel.displayName).foregroundStyle(.secondary)
                    }
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    RemainingBar(remaining: bean.remaining, bag: bean.bagWeight)
                }
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder private var verdict: some View {
        if bean.verdict == .standout || (bean.buyAgain != nil && bean.buyAgain != .maybe) {
            BeanVerdictIcons(bean: bean)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
                .padding(8)
        }
    }

    @ViewBuilder private var age: some View {
        if !bean.isArchived, let days = bean.daysOffRoast {
            Text("\(days) d")
                .font(.caption2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(days < 4 || days > 45 ? Color.orange : Color.primary)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.regularMaterial, in: Capsule())
                .padding(8)
                .accessibilityLabel("\(days) days off roast")
        }
    }
}

private struct BeanRow: View {
    let bean: Bean

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            BeanThumbnail(photo: bean.photo, roast: bean.roastLevel, process: bean.process, size: 78)
            details
        }
        .padding(.vertical, 4)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top) {
                Text(bean.name).font(.headline).lineLimit(2)
                Spacer(minLength: 4)
                BeanVerdictIcons(bean: bean)
            }
            if !bean.roaster.isEmpty || !bean.origin.isEmpty {
                Text([bean.roaster, bean.origin].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            if bean.isArchived {
                BeanRatingLine(bean: bean)
            } else {
                HStack(spacing: 10) {
                    if let days = bean.daysOffRoast {
                        fact("\(days) d", "calendar").foregroundStyle(days < 4 || days > 45 ? Color.orange : Color.secondary)
                    }
                    fact(bean.remaining.grams + " left", "bag")
                    fact("\(bean.brews?.count ?? 0)", "cup.and.saucer")
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                if bean.bagWeight > 0 { RemainingBar(remaining: bean.remaining, bag: bean.bagWeight) }
            }
        }
    }

    private func fact(_ text: String, _ symbol: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(Palette.tint(symbol))
            Text(text).monospacedDigit()
        }
    }
}

/// A coffee's page: the bag large (tap for full screen), its facts, your verdict and its brews. Edit opens the form.
struct BeanDetailView: View {
    @Bindable var bean: Bean

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(BrewSetup.self) private var setup
    @Environment(\.espressoSetup) private var espressoSetup
    @Environment(AppRouter.self) private var router
    @AppStorage(SettingsKey.brewMode) private var brewMode = BrewMode.filter.rawValue
    @State private var showEditor = false
    @State private var showPhoto = false

    private var brews: [Brew] { (bean.brews ?? []).sorted { $0.date > $1.date } }

    var body: some View {
        // Deleted while open (iCloud, another tab): nothing of it may be read any more.
        if bean.isDeleted || bean.modelContext == nil {
            Color(.systemGroupedBackground).ignoresSafeArea().onAppear { dismiss() }
        } else {
            page
        }
    }

    private var page: some View {
        let brews = brews
        return ScrollView {
            VStack(spacing: 18) {
                picture
                titleCard.riseIn(1)
                section("Your verdict", "heart.fill") {
                    BeanVerdictChips(verdict: $bean.verdict, buyAgain: $bean.buyAgain)
                }
                .riseIn(2)
                if !bean.tastingNotes.isEmpty || !bean.notes.isEmpty { notes.riseIn(3) }
                if !brews.isEmpty { brewLog(brews).riseIn(4) }
                if !bean.isArchived { brewButton }
            }
            .padding(.horizontal)
            .padding(.bottom, 30)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(bean.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { showEditor = true }.accessibilityIdentifier("bean.edit")
            }
        }
        .onDisappear { try? context.save() }
        .sheet(isPresented: $showEditor) {
            NavigationStack { BeanEditorView(bean: bean) }.appTint()
        }
        .fullScreenCover(isPresented: $showPhoto) {
            if let photo = bean.photo, let image = BeanPhotoCache.image(for: photo) {
                BeanPhotoViewer(image: image) { showPhoto = false }
            }
        }
    }

    private var picture: some View {
        BeanPicture(bean: bean)
            .frame(height: bean.photo == nil ? 200 : 320)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .onTapGesture { if bean.photo != nil { showPhoto = true } }
            .accessibilityElement()
            .accessibilityLabel(bean.photo == nil ? "No photo" : "Bean photo")
            .accessibilityAddTraits(bean.photo == nil ? [] : .isButton)
    }

    private var titleCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(bean.name).font(.title2.bold())
                    let place = [bean.roaster, bean.origin, bean.varietal].filter { !$0.isEmpty }.joined(separator: " · ")
                    if !place.isEmpty { Text(place).font(.subheadline).foregroundStyle(.secondary) }
                }
                FlowLayout(spacing: 8) {
                    tag(bean.roastLevel.displayName, "flame.fill", Palette.coral)
                    tag(bean.process.displayName, "drop.fill", bean.process.tint)
                    if let days = bean.daysOffRoast { tag("\(days) days off roast", "calendar", Palette.plum) }
                }
                if !bean.isArchived {
                    VStack(spacing: 7) {
                        HStack {
                            Text(bean.remaining.grams + " left").font(.headline)
                            Spacer()
                            Text("of " + bean.bagWeight.grams).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .monospacedDigit()
                        RemainingBar(remaining: bean.remaining, bag: bean.bagWeight)
                    }
                }
                BeanRatingLine(bean: bean)
            }
        }
    }

    private var notes: some View {
        section("Notes", "square.and.pencil") {
            VStack(alignment: .leading, spacing: 8) {
                if !bean.tastingNotes.isEmpty { Text(bean.tastingNotes).font(.subheadline.weight(.medium)) }
                if !bean.notes.isEmpty { Text(bean.notes).font(.subheadline).foregroundStyle(.secondary) }
            }
        }
    }

    private func brewLog(_ brews: [Brew]) -> some View {
        section("Grind log", "gearshape.2.fill") {
            VStack(spacing: 14) {
                ForEach(brews.prefix(20)) { brew in
                    let method = brew.recipe?.method ?? .universal
                    HStack(spacing: 12) {
                        BrewerTile(method: method, level: brew.score > 0 ? brew.score / 5 : 0.5, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(brew.recipeName).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(brew.date.formatted(date: .abbreviated, time: .omitted) + " · " + brew.totalTime.mmss)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 6)
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(brew.grindDisplay.isEmpty ? "–" : brew.grindDisplay)
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                            if brew.score > 0 { StarsLabel(score: brew.score) }
                        }
                    }
                }
            }
        }
    }

    /// Picks these beans on the Brew tab, in the mode they were last brewed in.
    private var brewButton: some View {
        Button {
            if let last = brews.first { brewMode = (last.isEspresso ? BrewMode.espresso : .filter).rawValue }
            setup.beanID = bean.id
            espressoSetup.beanID = bean.id
            Haptics.tap()
            router.tab = .brew
        } label: {
            Label("Brew these beans", systemImage: "drop.fill")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .foregroundStyle(.white)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityIdentifier("bean.brew")
    }

    private func section(_ title: String, _ symbol: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: title, symbol: symbol)
            Card { content() }
        }
    }

    private func tag(_ text: String, _ symbol: String, _ tint: Color) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(tint.opacity(0.17), in: Capsule())
            .foregroundStyle(tint)
    }
}

/// Create or edit a bean. Edits go to a draft and are only written on Save.
struct BeanEditorView: View {
    let bean: Bean?
    var onCreate: ((Bean) -> Void)?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var roaster = ""
    @State private var origin = ""
    @State private var varietal = ""
    @State private var process: ProcessMethod = .washed
    @State private var roastLevel: RoastLevel = .light
    @State private var hasRoastDate = true
    @State private var roastDate = Date()
    @State private var tastingNotes = ""
    @State private var notes = ""
    @State private var bagWeight: Double = 250
    @State private var remaining: Double = 250
    @State private var isArchived = false
    @State private var verdict: BeanVerdict?
    @State private var buyAgain: BuyAgain?
    @State private var photo: Data?
    @State private var showAdvice = false
    @State private var loaded = false
    @FocusState private var roasterFocused: Bool
    @Query private var allBeans: [Bean]

    /// The roasters of all beans so far, for the dropdown and the suggestions while typing.
    private var knownRoasters: [String] { RoasterSuggestions.all(allBeans.map(\.roaster)) }

    init(bean: Bean?, onCreate: ((Bean) -> Void)? = nil) {
        self.bean = bean
        self.onCreate = onCreate
    }

    var body: some View {
        Form {
            BeanPhotoSection(photo: $photo, roast: roastLevel, process: process, onScan: apply)
            if bean != nil && Features.askAI {
                Section {
                    Button { showAdvice = true } label: {
                        Label("Ask Claude how to brew it", systemImage: "sparkles")
                    }
                    .accessibilityIdentifier("bean.askClaude")
                } footer: {
                    Text("Best recipe, ratio and grind for your gear, from your brews and what others say about this coffee. Needs your API key in Settings → AI.")
                }
            }
            Section("Coffee") {
                TextField("Name (e.g. Ethiopia Guji)", text: $name)
                HStack {
                    TextField("Roaster", text: $roaster)
                        .focused($roasterFocused)
                        .accessibilityIdentifier("bean.roaster")
                    if !knownRoasters.isEmpty {
                        Menu {
                            ForEach(knownRoasters, id: \.self) { name in
                                Button(name) { roaster = name; roasterFocused = false }
                            }
                        } label: {
                            Image(systemName: "chevron.down.circle")
                        }
                        .accessibilityLabel("Roasters")
                    }
                }
                if roasterFocused {
                    ForEach(RoasterSuggestions.matching(knownRoasters, query: roaster), id: \.self) { name in
                        Button {
                            roaster = name
                            roasterFocused = false
                        } label: {
                            Label(name, systemImage: "arrow.up.left")
                        }
                        .font(.subheadline)
                    }
                }
                TextField("Origin", text: $origin)
                TextField("Varietal", text: $varietal)
                Picker("Process", selection: $process) {
                    ForEach(ProcessMethod.allCases) { Text($0.displayName).tag($0) }
                }
            }
            Section {
                Picker("Roast level", selection: $roastLevel) {
                    ForEach(RoastLevel.allCases) { Text($0.displayName).tag($0) }
                }
                Toggle("Roast date known", isOn: $hasRoastDate)
                if hasRoastDate {
                    DatePicker("Roasted on", selection: $roastDate, in: ...Date(), displayedComponents: .date)
                }
            } header: {
                Text("Roast")
            } footer: {
                Text("Roast level and age are used in the analysis. Light roasts need hotter water, very fresh beans extract unevenly, and old beans taste flat.")
            }
            Section("Bag") {
                gramsRow("Bag weight", value: $bagWeight)
                gramsRow("Remaining", value: $remaining)
                Toggle("Finished / archived", isOn: $isArchived)
            }
            if bean != nil {
                Section("Your verdict") {
                    BeanVerdictChips(verdict: $verdict, buyAgain: $buyAgain).padding(.vertical, 4)
                }
            }
            Section("Notes") {
                TextField("Tasting notes from the roaster", text: $tastingNotes, axis: .vertical).lineLimit(1...4)
                TextField("Your notes", text: $notes, axis: .vertical).lineLimit(2...6)
            }
            if let bean, let brews = bean.brews, !brews.isEmpty {
                Section {
                    ForEach(brews.sorted { $0.date > $1.date }) { brew in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(brew.recipeName).font(.subheadline.weight(.semibold))
                                Text(brew.date.formatted(date: .abbreviated, time: .omitted) + " · " + brew.totalTime.mmss)
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(brew.grindDisplay.isEmpty ? "–" : brew.grindDisplay).font(.subheadline.monospacedDigit())
                                if brew.score > 0 { StarsLabel(score: brew.score) }
                            }
                        }
                    }
                } header: {
                    Text("Grind log")
                } footer: {
                    Text("Your brews of this bean, so you can see which grind worked best.")
                }
            }
        }
        .navigationTitle(bean == nil ? "New beans" : "Edit beans")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            if bean != nil {
                // One tap when the bag is empty: remaining 0, archived, saved. On a finished bean it brings it back.
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        if isArchived {
                            isArchived = false
                        } else {
                            remaining = 0
                            isArchived = true
                        }
                        Haptics.tap()
                        save()
                    } label: {
                        Image(systemName: isArchived ? "arrow.uturn.backward.circle" : "checkmark.circle")
                    }
                    .accessibilityLabel(isArchived ? "Restore beans" : "Finished: bag empty, archive")
                    .disabled(name.sanitized(maxLength: InputLimits.maxNameLength).isEmpty)
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .fontWeight(.semibold)
                    .disabled(name.sanitized(maxLength: InputLimits.maxNameLength).isEmpty)
            }
        }
        .onAppear(perform: load)
        .sheet(isPresented: $showAdvice) {
            if let bean { NavigationStack { BeanAdviceView(bean: bean) } }
        }
    }

    private func gramsRow(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField(title, value: value, format: .number.precision(.fractionLength(0)))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 80)
            Text("g").foregroundStyle(.secondary)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let bean else { return }
        name = bean.name
        roaster = bean.roaster
        origin = bean.origin
        varietal = bean.varietal
        process = bean.process
        roastLevel = bean.roastLevel
        hasRoastDate = bean.roastDate != nil
        roastDate = bean.roastDate ?? Date()
        tastingNotes = bean.tastingNotes
        notes = bean.notes
        bagWeight = bean.bagWeight
        remaining = bean.remaining
        isArchived = bean.isArchived
        verdict = bean.verdict
        buyAgain = bean.buyAgain
        photo = bean.photo
    }

    /// Fills in what the label scan found. Typed text is kept, the pickers take the label's value.
    private func apply(_ scan: LabelParser.Result) {
        func fill(_ field: inout String, _ value: String?) {
            if field.trimmingCharacters(in: .whitespaces).isEmpty, let value { field = value }
        }
        fill(&name, scan.name)
        fill(&roaster, scan.roaster)
        fill(&origin, scan.origin)
        fill(&varietal, scan.varietal)
        fill(&tastingNotes, scan.tastingNotes)
        if let process = scan.process { self.process = process }
        if let roast = scan.roastLevel { roastLevel = roast }
        if let date = scan.roastDate {
            hasRoastDate = true
            roastDate = date
        }
        if let weight = scan.bagWeight, bean == nil {
            bagWeight = weight
            remaining = weight
        }
    }

    private func save() {
        let target = bean ?? Bean()
        target.name = name.sanitized(maxLength: InputLimits.maxNameLength)
        target.roaster = roaster.sanitized(maxLength: InputLimits.maxNameLength)
        target.origin = origin.sanitized(maxLength: InputLimits.maxNameLength)
        target.varietal = varietal.sanitized(maxLength: InputLimits.maxNameLength)
        target.process = process
        target.roastLevel = roastLevel
        target.roastDate = hasRoastDate ? min(roastDate, Date()) : nil
        target.tastingNotes = tastingNotes.sanitized(maxLength: InputLimits.maxLongText)
        target.notes = notes.sanitized(maxLength: InputLimits.maxLongText)
        target.bagWeight = bagWeight.clamped(0, InputLimits.maxBagWeight)
        target.remaining = remaining.clamped(0, InputLimits.maxBagWeight)
        target.isArchived = isArchived
        target.verdict = verdict
        target.buyAgain = buyAgain
        if target.photo != photo { target.photo = photo }
        if bean == nil {
            context.insert(target)
            onCreate?(target)
        }
        try? context.save()
        dismiss()
    }
}
