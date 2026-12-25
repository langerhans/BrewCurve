import SwiftUI
import SwiftData

struct BeanListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Bean.createdAt, order: .reverse) private var beans: [Bean]
    @State private var showNew = false
    /// What the Undo banner takes back.
    @State private var undo: BeanUndo?
    @State private var undoTask: Task<Void, Never>?
    /// The bean to delete, while asking.
    @State private var deletingID: UUID?
    @AppStorage(SettingsKey.beansAsTiles) private var asTiles = true
    @AppStorage(SettingsKey.finishedBeansFolded) private var finishedFolded = false
    @Namespace private var cards

    var body: some View {
        NavigationStack {
            Group {
                if beans.isEmpty {
                    ContentUnavailableView {
                        Label(tr("The shelf is empty"), systemImage: "leaf")
                    } description: {
                        Text(tr("Add the coffees you're brewing to track freshness, remaining weight and the best grind for each."))
                    } actions: {
                        Button(tr("Add beans")) { showNew = true }.buttonStyle(.borderedProminent)
                    }
                } else if asTiles {
                    tiles
                } else {
                    list
                }
            }
            .seasonTitle(tr("Beans"))
            .overlay(alignment: .bottom) { undoBanner }
            .animation(.spring(response: 0.4, dampingFraction: 0.75), value: undo?.id)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { asTiles.toggle() }
                    } label: {
                        Image(systemName: asTiles ? "list.bullet" : "square.grid.2x2")
                    }
                    .accessibilityLabel(tr(asTiles ? "Show as list" : "Show as tiles"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNew = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel(tr("Add beans"))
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
                            .listRowBackground(bean.isFrozen ? Color(.secondarySystemGroupedBackground).overlay { IceFrame() } : nil)
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button { finish(bean) } label: { Label(tr("Finished"), systemImage: "checkmark.circle") }
                                    .tint(.green)
                            }
                            .swipeActions { deleteButton(bean).tint(.red) }
                            .confirmsBeanDeletion(of: bean.id, asking: $deletingID) { delete(bean) }
                    }
                } header: {
                    ShelfHeader(title: tr("On the shelf"), count: active.count).textCase(nil)
                }
            }
            if !archived.isEmpty {
                Section {
                    if !finishedFolded {
                        ForEach(archived) { bean in
                            link(bean) { BeanRow(bean: bean) }
                                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                    Button { restore(bean) } label: { Label(tr("Restore"), systemImage: "arrow.uturn.backward.circle") }
                                        .tint(.accentColor)
                                }
                                .swipeActions { deleteButton(bean).tint(.red) }
                                .confirmsBeanDeletion(of: bean.id, asking: $deletingID) { delete(bean) }
                        }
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
                    ShelfHeader(title: tr("On the shelf"), count: active.count).padding(.top, 8)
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
            ShelfHeader(title: tr("Finished"), count: count, folded: finishedFolded)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityValue(tr(finishedFolded ? "Collapsed" : "Expanded"))
        .accessibilityIdentifier("beans.finished")
    }

    private func grid(_ list: [Bean]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(Array(list.enumerated()), id: \.element.id) { index, bean in
                link(bean) { BeanTile(bean: bean) }
                    .buttonStyle(PressableButtonStyle())
                    .contextMenu {
                        if bean.isArchived {
                            Button(tr("Restore"), systemImage: "arrow.uturn.backward.circle") { restore(bean) }
                        } else {
                            Button(tr("Finished"), systemImage: "checkmark.circle") { finish(bean) }
                        }
                        Button(tr("Delete"), systemImage: "trash", role: .destructive) { deletingID = bean.id }
                    }
                    .confirmsBeanDeletion(of: bean.id, asking: $deletingID) { delete(bean) }
                    .riseIn(index)
            }
        }
    }

    /// Not `.destructive`: that would slide the row away before the question is answered.
    private func deleteButton(_ bean: Bean) -> some View {
        Button(tr("Delete"), systemImage: "trash") { deletingID = bean.id }
    }

    /// "Blackberry Dust finished · Undo" for a few seconds after a swipe, the same for deleted beans.
    @ViewBuilder
    private var undoBanner: some View {
        if let undo {
            switch undo.change {
            case .finished(let bean, _):
                UndoBanner(symbol: "checkmark.circle.fill", tint: .green, text: tr("{name} finished", ["name": bean.name])) { undoLast() }
            case .deleted(let bean):
                UndoBanner(symbol: "trash.fill", tint: .red, text: tr("{name} deleted", ["name": bean.name])) { undoLast() }
            }
        }
    }

    /// Swipe right: the bag is empty. Remaining goes to 0 and the bean moves to Finished; Undo puts both back.
    private func finish(_ bean: Bean) {
        offerUndo(.finished(bean, remaining: bean.remaining), seconds: 5)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) {
            bean.remaining = 0
            bean.isArchived = true
        }
        try? context.save()
        Haptics.tap()
    }

    private func delete(_ bean: Bean) {
        withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) {
            offerUndo(.deleted(DeletedBean(deleting: bean, from: context)), seconds: 8)
        }
        Haptics.tap()
    }

    private func offerUndo(_ change: BeanUndo.Change, seconds: Double) {
        undo = BeanUndo(change: change)
        undoTask?.cancel()
        undoTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { undo = nil }
        }
    }

    private func undoLast() {
        guard let undo else { return }
        switch undo.change {
        case .finished(let bean, let remaining):
            bean.remaining = remaining
            bean.isArchived = false
            try? context.save()
        case .deleted(let bean):
            bean.restore(into: context)
        }
        undoTask?.cancel()
        self.undo = nil
    }

    private func restore(_ bean: Bean) {
        bean.isArchived = false
        try? context.save()
        Haptics.tap()
    }
}

