import SwiftUI
import SwiftData

/// "Beans", with the chosen coffee and its roaster. A tap opens the shelf (`BeanPickerSheet`).
struct BeanPickerRow: View {
    let beans: [Bean]
    @Binding var selection: UUID?
    /// Says in the sheet what fits today for filter or espresso; nil = no suggestions.
    var suggestFor: BrewMode?
    @State private var showPicker = false

    var body: some View {
        let bean = beans.first { $0.id == selection }
        HStack(spacing: 10) {
            IconTile(symbol: "leaf.fill")
            Text(tr("Beans")).fixedSize()
            Spacer(minLength: 8)
            Button { showPicker = true } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(bean?.name ?? tr("None")).fontWeight(.medium).foregroundStyle(Color.accentColor)
                        if let bean, !bean.roaster.isEmpty {
                            Text(bean.roaster).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("picker.Beans")
        }
        .font(.subheadline)
        .sheet(isPresented: $showPicker) {
            BeanPickerSheet(beans: beans, selection: $selection, suggestFor: suggestFor).appTint()
        }
    }
}

/// The shelf to choose from: each bag with its picture, roaster, age and what's left, in its own color.
/// What fits today comes first with the reason, then the coffee brewed last.
struct BeanPickerSheet: View {
    let beans: [Bean]
    @Binding var selection: UUID?
    var suggestFor: BrewMode?
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKey.dailyBean) private var suggests = true
    @Query(sort: \Brew.date, order: .reverse) private var brews: [Brew]
    @State private var picks: [DailyBean.Pick] = []
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List {
                let today: Bean? = search.isEmpty ? picks.first.flatMap { pick in beans.first { $0.id == pick.id } } : nil
                if let today {
                    Section(tr("For today")) { row(today) }
                }
                let shelf = sorted
                let ready = shelf.filter { $0.id != today?.id && !$0.isResting }
                // What is ready next comes first.
                let waiting = shelf.filter(\.isResting).sorted { ($0.daysOffRoast ?? 0) > ($1.daysOffRoast ?? 0) }
                if !ready.isEmpty {
                    Section {
                        ForEach(ready) { row($0) }
                    } header: {
                        if today != nil || !waiting.isEmpty { Text(tr("On the shelf")) }
                    }
                }
                if !waiting.isEmpty {
                    Section(tr("Still resting")) {
                        ForEach(waiting) { row($0) }
                    }
                }
                if selection != nil, search.isEmpty {
                    Section {
                        Button(tr("Brew without beans")) { choose(nil) }
                    }
                }
            }
            .overlay {
                if beans.isEmpty {
                    ContentUnavailableView(tr("The shelf is empty"), systemImage: "leaf",
                                           description: Text(tr("Add your coffee with the plus next to Beans.")))
                }
            }
            .modifier(SearchWhenLong(text: $search, isLong: beans.count > 8))
            .navigationTitle(tr("Choose beans"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel")) { dismiss() } }
            }
            .onAppear {
                if suggests, let suggestFor { picks = DailyBean.picks(beans: beans, brews: brews, espresso: suggestFor == .espresso) }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// The coffee brewed last first; never brewed ones by when they were added.
    private var sorted: [Bean] {
        var lastUsed: [UUID: Date] = [:]
        for brew in brews.prefix(200) {
            if let id = brew.bean?.id, lastUsed[id] == nil { lastUsed[id] = brew.date }
        }
        return beans
            .filter { search.isEmpty || "\($0.name) \($0.roaster) \($0.origin)".localizedCaseInsensitiveContains(search) }
            .sorted { (lastUsed[$0.id] ?? $0.createdAt) > (lastUsed[$1.id] ?? $1.createdAt) }
    }

    private func row(_ bean: Bean) -> some View {
        Button { choose(bean.id) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    BeanRow(bean: bean, size: 64)
                    if bean.id == selection {
                        Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(bean.color)
                    }
                }
                if let reasons = picks.first(where: { $0.id == bean.id })?.reasons {
                    Label(reasons.joined(separator: ". "), systemImage: "sparkles")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(bean.id == selection ? .isSelected : [])
        .listRowBackground(BeanRowBackground(color: bean.color))
    }

    private func choose(_ id: UUID?) {
        Haptics.tap()
        selection = id
        dismiss()
    }
}

private struct SearchWhenLong: ViewModifier {
    @Binding var text: String
    let isLong: Bool

    func body(content: Content) -> some View {
        if isLong { content.searchable(text: $text, prompt: tr("Name, roaster, origin")) } else { content }
    }
}

/// A list row in the bag's color: a stripe at the edge and a light wash. nil = the plain row.
struct BeanRowBackground: View {
    let color: Color?

    var body: some View {
        Color(.secondarySystemGroupedBackground)
            .overlay {
                if let color {
                    LinearGradient(colors: [color.opacity(0.26), color.opacity(0.05)], startPoint: .leading, endPoint: .trailing)
                }
            }
            .overlay(alignment: .leading) {
                if let color { Rectangle().fill(color).frame(width: 4) }
            }
    }
}

extension Bean {
    /// The strongest color of the bag's photo, else the one of the drawn bag (by process).
    var color: Color { photo.flatMap { BeanPhotoCache.color(for: $0) } ?? process.tint }
}

/// Suggests a bag for today on the Brew tab and says why: ready to drink, a change, almost empty …
/// Gone once taken or dismissed, until the next cup or the next day.
struct DailyBeanCard: View {
    let picks: [(bean: Bean, reasons: [String])]
    let onPick: (Bean) -> Void
    let onDismiss: () -> Void
    @State private var index = 0

    var body: some View {
        let pick = picks[index % picks.count]
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                BeanThumbnail(photo: pick.bean.photo, roast: pick.bean.roastLevel, process: pick.bean.process, size: 60)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("For today")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(pick.bean.name).font(.headline).lineLimit(1)
                    Text(pick.reasons.joined(separator: ". ") + ".")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button(action: onDismiss) {
                    Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .padding(.top, -10)
                .padding(.trailing, -10)
                .accessibilityLabel(tr("No suggestion now"))
            }
            .id(pick.bean.id)
            .transition(.push(from: .trailing))
            HStack(spacing: 10) {
                Button { onPick(pick.bean) } label: {
                    Label(tr("Use these beans"), systemImage: "leaf.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                if picks.count > 1 {
                    Button {
                        Haptics.tap()
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { index += 1 }
                    } label: { Label(tr("Another"), systemImage: "shuffle") }
                    .buttonStyle(.bordered)
                }
            }
            .controlSize(.regular)
        }
        .padding(16)
        .background(BeanRowBackground(color: pick.bean.color))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityIdentifier("brew.dailyBean")
    }
}
