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
                           text: trash.justDeleted.count > 1 ? tr("{n} brews deleted", ["n": trash.justDeleted.count])
                               : tr("{name} deleted", ["name": first.recipeName])) {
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
            Button(tr("Undo"), action: undo)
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
                            Text(entry.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Lang.locale)) + " · "
                                 + tr(entry.daysLeft() == 1 ? "{n} day left" : "{n} days left", ["n": entry.daysLeft()]))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Button(tr("Restore")) {
                            Haptics.tap()
                            withAnimation { trash.restore([entry], into: context) }
                        }
                        .buttonStyle(.bordered)
                    }
                    .swipeActions {
                        Button(tr("Delete"), systemImage: "trash", role: .destructive) { trash.remove(entry) }
                    }
                }
            } footer: {
                if !trash.entries.isEmpty {
                    Text(tr("Deleted brews stay here for {n} days. Swipe left to delete one for good.", ["n": BrewTrash.days]))
                }
            }
        }
        .overlay {
            if trash.entries.isEmpty {
                ContentUnavailableView(tr("Nothing deleted"), systemImage: "trash",
                                       description: Text(tr("Brews you delete stay here for {n} days.", ["n": BrewTrash.days])))
            }
        }
        .navigationTitle(tr("Recently deleted"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button(tr("Done")) { dismiss() } }
        }
    }
}