private struct BeanUndo: Identifiable {
    enum Change {
        /// Marked finished, with what the bag had left.
        case finished(Bean, remaining: Double)
        case deleted(DeletedBean)
    }

    let id = UUID()
    let change: Change
}

private extension View {
    /// Asks right at the bean before it is deleted.
    func confirmsBeanDeletion(of id: UUID, asking: Binding<UUID?>, delete: @escaping () -> Void) -> some View {
        confirmationDialog(tr("Delete these beans?"),
                           isPresented: Binding(get: { asking.wrappedValue == id }, set: { if !$0 { asking.wrappedValue = nil } }),
                           titleVisibility: .visible) {
            Button(tr("Delete"), role: .destructive, action: delete)
            Button(tr("Cancel"), role: .cancel) {}
        } message: {
            Text(tr("Brews keep their data but lose the link to these beans."))
        }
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
                Text(tr("Not rated"))
            } else {
                let average = ratings.reduce(0, +) / Double(ratings.count)
                StarsLabel(score: StarScore.snapped(average))
                Text(num1(average)).fontWeight(.semibold).foregroundStyle(.primary)
            }
            Text("· " + tr(count == 1 ? "{n} brew" : "{n} brews", ["n": count]))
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
        ShareBar(share: share, color: share > 0.4 ? Palette.leaf : (share > 0.15 ? Palette.honey : Palette.coral))
    }
}

private struct ShareBar: View {
    let share: Double
    let color: Color

