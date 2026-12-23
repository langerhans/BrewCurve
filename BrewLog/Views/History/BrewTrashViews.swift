import SwiftUI
import SwiftData

/// "Brew deleted · Undo", over every tab.
struct BrewUndoBanner: View {
    @Environment(\.modelContext) private var context
    private var trash: BrewTrash { .shared }

    var body: some View {
        ZStack {
            if let first = trash.justDeleted.first {
                UndoBanner(symbol: "trash.fill", tint: .red,
                           text: trash.justDeleted.count > 1 ? "\(trash.justDeleted.count) brews deleted" : "\(first.recipeName) deleted") {
                    Haptics.tap()
                    trash.undo(into: context)
                }
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: trash.justDeleted)
    }
}

/// A message with an Undo button above the tab bar.
struct UndoBanner: View {
    let symbol: String
    let tint: Color
    let text: String
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(text).font(.subheadline.weight(.semibold)).lineLimit(1)
            Spacer(minLength: 8)
            Button("Undo", action: undo)
                .font(.subheadline.weight(.bold))
                .accessibilityIdentifier("undo")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: Capsule())
        .padding(.horizontal)
        .padding(.bottom, 90)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// The brews deleted in the last 30 days, to bring back.
struct RecentlyDeletedView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    private var trash: BrewTrash { .shared }

    var body: some View {
        List {
            Section {
                ForEach(trash.entries) { entry in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.recipeName).font(.headline).lineLimit(1)
                            if !entry.beanName.isEmpty {
                                Text(entry.beanName).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Text("\(entry.date.formatted(date: .abbreviated, time: .shortened)) · \(entry.daysLeft()) days left")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Button("Restore") {
                            Haptics.tap()
                            withAnimation { trash.restore([entry], into: context) }
                        }
                        .buttonStyle(.bordered)
                    }
                    .swipeActions {
                        Button("Delete", systemImage: "trash", role: .destructive) { trash.remove(entry) }
                    }
                }
            } footer: {
                if !trash.entries.isEmpty {
                    Text("Deleted brews stay here for \(BrewTrash.days) days. Swipe left to delete one for good.")
                }
            }
        }
        .overlay {
            if trash.entries.isEmpty {
                ContentUnavailableView("Nothing deleted", systemImage: "trash",
                                       description: Text("Brews you delete stay here for \(BrewTrash.days) days."))
            }
        }
        .navigationTitle("Recently deleted")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
    }
}
