#if DEBUG
import SwiftUI
import WidgetKit

/// The widgets with example data, for the UI tests' screenshots (launch argument `-widgetGallery small`).
struct WidgetGalleryView: View {
    let page: String

    private let data = WidgetSnapshot.placeholder
    private let now = Date()

    /// As on the user's phone right after an update: a recipe and a last cup, no beans.
    private var withoutBeans: WidgetSnapshot {
        var snapshot = data
        snapshot.bean = nil
        snapshot.next = nil
        snapshot.shelf = []
        return snapshot
    }

    var body: some View {
        VStack(spacing: 14) {
            switch page {
            case "medium": medium
            case "large": large
            default: small
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [.indigo.opacity(0.5), .black], startPoint: .top, endPoint: .bottom))
        .accessibilityIdentifier("widget.gallery")
    }

    private var small: some View {
        Grid(horizontalSpacing: 14, verticalSpacing: 14) {
            GridRow {
                nextBrew(data, .systemSmall)
                nextBrew(withoutBeans, .systemSmall)
            }
            GridRow {
                cup(.latest, .systemSmall)
                cup(.best, .systemSmall)
            }
            GridRow {
                stats(.week, .beans, .systemSmall)
                stats(.streak, .bars, .systemSmall)
            }
            GridRow {
                beans(.systemSmall)
                quick(.systemSmall)
            }
        }
    }

    private var medium: some View {
        VStack(spacing: 12) {
            nextBrew(data, .systemMedium)
            cup(.latest, .systemMedium)
            stats(.week, .beans, .systemMedium)
            beans(.systemMedium)
        }
    }

    private var large: some View {
        VStack(spacing: 12) {
            stats(.week, .beans, .systemLarge)
            quick(.systemMedium)
            HStack(spacing: 14) {
                let next = NextBrewWidgetView(snapshot: data, date: now, family: .systemSmall, look: .plain)
                card(next, .systemSmall, tint: next.tint, plain: true)
                card(NextBrewWidgetView(snapshot: nil, date: now, family: .systemSmall), .systemSmall, tint: Palette.honey)
            }
        }
    }

    private func nextBrew(_ snapshot: WidgetSnapshot, _ family: WidgetFamily) -> some View {
        let view = NextBrewWidgetView(snapshot: snapshot, date: now, family: family)
        return card(view, family, tint: view.tint)
    }

    private func cup(_ choice: CupChoice, _ family: WidgetFamily) -> some View {
        let view = CupWidgetView(snapshot: data, date: now, family: family, choice: choice)
        return card(view, family, tint: view.tint)
    }

    private func stats(_ number: StatsNumber, _ week: WeekStyle, _ family: WidgetFamily) -> some View {
        let view = StatsWidgetView(snapshot: data, date: now, family: family, number: number, week: week)
        return card(view, family, tint: view.tint)
    }

    private func beans(_ family: WidgetFamily) -> some View {
        let view = BeansWidgetView(snapshot: data, date: now, family: family)
        return card(view, family, tint: view.tint)
    }

    private func quick(_ family: WidgetFamily) -> some View {
        let view = QuickWidgetView(snapshot: data, date: now, family: family)
        return card(view, family, tint: view.tint)
    }

    /// The sizes and margins of an iPhone with a 6.1 inch display.
    private func card(_ content: some View, _ family: WidgetFamily, tint: Color, plain: Bool = false) -> some View {
        content
            .padding(16)
            .frame(width: family == .systemSmall ? 158 : 338, height: family == .systemLarge ? 354 : 158)
            .background { WidgetSurface(tint: tint, plain: plain) }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}
#endif
