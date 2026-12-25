import SwiftUI
import SwiftData

// MARK: - List

struct RecipeListView: View {
    @Query(sort: \SavedRecipe.createdAt, order: .reverse) private var saved: [SavedRecipe]
    @State private var newRecipe: Recipe?
    @State private var showImport = false
    @AppStorage(SettingsKey.recipeFilter) private var filterRaw = ""
    @Namespace private var cards

    var body: some View {
        NavigationStack {
            List {
                let custom = saved.compactMap(\.recipe)
                Section {
                    MethodFilterBar(recipes: custom + RecipeLibrary.presets, selection: methodBinding($filterRaw))
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                ForEach(RecipeFilter.sections(custom: custom, presets: RecipeLibrary.presets,
                                              method: BrewMethod(rawValue: filterRaw)), id: \.title) { section in
                    Section {
                        ForEach(section.recipes) { recipe in
                            NavigationLink {
                                RecipeDetailView(recipe: recipe).zoomTarget(recipe.id, in: cards)
                            } label: {
                                RecipeRow(recipe: recipe).zoomSource(recipe.id, in: cards)
                            }
                        }
                    } header: {
                        RecipeSectionHeader(title: section.title, count: section.recipes.count)
                    }
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: filterRaw)
            .seasonTitle(tr("Recipes"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { newRecipe = RecipeLibrary.blankRecipe() } label: {
                            Label(tr("New recipe"), systemImage: "square.and.pencil")
                        }
                        Button { showImport = true } label: {
                            Label(tr("Import from file…"), systemImage: "square.and.arrow.down")
                        }
                        let custom = saved.compactMap(\.recipe)
                        if !custom.isEmpty {
                            ShareLink(item: RecipeExport(recipes: custom),
                                      preview: SharePreview(tr("My BrewCurve recipes"))) {
                                Label(tr("Share my recipes"), systemImage: "square.and.arrow.up")
                            }
                        }
                    } label: { Image(systemName: "plus") }
                    .accessibilityLabel(tr("Add recipe"))
                }
            }
            .sheet(item: $newRecipe) { recipe in
                NavigationStack { RecipeEditorView(recipe: recipe, isNew: true) }
            }
            .fileImport(isPresented: $showImport)
        }
    }
}

struct RecipeRow: View {
    let recipe: Recipe

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            BrewerTile(method: recipe.method, size: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text(recipe.name).font(.headline).lineLimit(2)
                if !recipe.author.isEmpty { Text(recipe.author).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                if !recipe.tasteNotes.isEmpty {
                    Text(recipe.shownTasteNotes).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                HStack(spacing: 10) {
                    fact(recipe.dose.grams, "circle.grid.3x3.fill")
                    fact(recipe.water.grams, "drop.fill")
                    fact("\(Int(recipe.temperature))°", "thermometer.medium")
                    fact(recipe.targetTime.mmss, "timer")
                }
                .padding(.top, 3)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func fact(_ text: String, _ symbol: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).foregroundStyle(Palette.tint(symbol))
            Text(text).monospacedDigit()
        }
        .font(.caption.weight(.medium))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// "V60 · 6" with the brewer's color.
private struct RecipeSectionHeader: View {
    let title: String
    let count: Int

    var body: some View {
        let method = BrewMethod.allCases.first { $0.displayName == title }
        HStack(spacing: 6) {
            Image(systemName: method?.symbol ?? "heart.fill").foregroundStyle(method?.tint ?? Palette.rose)
            Text(title).foregroundStyle(Color.primary)
            Spacer()
            Text("\(count)").foregroundStyle(.secondary).monospacedDigit()
        }
        .font(.headline)
        .textCase(nil)
    }
}

// MARK: - Picker (from the Brew tab)

struct RecipePickerView: View {
    /// Espresso mode lists only espresso recipes, Filter only the others.
    var espresso = false
    @Environment(BrewSetup.self) private var setup
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SavedRecipe.createdAt, order: .reverse) private var saved: [SavedRecipe]
    @Query(sort: \Equipment.name) private var equipment: [Equipment]
    @AppStorage(SettingsKey.recipeFilter) private var filterRaw = ""
    @State private var appeared = false
    @Environment(MachineManager.self) private var machine
    @Environment(\.modelContext) private var context
    /// Espresso with a GaggiMate: a BrewCurve recipe was chosen, ask whether to send it to the machine.
    @State private var deletingProfile: MachineProfileSummary?
    @State private var detailRecipe: Recipe?

    /// Espresso on a machine with profiles: they come first and are used as they are.
    private var showsMachineProfiles: Bool { espresso && machine.canChooseProfile }

    /// The type of the brewer selected on the Brew tab.
    private var brewerMethod: BrewMethod? {
        equipment.first { $0.id == setup.brewerID && $0.type == .brewer }?.method
    }

    var body: some View {
        List {
            let custom = saved.compactMap(\.recipe).filter { $0.method.isEspresso == espresso }
            let presets = RecipeLibrary.presets.filter { $0.method.isEspresso == espresso }
            // A filter left on a method of the other mode shows everything of this mode.
            let method = BrewMethod(rawValue: filterRaw).flatMap { $0.isEspresso == espresso ? $0 : nil }
            if !espresso {
                Section {
                    MethodFilterBar(recipes: custom + presets, selection: methodBinding($filterRaw),
                                    brewerMethod: brewerMethod)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
            if showsMachineProfiles {
                Section {
                    if machine.profiles.isEmpty {
                        if machine.profilesLoading {
                            HStack { Spacer(); ProgressView(); Spacer() }
                        } else {
                            Text(tr("No profiles on the machine.")).foregroundStyle(.secondary)
                        }
                    }
                    ForEach(machine.profiles) { profile in
                        Button { chooseProfile(profile) } label: {
                            MachineProfileRow(profile: profile)
                        }
                        .buttonStyle(.plain)
                        .confirmsProfileDeletion(of: profile, asking: $deletingProfile)
                        .swipeActions {
                            Button(tr("Delete"), systemImage: "trash") { deletingProfile = profile }.tint(.red)
                        }
                        .contextMenu {
                            Button(tr("Delete from {machine}", ["machine": machine.displayName]), systemImage: "trash", role: .destructive) {
                                deletingProfile = profile
                            }
                        }
                    }
                } header: {
                    Text(tr("On {machine}", ["machine": machine.displayName]))
                } footer: {
                    Text(tr("Tap a profile to brew with it: it is selected on the machine and here. Swipe left to delete it from the machine. A recipe below is sent to the machine when you pick it."))
                }
            }
            ForEach(RecipeFilter.sections(custom: custom, presets: presets, method: method), id: \.title) { section in
                Section {
                    ForEach(section.recipes) { row($0) }
                } header: {
                    RecipeSectionHeader(title: section.title, count: section.recipes.count)
                }
            }
        }
        .task { if showsMachineProfiles { machine.refreshProfiles() } }
        .navigationDestination(item: $detailRecipe) { opened in
            // The stored one, so an edit made there is shown and "Brew this" takes it.
            RecipeDetailView(recipe: saved.first { $0.id == opened.id }?.recipe ?? opened)
        }
        .navigationTitle(tr("Choose recipe"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // Start with the recipes for the brewer you've selected.
            guard !appeared else { return }
            appeared = true
            if !espresso, let brewerMethod, brewerMethod != .universal, !brewerMethod.isEspresso { filterRaw = brewerMethod.rawValue }
        }
    }

    private func row(_ recipe: Recipe) -> some View {
        HStack {
            Button {
                setup.select(recipe)
                Haptics.tap()
                // Espresso with a GaggiMate: the recipe goes to the machine as a profile and is selected there.
                if showsMachineProfiles {
                    machine.sendProfile(recipe: setup.scaledRecipe, dose: setup.dose, temperature: setup.waterTemp)
                }
                dismiss()
            } label: {
                HStack {
                    RecipeRow(recipe: recipe)
                    Spacer(minLength: 0)
                    if setup.recipe.id == recipe.id {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // The recipe's details (taste profile, steps) — they used to be a card on the Brew tab.
            Button { detailRecipe = recipe } label: {
                Image(systemName: "info.circle").foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(tr("Details of {name}", ["name": recipe.name]))
        }
    }

    /// A profile on the machine: brew with it here right away and select it on the machine (which doesn't always
    /// answer, so the app doesn't wait for it).
    @MainActor
    private func chooseProfile(_ profile: MachineProfileSummary) {
        if let recipe = MachineProfileRecipe.recipe(for: profile, machine: machine, context: context) {
            setup.select(recipe)
        }
        machine.selectProfile(profile.id)
        Haptics.tap()
        dismiss()
    }
}

/// "All" plus one segment per brewer type, side by side over the full width so every option is visible at once.
/// A dot marks the type of your brewer. Tapping the selected segment again shows all recipes.
struct MethodFilterBar: View {
    let recipes: [Recipe]
    @Binding var selection: BrewMethod?
    var brewerMethod: BrewMethod? = nil

    var body: some View {
        SegmentBar(options: options, selection: selection, stacked: true) { picked in
            // The chosen brewer again: back to all.
            selection = picked == selection ? nil : picked
        }
        .padding(.vertical, 6)
    }

    private var options: [SegmentOption<BrewMethod?>] {
        let all = SegmentOption<BrewMethod?>(value: nil, title: tr("All"), symbol: "square.grid.2x2", identifier: "recipes.filter.all")
        return [all] + RecipeFilter.methods(in: recipes).map { method in
            SegmentOption<BrewMethod?>(value: method, title: method.shortName, symbol: method.symbol, tint: method.tint,
                                       marked: method == brewerMethod, identifier: "recipes.filter.\(method.rawValue)")
        }
    }
}

/// The stored filter ("" = all) as a method.
func methodBinding(_ raw: Binding<String>) -> Binding<BrewMethod?> {
    Binding { BrewMethod(rawValue: raw.wrappedValue) } set: { raw.wrappedValue = $0?.rawValue ?? "" }
}

// MARK: - Detail

struct RecipeDetailView: View {
    let recipe: Recipe

    @Environment(MachineManager.self) private var machine

    @Environment(BrewSetup.self) private var setup
    @Environment(\.espressoSetup) private var espressoSetup
    @AppStorage(SettingsKey.brewMode) private var brewMode = BrewMode.filter.rawValue
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var saved: [SavedRecipe]
    @State private var editing: Recipe?
    @State private var confirmDelete = false

    private var isCustom: Bool { recipe.isCustom == true }

    /// The brewer filling up, on its color.
    private var hero: some View {
        HStack(spacing: 16) {
            BrewerArt(method: recipe.method, level: 0.85, size: 124)
            VStack(alignment: .leading, spacing: 8) {
                MethodBadge(method: recipe.method)
                if !recipe.author.isEmpty { Text(recipe.author).font(.subheadline.weight(.semibold)) }
                if !recipe.summary.isEmpty { Text(recipe.shownSummary).font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [recipe.method.tint.opacity(0.34), recipe.method.tint.opacity(0.08)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    /// One step on the line that runs from the first to the last.
    private func stepRow(_ step: RecipeStep, isLast: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            IconTile(symbol: step.kind.symbol, tint: step.kind.tint, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.headline).font(.subheadline.weight(.semibold))
                if let note = step.shownNote { Text(note).font(.caption).foregroundStyle(.secondary) }
            }
            .padding(.top, step.note == nil ? 8 : 0)
            Spacer(minLength: 8)
            Text(step.time.mmss)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(step.kind.tint)
                .padding(.top, 8)
        }
        .padding(.bottom, isLast ? 0 : 16)
        .background(alignment: .topLeading) {
            if !isLast {
                Capsule().fill(step.kind.tint.opacity(0.3)).frame(width: 3).padding(.top, 36).padding(.leading, 15.5)
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                hero

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: tr("How it should taste"), symbol: "heart.fill")
                    Card {
                        VStack(alignment: .leading, spacing: 14) {
                            if !recipe.tasteNotes.isEmpty { Text(recipe.shownTasteNotes).font(.subheadline) }
                            TasteProfileView(profile: recipe.taste)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: tr("Parameters"), symbol: "scalemass.fill")
                    Card {
                        VStack(spacing: 12) {
                            HStack {
                                StatView(value: recipe.dose.grams, label: tr("Coffee"), symbol: "circle.grid.3x3.fill")
                                StatView(value: recipe.water.grams, label: tr("Water"), symbol: "drop.fill")
                                StatView(value: recipe.ratioText, label: tr("Ratio"))
                            }
                            HStack {
                                StatView(value: "\(Int(recipe.temperature)) °C", label: tr("Temp"), symbol: "thermometer.medium")
                                if let milk = recipe.milk, milk > 0 {
                                    StatView(value: milk.grams, label: tr("Milk"))
                                }
                                StatView(value: recipe.targetTime.mmss, label: tr("Total time"), symbol: "timer")
                                StatView(value: "\(Int(recipe.flowMin))–\(Int(recipe.flowMax))", label: tr("Pour g/s"))
                            }
                            Divider()
                            Label(shownText(recipe.grind), systemImage: "dial.medium")
                                .font(.subheadline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: tr("Steps"), symbol: "list.number")
                    Card {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(recipe.steps.enumerated()), id: \.offset) { index, step in
                                stepRow(step, isLast: index == recipe.steps.count - 1)
                            }
                        }
                    }
                }

                if !recipe.tips.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: tr("Tips"), symbol: "lightbulb.fill")
                        Card {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(recipe.tips, id: \.self) { tip in
                                    Label(shownText(tip), systemImage: "lightbulb").font(.subheadline)
                                }
                            }
                        }
                    }
                }

                Button {
                    // An espresso recipe goes to the espresso setup and opens the Brew tab on Espresso.
                    let mode = BrewMode.of(recipe)
                    (mode == .espresso ? espressoSetup : setup).select(recipe)
                    brewMode = mode.rawValue
                    // Espresso with a GaggiMate: the recipe goes to the machine too, so the shot follows it.
                    if mode == .espresso, machine.canChooseProfile {
                        machine.sendProfile(recipe: espressoSetup.scaledRecipe, dose: espressoSetup.dose,
                                            temperature: espressoSetup.waterTemp)
                    }
                    // Straight into the brew screen with this recipe (the Brew tab starts it when it shows).
                    router.brewNow()
                } label: {
                    Label(tr("Brew this"), systemImage: "drop.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 18))
                        .foregroundStyle(.white)
                }
                .buttonStyle(PressableButtonStyle())
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(recipe.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if isCustom {
                        Button { editing = recipe } label: { Label(tr("Edit"), systemImage: "pencil") }
                    }
                    Button {
                        var copy = recipe
                        copy.id = "custom-\(UUID().uuidString)"
                        copy.name = tr(isCustom ? "{name} copy" : "My {name}", ["name": recipe.name])
                        copy.isCustom = true
                        editing = copy
                    } label: { Label(tr("Duplicate & edit"), systemImage: "plus.square.on.square") }
                    ShareLink(item: RecipeExport(recipes: [recipe]), preview: SharePreview(recipe.name)) {
                        Label(tr("Share as file"), systemImage: "square.and.arrow.up")
                    }
                    if isCustom {
                        Button(role: .destructive) { confirmDelete = true } label: { Label(tr("Delete"), systemImage: "trash") }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                .confirmationDialog(tr("Delete this recipe?"), isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button(tr("Delete"), role: .destructive) {
                        if let item = saved.first(where: { $0.id == recipe.id }) { context.delete(item) }
                        try? context.save()
                        dismiss()
                    }
                }
            }
        }
        .sheet(item: $editing) { draft in
            NavigationStack { RecipeEditorView(recipe: draft, isNew: draft.id != recipe.id) }
        }
    }
}

// MARK: - Editor

private struct EditableStep: Identifiable {
    let id = UUID()
    var step: RecipeStep
}

struct RecipeEditorView: View {
    let isNew: Bool
    @State private var draft: Recipe
    @State private var steps: [EditableStep]

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var saved: [SavedRecipe]

    init(recipe: Recipe, isNew: Bool) {
        self.isNew = isNew
        _draft = State(initialValue: recipe)
        _steps = State(initialValue: recipe.steps.map { EditableStep(step: $0) })
    }

    var body: some View {
        Form {
            Section(tr("Recipe")) {
                TextField(tr("Name"), text: $draft.name)
                TextField(tr("Author"), text: $draft.author)
                Picker(tr("Method"), selection: $draft.method) {
                    ForEach(BrewMethod.allCases) { Text($0.displayName).tag($0) }
                }
            }
            Section(tr("Parameters")) {
                numberRow(tr("Coffee (g)"), value: $draft.dose)
                numberRow(tr("Water (g)"), value: $draft.water)
                numberRow(tr("Temperature (°C)"), value: $draft.temperature)
                if draft.method.isEspresso {
                    numberRow(tr("Milk (g, 0 = espresso only)"),
                              value: Binding { draft.milk ?? 0 } set: { draft.milk = $0 > 0 ? $0 : nil })
                }
                Stepper(tr("Total time {time}", ["time": draft.targetTime.mmss]), value: $draft.targetTime, in: 30...1200, step: 5)
                numberRow(tr("Min pour rate (g/s)"), value: $draft.flowMin)
                numberRow(tr("Max pour rate (g/s)"), value: $draft.flowMax)
                TextField(tr("Grind description"), text: $draft.grind)
            }
            Section {
                ForEach($steps) { $item in
                    StepEditorRow(step: $item.step, showsValve: draft.method == .hybrid)
                }
                .onDelete { steps.remove(atOffsets: $0) }
                Button {
                    let lastTime = steps.last?.step.time ?? -30
                    let lastTarget = steps.last(where: { $0.step.kind.isPour })?.step.target ?? 0
                    steps.append(EditableStep(step: RecipeStep(kind: .pour, time: lastTime + 30,
                                                               target: min(lastTarget + 50, draft.water), note: nil)))
                } label: { Label(tr("Add step"), systemImage: "plus.circle.fill") }
                .disabled(steps.count >= InputLimits.maxSteps)
            } header: {
                Text(tr("Steps"))
            } footer: {
                Text(tr("Pour targets are cumulative scale weights. BrewCurve pings a little before each target and chimes when each step starts."))
            }
            Section(tr("How it should taste")) {
                TextField(tr("Taste description"), text: $draft.tasteNotes, axis: .vertical).lineLimit(2...5)
                Stepper(tr("Acidity {n}", ["n": draft.taste.acidity]), value: $draft.taste.acidity, in: 1...5)
                Stepper(tr("Sweetness {n}", ["n": draft.taste.sweetness]), value: $draft.taste.sweetness, in: 1...5)
                Stepper(tr("Body {n}", ["n": draft.taste.body]), value: $draft.taste.body, in: 1...5)
                Stepper(tr("Clarity {n}", ["n": draft.taste.clarity]), value: $draft.taste.clarity, in: 1...5)
            }
            Section(tr("Description")) {
                TextField(tr("Summary"), text: $draft.summary, axis: .vertical).lineLimit(2...6)
            }
        }
        .navigationTitle(tr(isNew ? "New recipe" : "Edit recipe"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel")) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button(tr("Save")) { save() }.fontWeight(.semibold) }
        }
    }

    private func numberRow(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField(title, value: value, format: .number.precision(.fractionLength(0...1)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 90)
        }
    }

    private func save() {
        var recipe = draft
        recipe.steps = steps.map(\.step)
        recipe.isCustom = true
        recipe = recipe.validated()
        if let existing = saved.first(where: { $0.id == recipe.id }) {
            existing.recipe = recipe
        } else {
            context.insert(SavedRecipe(recipe: recipe))
        }
        try? context.save()
        dismiss()
    }
}

private struct StepEditorRow: View {
    @Binding var step: RecipeStep
    let showsValve: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker(tr("Action"), selection: $step.kind) {
                    ForEach(StepKind.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                .labelsHidden()
                Spacer()
                Stepper(step.time.mmss, value: $step.time, in: 0...1200, step: 5)
                    .monospacedDigit()
                    .fixedSize()
            }
            if step.kind.isPour {
                HStack {
                    Text(tr("Pour to"))
                    TextField("g", value: Binding(get: { step.target ?? 0 }, set: { step.target = $0 }),
                              format: .number.precision(.fractionLength(0)))
                        .keyboardType(.numberPad)
                        .frame(width: 70)
                        .textFieldStyle(.roundedBorder)
                    Text(tr("g total"))
                    if showsValve {
                        Spacer()
                        Picker(tr("Valve"), selection: $step.valve) {
                            Text("–").tag(ValveState?.none)
                            Text(tr("Open|valve")).tag(Optional(ValveState.open))
                            Text(tr("Closed|valve")).tag(Optional(ValveState.closed))
                        }
                        .labelsHidden()
                    }
                }
                .font(.subheadline)
            }
            if step.kind == .bloom || step.kind == .pour {
                Picker(tr("Pour"), selection: $step.pour) {
                    Text(tr(RecipeStep.pourStyle(note: step.note) == .circular ? "Auto (circles)" : "Auto (straight)")).tag(PourStyle?.none)
                    Text(tr("In circles")).tag(Optional(PourStyle.circular))
                    Text(tr("Straight")).tag(Optional(PourStyle.straight))
                }
                .font(.subheadline)
            }
            TextField(tr("Note (optional)"), text: Binding(get: { step.note ?? "" }, set: { step.note = $0.isEmpty ? nil : $0 }))
                .font(.subheadline)
        }
        .padding(.vertical, 4)
    }
}