    var body: some View {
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

/// Two weeks of rest after roasting: how far the beans are, and from when they taste best.
struct RestLine: View {
    let roastDate: Date

    var body: some View {
        let days = BeanAge.days(from: roastDate)
        let ready = Calendar.current.date(byAdding: .day, value: BeanAge.restDays, to: roastDate) ?? roastDate
        VStack(alignment: .leading, spacing: 7) {
            if BeanAge.phase(days) == .resting {
                HStack(spacing: 6) {
                    Image(systemName: "hourglass").foregroundStyle(Palette.honey)
                    Text(tr("Resting"))
                    Spacer()
                    Text(tr("{n} of {total} days", ["n": days, "total": BeanAge.restDays])).monospacedDigit()
                }
                .font(.subheadline.weight(.semibold))
                ShareBar(share: Double(max(days, 0)) / Double(BeanAge.restDays), color: Palette.honey)
            }
            Text(BeanAge.rest(days, ready: ready.formatted(.dateTime.month(.abbreviated).day().locale(Lang.locale))))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bean.rest")
    }
}

/// The ice around frozen beans, over a tile or behind a row. The same edge as web/src/ui/iceFrame.tsx and Art.kt.
struct IceFrame: View {
    private static let ice = LinearGradient(stops: [
        .init(color: .white.opacity(0.95), location: 0),
        .init(color: Color(red: 0.80, green: 0.92, blue: 1).opacity(0.9), location: 0.5),
        .init(color: Color(red: 0.56, green: 0.80, blue: 0.97).opacity(0.9), location: 1),
    ], startPoint: .topLeading, endPoint: .bottomTrailing)
    private static let chill = LinearGradient(stops: [
        .init(color: Color(red: 0.75, green: 0.90, blue: 1).opacity(0.3), location: 0),
        .init(color: Color(red: 0.75, green: 0.90, blue: 1).opacity(0), location: 0.6),
    ], startPoint: .top, endPoint: .bottom)

    var body: some View {
        ZStack {
            Self.chill
            IceEdge(filled: true).fill(Self.ice, style: FillStyle(eoFill: true))
            IceEdge(filled: false).stroke(.white.opacity(0.75), lineWidth: 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Where the ice ends on the inside: icicles at the top, uneven frost on the other sides.
private struct IceEdge: Shape {
    /// With the outer edge, for an even-odd fill.
    let filled: Bool

    private static let icicles: [CGFloat] = [20, 11, 28, 14, 9, 23, 12, 17]
    private static let frost: [CGFloat] = [10, 3, 12, 5, 9, 2]

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        var path = Path()
        guard w > 60, h > 60 else { return path }
        if filled { path.addRect(CGRect(x: 0, y: 0, width: w, height: h)) }
        path.move(to: CGPoint(x: 5, y: 24))
        path.addQuadCurve(to: CGPoint(x: 20, y: 6), control: CGPoint(x: 5, y: 6))
        let count = max(1, Int(((w - 44) / 11).rounded()))
        let step: CGFloat = (w - 44) / CGFloat(count)
        for i in 0...count {
            let x: CGFloat = 22 + step * CGFloat(i)
            var tip: CGFloat = Self.icicles[i % 8]
            // Short on the right, where a tile shows the verdict.
            if x > w - 62 { tip = min(tip, 11) }
            path.addLine(to: CGPoint(x: x - 4.5, y: 6))
            path.addQuadCurve(to: CGPoint(x: x, y: tip), control: CGPoint(x: x - 1, y: 7))
            path.addQuadCurve(to: CGPoint(x: x + 4.5, y: 6), control: CGPoint(x: x + 1, y: 7))
        }
        path.addLine(to: CGPoint(x: w - 20, y: 6))
        path.addQuadCurve(to: CGPoint(x: w - 5, y: 24), control: CGPoint(x: w - 5, y: 6))
        let rows = max(1, Int(((h - 46) / 24).rounded()))
        let tall: CGFloat = (h - 46) / CGFloat(rows)
        for i in 0..<rows {
            let y: CGFloat = 24 + tall * CGFloat(i)
            path.addQuadCurve(to: CGPoint(x: w - 5, y: y + tall), control: CGPoint(x: w - Self.frost[i % 6], y: y + tall / 2))
        }
        path.addQuadCurve(to: CGPoint(x: w - 22, y: h - 5), control: CGPoint(x: w - 5, y: h - 5))
        let columns = max(1, Int(((w - 44) / 26).rounded()))
        let wide: CGFloat = (w - 44) / CGFloat(columns)
        for i in 0..<columns {
            let x: CGFloat = w - 22 - wide * CGFloat(i)
            path.addQuadCurve(to: CGPoint(x: x - wide, y: h - 5), control: CGPoint(x: x - wide / 2, y: h - Self.frost[i % 6]))
        }
        path.addQuadCurve(to: CGPoint(x: 5, y: h - 22), control: CGPoint(x: 5, y: h - 5))
        for i in 0..<rows {
            let y: CGFloat = h - 22 - tall * CGFloat(i)
            path.addQuadCurve(to: CGPoint(x: 5, y: y - tall), control: CGPoint(x: Self.frost[(i + 2) % 6], y: y - tall / 2))
        }
        path.closeSubpath()
        return path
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
                        Text(tr("{amount} left", ["amount": bean.remaining.grams])).foregroundStyle(.primary)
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
        .overlay { if bean.isFrozen, !bean.isArchived { IceFrame() } }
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
        if !bean.isArchived, let age = bean.shortAge {
            HStack(spacing: 4) {
                if bean.isFrozen || bean.isResting {
                    Image(systemName: bean.ageSymbol).foregroundStyle(Palette.tint(bean.ageSymbol))
                }
                Text(age)
                    .monospacedDigit()
                    .foregroundStyle(bean.isPastPrime ? Color.orange : Color.primary)
            }
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: Capsule())
            .padding(8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(bean.ageText ?? age)
        }
    }
}

struct BeanRow: View {
    let bean: Bean
    var size: CGFloat = 78

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            BeanThumbnail(photo: bean.photo, roast: bean.roastLevel, process: bean.process, size: size)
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
                    if let age = bean.shortAge {
                        fact(age, bean.ageSymbol)
                            .foregroundStyle(bean.isPastPrime ? Color.orange : Color.secondary)
                    }
                    fact(tr("{amount} left", ["amount": bean.remaining.grams]), "bag")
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
                section(tr("Your verdict"), "heart.fill") {
                    BeanVerdictChips(verdict: $bean.verdict, buyAgain: $bean.buyAgain)
                }
                .riseIn(2)
                if !bean.tastingNotes.isEmpty || !bean.notes.isEmpty { notes.riseIn(3) }
                let best = BestGrind.results(brews.compactMap(\.grindCup))
                if !best.isEmpty { bestGrind(best).riseIn(4) }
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
                Button(tr("Edit")) { showEditor = true }.accessibilityIdentifier("bean.edit")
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
            .accessibilityLabel(tr(bean.photo == nil ? "No photo" : "Bean photo"))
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
                    if bean.isFrozen {
                        tag(tr("Frozen"), "snowflake", Palette.sky)
                    } else if let days = bean.daysOffRoast {
                        tag(tr(days == 1 ? "{n} day off roast" : "{n} days off roast", ["n": days]), "calendar", Palette.plum)
                    }
                }
                if !bean.isArchived {
                    VStack(spacing: 7) {
                        HStack {
                            Text(tr("{amount} left", ["amount": bean.remaining.grams])).font(.headline)
                            Spacer()
                            Text(tr("of {amount}", ["amount": bean.bagWeight.grams])).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .monospacedDigit()
                        RemainingBar(remaining: bean.remaining, bag: bean.bagWeight)
                    }
                    if !bean.isFrozen, let roastDate = bean.roastDate { RestLine(roastDate: roastDate) }
                }
                BeanRatingLine(bean: bean)
                if let costLine { Text(costLine).font(.subheadline).foregroundStyle(.secondary) }
            }
        }
    }

    /// What a cup costs, with the dose brewed last.
    private var costLine: String? {
        let dose = brews.first.flatMap { $0.dose > 0 ? $0.dose : nil } ?? BeanCost.usualDose
        return BeanCost.of(dose: dose, price: bean.price, bagWeight: bean.bagWeight)
            .map { tr("About {cost} per cup with {dose}", ["cost": BeanCost.text($0), "dose": dose.grams1]) }
    }

    private func bestGrind(_ results: [BestGrind.Result]) -> some View {
        section(tr("Best grind so far"), "trophy.fill") {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(results) { result in
                    if result.id != results.first?.id { Divider() }
                    BestGrindView(result: result)
                }
            }
        }
    }

    private var notes: some View {
        section(tr("Notes"), "square.and.pencil") {
            VStack(alignment: .leading, spacing: 8) {
                if !bean.tastingNotes.isEmpty { Text(bean.tastingNotes).font(.subheadline.weight(.medium)) }
                if !bean.notes.isEmpty { Text(bean.notes).font(.subheadline).foregroundStyle(.secondary) }
            }
        }
    }

    private func brewLog(_ brews: [Brew]) -> some View {
        section(tr("Grind log"), "gearshape.2.fill") {
            VStack(spacing: 14) {
                ForEach(brews.prefix(20)) { brew in
                    let method = brew.recipe?.method ?? .universal
                    HStack(spacing: 12) {
                        BrewerTile(method: method, level: brew.score > 0 ? brew.score / 5 : 0.5, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(brew.recipeName).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(brew.date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Lang.locale)) + " · " + brew.totalTime.mmss)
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
            Label(tr("Brew these beans"), systemImage: "drop.fill")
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
    @State private var price: Double?
    @State private var isArchived = false
    @State private var isFrozen = false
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
                        Label(tr("Ask Claude how to brew it"), systemImage: "sparkles")
                    }
                    .accessibilityIdentifier("bean.askClaude")
                } footer: {
                    Text(tr("Best recipe, ratio and grind for your gear, from your brews and what others say about this coffee. Needs your API key in Settings → AI."))
                }
            }
            Section(tr("Coffee")) {
                TextField(tr("Name (e.g. Ethiopia Guji)"), text: $name)
                HStack {
                    TextField(tr("Roaster"), text: $roaster)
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
                        .accessibilityLabel(tr("Roasters"))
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
                TextField(tr("Origin"), text: $origin)
                TextField(tr("Varietal"), text: $varietal)
                Picker(tr("Process"), selection: $process) {
                    ForEach(ProcessMethod.allCases) { Text($0.displayName).tag($0) }
                }
            }
            Section {
                Picker(tr("Roast level"), selection: $roastLevel) {
                    ForEach(RoastLevel.allCases) { Text($0.displayName).tag($0) }
                }
                Toggle(tr("Roast date known"), isOn: $hasRoastDate)
                if hasRoastDate {
                    DatePicker(tr("Roasted on"), selection: $roastDate, in: ...Date(), displayedComponents: .date)
                        .environment(\.locale, Lang.locale)
                    if !isArchived, !isFrozen { RestLine(roastDate: roastDate) }
                }
                Toggle(isOn: $isFrozen) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Frozen"))
                        if isFrozen {
                            Text(tr("Frozen beans hardly age, so the roast date doesn't count."))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text(tr("Roast"))
            } footer: {
                Text(tr("Roast level and age are used in the analysis. Light roasts need hotter water, beans that haven't rested extract unevenly, and old beans taste flat."))
            }
            Section(tr("Bag")) {
                gramsRow(tr("Bag weight"), value: $bagWeight)
                gramsRow(tr("Remaining"), value: $remaining)
                HStack {
                    Text(tr("Price of the bag"))
                    Spacer()
                    TextField("–", value: $price, format: .number.precision(.fractionLength(0...2)))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                        .accessibilityLabel(tr("Price of the bag"))
                        .accessibilityIdentifier("bean.price")
                    Text(BeanCost.symbol()).foregroundStyle(.secondary)
                }
                Toggle(tr("Finished / archived"), isOn: $isArchived)
            }
            if bean != nil {
                Section(tr("Your verdict")) {
                    BeanVerdictChips(verdict: $verdict, buyAgain: $buyAgain).padding(.vertical, 4)
                }
            }
            Section(tr("Notes")) {
                TextField(tr("Tasting notes from the roaster"), text: $tastingNotes, axis: .vertical).lineLimit(1...4)
                TextField(tr("Your notes"), text: $notes, axis: .vertical).lineLimit(2...6)
            }
            if let bean, let brews = bean.brews, !brews.isEmpty {
                Section {
                    ForEach(brews.sorted { $0.date > $1.date }) { brew in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(brew.recipeName).font(.subheadline.weight(.semibold))
                                Text(brew.date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Lang.locale)) + " · " + brew.totalTime.mmss)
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
                    Text(tr("Grind log"))
                } footer: {
                    Text(tr("Your brews of this bean, so you can see which grind worked best."))
                }
            }
        }
        .navigationTitle(tr(bean == nil ? "New beans" : "Edit beans"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel")) { dismiss() } }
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
                    .accessibilityLabel(tr(isArchived ? "Restore beans" : "Finished: bag empty, archive"))
                    .disabled(name.sanitized(maxLength: InputLimits.maxNameLength).isEmpty)
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("Save")) { save() }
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
        price = bean.price
        isArchived = bean.isArchived
        isFrozen = bean.isFrozen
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
        target.price = price.flatMap { $0 > 0 ? $0.clamped(0, InputLimits.maxPrice) : nil }
        target.isArchived = isArchived
        target.frozenAt = isFrozen ? target.frozenAt ?? Date() : nil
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
