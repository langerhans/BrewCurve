import SwiftUI

/// The rating, right below the summary: how this cup was, and what you think of the coffee itself. The two are kept
/// apart, so "got the best out of it, but nothing special" can be said.
struct RatingCard: View {
    @Bindable var brew: Brew
    @State private var showDetails = false
    @State private var celebrations = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "This cup", symbol: "cup.and.saucer.fill")
                Card { cup }
                    .overlay(alignment: .top) {
                        ParticleBurst(kind: .beans, trigger: celebrations).frame(width: 340, height: 380).offset(y: -150)
                    }
            }
            if let bean = brew.bean {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "The coffee", symbol: "leaf.fill")
                    Card { BeanVerdictEditor(bean: bean) }
                }
            }
        }
        // The beans fly over the neighbouring cards.
        .zIndex(1)
        .onChange(of: brew.score) { _, score in
            if score == 5 { celebrations += 1 }
        }
        .onAppear { showDetails = !brew.tasteScoresRaw.isEmpty }
    }

    private var cup: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 6) {
                StarRating(score: $brew.score)
                Text(brew.score > 0 ? "\(StarScore.text(brew.score)) · \(StarScore.word(brew.score))" : StarScore.word(0))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(brew.score > 0 ? .primary : .secondary)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity)
            bestButton
            FlowLayout(spacing: 8) {
                ForEach(TasteFeedback.allCases.filter { $0 != .perfect }) { item in
                    Button { toggle(item) } label: {
                        Chip(title: item.title, symbol: item.emoji, isSelected: brew.feedback.contains(item),
                             tint: item.tint)
                    }
                    .buttonStyle(PressableButtonStyle())
                }
            }
            if let selected = brew.feedback.first, brew.feedback.count == 1, selected != .perfect {
                Text(selected.subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            Button {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) { showDetails.toggle() }
            } label: {
                HStack {
                    Text("Rate in detail").font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.down").rotationEffect(.degrees(showDetails ? 180 : 0))
                }
                .foregroundStyle(Color.accentColor)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("rating.details")
            if showDetails {
                VStack(spacing: 4) {
                    ForEach(TasteAspect.allCases) { aspect in
                        AspectRow(aspect: aspect, value: Binding(
                            get: { brew.tasteScores[aspect] ?? 0 },
                            set: { brew.tasteScores[aspect] = $0 == 0 ? nil : $0 }))
                    }
                    Text("1 = barely there, 5 = very strong. Tap the same value again to clear it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                }
            }
        }
    }

    /// Stored as the "perfect" feedback of earlier versions. It says the brew can't be improved, not how good it was,
    /// so it leaves the stars alone.
    private var bestButton: some View {
        let selected = brew.feedback.contains(.perfect)
        return Button { toggle(.perfect) } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.seal.fill" : "checkmark.seal").font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(TasteFeedback.perfect.title).font(.subheadline.weight(.semibold))
                    Text(TasteFeedback.perfect.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(selected ? Color.green : Color.primary)
            .padding(12)
            .background(selected ? Color.green.opacity(0.16) : Color(.tertiarySystemFill),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? Color.green : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("rating.best")
    }

    private func toggle(_ item: TasteFeedback) {
        var set = brew.feedback
        if set.contains(item) {
            set.remove(item)
        } else if item == .perfect {
            set = [.perfect]
        } else {
            set.remove(.perfect)
            set.insert(item)
            // Sour vs bitter can coexist (uneven extraction). Weak vs strong can't.
            if item == .weak { set.remove(.strong) }
            if item == .strong { set.remove(.weak) }
        }
        brew.feedback = set
        Haptics.tap()
    }
}

/// Five segments for one part of the taste.
private struct AspectRow: View {
    let aspect: TasteAspect
    @Binding var value: Int

    var body: some View {
        HStack(spacing: 10) {
            Text(aspect.title).font(.subheadline).frame(width: 86, alignment: .leading)
            HStack(spacing: 4) {
                ForEach(1...5, id: \.self) { index in
                    Button {
                        value = value == index ? 0 : index
                        Haptics.tap()
                    } label: {
                        Capsule()
                            .fill(index <= value ? aspect.tint : Color(.tertiarySystemFill))
                            .animation(.spring(response: 0.3, dampingFraction: 0.6).delay(Double(index) * 0.02), value: value)
                            .frame(height: 12)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(value > 0 ? "\(value)" : "–")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(value > 0 ? .primary : .secondary)
                .frame(width: 16, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(aspect.title)
        .accessibilityValue(value > 0 ? "\(value) of 5" : "Not rated")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(value + 1, 5)
            case .decrement: value = max(value - 1, 0)
            @unknown default: break
            }
        }
    }
}

/// Buy it again? A standout or nothing special? Saved with the bean, the same on every brew of it.
struct BeanVerdictEditor: View {
    @Bindable var bean: Bean

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(bean.name).font(.headline)
            BeanVerdictChips(verdict: $bean.verdict, buyAgain: $bean.buyAgain)
        }
    }
}

struct BeanVerdictChips: View {
    @Binding var verdict: BeanVerdict?
    @Binding var buyAgain: BuyAgain?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Overall").font(.subheadline).foregroundStyle(.secondary)
                FlowLayout(spacing: 8) {
                    ForEach(BeanVerdict.allCases) { item in
                        chip(item.title, item.symbol, verdict == item, item.tint) {
                            verdict = verdict == item ? nil : item
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Would you buy it again?").font(.subheadline).foregroundStyle(.secondary)
                FlowLayout(spacing: 8) {
                    ForEach(BuyAgain.allCases) { item in
                        chip(item.title, item.symbol, buyAgain == item, item.tint) {
                            buyAgain = buyAgain == item ? nil : item
                        }
                    }
                }
            }
        }
    }

    private func chip(_ title: String, _ symbol: String, _ selected: Bool, _ tint: Color,
                      action: @escaping () -> Void) -> some View {
        Button {
            action()
            Haptics.tap()
        } label: {
            Chip(title: title, symbol: symbol, isSelected: selected, tint: tint)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The verdict as small icons for the bean list: trophy for a standout, cart to buy again.
struct BeanVerdictIcons: View {
    let bean: Bean

    var body: some View {
        HStack(spacing: 4) {
            if bean.verdict == .standout {
                Image(systemName: BeanVerdict.standout.symbol)
                    .foregroundStyle(.orange)
                    .accessibilityLabel(BeanVerdict.standout.title)
            }
            if let buyAgain = bean.buyAgain, buyAgain != .maybe {
                Image(systemName: buyAgain.symbol)
                    .foregroundStyle(buyAgain == .yes ? Color.green : Color.secondary)
                    .accessibilityLabel(buyAgain.title)
            }
        }
        .font(.caption)
    }
}
