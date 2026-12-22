import SwiftUI
import SwiftData

/// The profiles stored on the machine. Choosing one selects it on the machine and brews with it here:
/// it becomes the espresso recipe, so yield, time and pressure match what the machine will do.
struct MachineProfilesSheet: View {
    @Environment(MachineManager.self) private var machine
    @Environment(BrewSetup.self) private var setup
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var deleting: MachineProfileSummary?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if !machine.isConnected {
                        Label("The machine isn't connected.", systemImage: "wifi.exclamationmark")
                            .foregroundStyle(.orange)
                    } else if machine.profiles.isEmpty {
                        if machine.profilesLoading {
                            HStack { Spacer(); ProgressView(); Spacer() }
                        } else {
                            Text("No profiles on the machine.").foregroundStyle(.secondary)
                        }
                    }
                    ForEach(machine.profiles) { profile in
                        Button { choose(profile) } label: { MachineProfileRow(profile: profile) }
                            .buttonStyle(.plain)
                            .disabled(!machine.isConnected)
                            .swipeActions {
                                Button("Delete", systemImage: "trash", role: .destructive) { deleting = profile }
                            }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if let notice = machine.notice {
                            Text(notice).foregroundStyle(.orange)
                        }
                        Text("Tap a profile to brew with it: it is selected on the machine and here, with its yield, time and pressure. Swipe left to delete it from the machine.")
                    }
                }
            }
            .navigationTitle("Machine profiles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .refreshable { machine.refreshProfiles() }
            .confirmationDialog("Delete \(deleting?.label ?? "profile") from \(machine.displayName)?",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let profile = deleting { machine.deleteProfile(profile.id) }
                    deleting = nil
                }
                Button("Cancel", role: .cancel) { deleting = nil }
            } message: {
                Text("The profile is removed from the machine. Recipes in BrewCurve stay.")
            }
            .task { machine.refreshProfiles() }
        }
        .presentationDetents([.medium, .large])
    }

    /// Brew with the profile here right away and select it on the machine (which doesn't always answer).
    @MainActor
    private func choose(_ profile: MachineProfileSummary) {
        if let recipe = MachineProfileRecipe.recipe(for: profile, machine: machine, context: context) { setup.select(recipe) }
        machine.selectProfile(profile.id)
        Haptics.tap()
        dismiss()
    }
}

/// One profile on the machine: the whole row is the button.
struct MachineProfileRow: View {
    let profile: MachineProfileSummary

    var body: some View {
        HStack {
            Image(systemName: "slider.horizontal.3").foregroundStyle(Color.accentColor).frame(width: 26)
            Text(profile.label).foregroundStyle(.primary)
            if profile.isFavorite {
                Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow)
                    .accessibilityLabel("Favorite")
            }
            if profile.isBrewLogs {
                Text("BrewCurve").font(.caption2).foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color(.tertiarySystemFill), in: Capsule())
            }
            Spacer(minLength: 8)
            if profile.isSelected {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                    .accessibilityLabel("Selected")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// The recipe that goes with a profile on the machine (machine profiles sheet, recipe picker).
enum MachineProfileRecipe {
    /// The recipe to brew with. A profile BrewCurve sent brings back its BrewCurve recipe. Any other profile is imported
    /// once; after that the recipe in BrewCurve is used as it is, so changes you made to it aren't overwritten
    /// (Settings → "Import profiles as recipes" updates them from the machine on purpose).
    @MainActor
    static func recipe(for profile: MachineProfileSummary, machine: MachineManager, context: ModelContext) -> Recipe? {
        let saved = (try? context.fetch(FetchDescriptor<SavedRecipe>())) ?? []
        func savedRecipe(_ id: String) -> Recipe? { saved.first { $0.id == id }?.recipe }
        if profile.isBrewLogs {
            if let id = machine.recipeID(forProfile: profile.id) {
                if let preset = RecipeLibrary.preset(id: id) { return preset }
                if let recipe = savedRecipe(id) { return recipe }
            }
            // Its BrewCurve recipe is gone (or it came from another phone): brew with it, but don't add a copy.
            return profile.recipe
        }
        guard let recipe = profile.recipe else { return nil }
        if machine.kind == .demo { return recipe }
        if let existing = savedRecipe(recipe.id) { return existing }
        _ = try? DataImporter.importRecipes([recipe], into: context)
        return recipe
    }
}
