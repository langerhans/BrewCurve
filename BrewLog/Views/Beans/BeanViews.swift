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
                    List {
                        let active = beans.filter { !$0.isArchived }
                        let archived = beans.filter(\.isArchived)
                        if !active.isEmpty {
                            Section("On the shelf") {
                                ForEach(active) { bean in
                                    NavigationLink { BeanEditorView(bean: bean) } label: { BeanRow(bean: bean) }
                                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                            Button { finish(bean) } label: { Label("Finished", systemImage: "checkmark.circle") }
                                                .tint(.green)
                                        }
                                }
                                .onDelete { delete(active, $0) }
                            }
                        }
                        if !archived.isEmpty {
                            Section("Finished") {
                                ForEach(archived) { bean in
                                    NavigationLink { BeanEditorView(bean: bean) } label: { BeanRow(bean: bean) }
                                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                            Button { restore(bean) } label: { Label("Restore", systemImage: "arrow.uturn.backward.circle") }
                                                .tint(.accentColor)
                                        }
                                }
                                .onDelete { delete(archived, $0) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Beans")
            .overlay(alignment: .bottom) { undoBanner }
            .animation(.spring(duration: 0.3), value: undo?.bean.id)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        withAnimation { asTiles.toggle() }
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

    /// Two columns of small tiles, so more beans fit on the screen. Long press: Finished / Restore, Delete.
    private var tiles: some View {
        ScrollView {
            let active = beans.filter { !$0.isArchived }
            let archived = beans.filter(\.isArchived)
            LazyVStack(alignment: .leading, spacing: 10) {
                if !active.isEmpty { tileSection("On the shelf", active) }
                if !archived.isEmpty { tileSection("Finished", archived) }
            }
            .padding(.horizontal)
            .padding(.bottom, 100)
        }
        .background(Color(.systemGroupedBackground))
    }

    @ViewBuilder
    private func tileSection(_ title: String, _ list: [Bean]) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.top, 8)
            .padding(.leading, 4)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(list) { bean in
                NavigationLink { BeanEditorView(bean: bean) } label: { BeanTile(bean: bean) }
                    .buttonStyle(.plain)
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
        bean.remaining = 0
        bean.isArchived = true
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

/// A bean as a small tile: photo and roast, name, roaster, age and what's left (finished: its average rating).
private struct BeanTile: View {
    let bean: Bean

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                BeanThumbnail(photo: bean.photo, roast: bean.roastLevel, size: 44)
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(bean.roastLevel.displayName)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    BeanVerdictIcons(bean: bean)
                }
            }
            Text(bean.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
            Text(bean.roaster.isEmpty ? bean.origin : bean.roaster)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if bean.isArchived {
                BeanRatingLine(bean: bean)
            } else {
                HStack(spacing: 8) {
                    if let days = bean.daysOffRoast {
                        Text("\(days) d").foregroundStyle(days < 4 || days > 45 ? Color.orange : Color.secondary)
                    }
                    Text(bean.remaining.grams + " left")
                    Spacer(minLength: 0)
                }
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                ProgressView(value: bean.bagWeight > 0 ? min(max(bean.remaining / bean.bagWeight, 0), 1) : 0)
                    .tint(.green)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct BeanRow: View {
    let bean: Bean

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BeanThumbnail(photo: bean.photo, roast: bean.roastLevel, size: 48, zoomable: true)
            details
        }
        .padding(.vertical, 4)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(bean.name).font(.headline)
                BeanVerdictIcons(bean: bean)
                Spacer()
                Text(bean.roastLevel.displayName).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            if !bean.roaster.isEmpty || !bean.origin.isEmpty {
                Text([bean.roaster, bean.origin].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if bean.isArchived {
                BeanRatingLine(bean: bean)
            } else {
                HStack(spacing: 10) {
                    if let days = bean.daysOffRoast {
                        Label("\(days) days", systemImage: "calendar")
                            .foregroundStyle(days < 4 || days > 45 ? Color.orange : Color.secondary)
                    }
                    Label(bean.remaining.grams + " left", systemImage: "bag")
                    Label("\(bean.brews?.count ?? 0) brews", systemImage: "cup.and.saucer")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if bean.bagWeight > 0 && !bean.isArchived {
                ProgressView(value: min(max(bean.remaining / bean.bagWeight, 0), 1)).tint(.green)
            }
        }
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
            BeanPhotoSection(photo: $photo, roast: roastLevel, onScan: apply)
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
            if bean == nil {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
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
