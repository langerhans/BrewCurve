import ActivityKit
import SwiftUI
import WidgetKit

@main
struct BrewCurveWidgets: WidgetBundle {
    var body: some Widget {
        BrewLiveActivityWidget()
        BrewCurveStatusWidget()
        BrewCurveCupWidget()
        BrewCurveStatsWidget()
        BrewCurveBeansLeftWidget()
        BrewCurveQuickWidget()
    }
}

/// The chosen accent color: its dark variant in the Dynamic Island (always black), either one on the Lock Screen.
private extension BrewActivityAttributes {
    func accent(dark: Bool) -> Color {
        let hex = dark ? accentDark : accentLight
        return Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    var shape: BrewerShape { BrewerShape(rawValue: brewerShape) ?? .universal }
}

private extension BrewActivityAttributes.ContentState {
    /// Water in whole grams, beans in tenths.
    func amount(_ grams: Double) -> String { isDosing ? num1(grams) : "\(Int(grams))" }

    /// What the weight says: too much, stop now, or keep pouring.
    func pourColor(accent: Color) -> Color {
        if over != nil { return .orange }
        return targetReached ? .green : accent
    }

    var pourStatus: String? {
        if let over { return tr("Over by {amount} g", ["amount": amount(over)]) }
        if targetReached { return tr(isDosing ? "On target" : "Stop pouring") }
        if let weight, let pourTarget, !isUpcoming {
            return tr("{amount} g to go", ["amount": amount(max(isDosing ? pourTarget - weight : (pourTarget - weight).rounded(), 0))])
        }
        return nil
    }

    /// 0–1 through the current pour, nil without a scale or a target.
    var pourProgress: Double? {
        guard let weight, let pourTarget, pourTarget > pourBase else { return nil }
        return min(max((weight - pourBase) / (pourTarget - pourBase), 0), 1)
    }
}

struct BrewLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BrewActivityAttributes.self) { context in
            let _ = Lang.refresh()
            LockScreenView(attributes: context.attributes, state: context.state)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
        } dynamicIsland: { context in
            Lang.refresh()
            let state = context.state
            let accent = context.attributes.accent(dark: true)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if state.isWaiting {
                        EmptyBrewer(shape: context.attributes.shape, size: 52).padding(.leading, 4)
                    } else {
                        BrewTimer(state: state)
                            .font(.system(size: 30, weight: .semibold, design: .rounded))
                            .padding(.leading, 4)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    WeightText(state: state, size: 30)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if state.isWaiting {
                        WaitingText(attributes: context.attributes, state: state, accent: accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    } else if state.finishedAt != nil {
                        FinishedRow(attributes: context.attributes, state: state, accent: accent).padding(.horizontal, 4)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            StepRow(state: state, accent: accent)
                            StepBar(state: state, accent: accent)
                            NextRow(state: state)
                        }
                        .padding(.horizontal, 4)
                    }
                }
            } compactLeading: {
                if state.isWaiting {
                    EmptyBrewer(shape: context.attributes.shape, size: 24)
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: state.stepSymbol)
                        BrewTimer(state: state).frame(maxWidth: 42)
                    }
                    .foregroundStyle(accent)
                }
            } compactTrailing: {
                if let weight = state.weight {
                    Text("\(state.amount(weight)) g").monospacedDigit().foregroundStyle(state.pourColor(accent: accent))
                } else if state.isWaiting {
                    Text(state.shortTitle).fontWeight(.semibold).foregroundStyle(accent)
                } else if let date = state.nextDate, date > Date() {
                    // Without a scale: the time until the next step.
                    Text(timerInterval: Date()...date, countsDown: true)
                        .monospacedDigit()
                        .frame(maxWidth: 42)
                        .foregroundStyle(accent)
                } else {
                    Image(systemName: "timer").foregroundStyle(accent)
                }
            } minimal: {
                if state.isWaiting {
                    EmptyBrewer(shape: context.attributes.shape, size: 22)
                } else if let progress = state.pourProgress, state.finishedAt == nil {
                    ProgressView(value: progress) { Image(systemName: state.stepSymbol).font(.caption2) }
                        .progressViewStyle(.circular)
                        .tint(state.pourColor(accent: accent))
                } else {
                    BrewTimer(state: state)
                        .font(.caption2.weight(.semibold))
                        .frame(maxWidth: 32)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(accent)
                }
            }
            .keylineTint(accent)
        }
    }
}

private struct LockScreenView: View {
    let attributes: BrewActivityAttributes
    let state: BrewActivityAttributes.ContentState
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let accent = attributes.accent(dark: colorScheme == .dark)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(attributes.recipeName).lineLimit(1)
                Spacer(minLength: 8)
                if state.isWaiting {
                    Text(tr("Getting ready"))
                } else if state.finishedAt == nil, state.stepNumber > 0, attributes.stepCount > 1 {
                    Text(tr("Step {n} of {count}", ["n": state.stepNumber, "count": attributes.stepCount])).monospacedDigit()
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            if state.isWaiting {
                HStack(spacing: 14) {
                    EmptyBrewer(shape: attributes.shape, size: 64)
                    WaitingText(attributes: attributes, state: state, accent: accent)
                    Spacer(minLength: 4)
                    WeightText(state: state, size: 30)
                }
            } else {
                HStack(alignment: .firstTextBaseline) {
                    BrewTimer(state: state)
                        .font(.system(size: 36, weight: .semibold, design: .rounded))
                    Spacer(minLength: 8)
                    WeightText(state: state, size: 36)
                }
                if state.finishedAt != nil {
                    FinishedRow(attributes: attributes, state: state, accent: accent)
                } else {
                    StepRow(state: state, accent: accent)
                    StepBar(state: state, accent: accent)
                    NextRow(state: state)
                }
            }
        }
    }
}

/// The brewer to take, still empty.
private struct EmptyBrewer: View {
    let shape: BrewerShape
    let size: CGFloat

    var body: some View {
        BrewerDrawing(shape: shape, level: 0, tint: shape.tint)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Before the pour: which brewer, and what to do with it now.
private struct WaitingText: View {
    let attributes: BrewActivityAttributes
    let state: BrewActivityAttributes.ContentState
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let name = attributes.brewerName {
                Text(name).font(.caption.weight(.bold)).foregroundStyle(attributes.shape.tint).lineLimit(1)
            }
            Text(state.stepTitle).font(.title3.weight(.bold)).lineLimit(2).minimumScaleFactor(0.8)
            if let detail = state.isDosing ? state.pourStatus : state.nextLabel {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(state.targetReached || state.over != nil ? state.pourColor(accent: accent) : Color.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            if state.isDosing { StepBar(state: state, accent: accent).padding(.top, 4) }
        }
    }
}

/// Elapsed brew time. Counts by itself, so the app doesn't have to update every second.
private struct BrewTimer: View {
    let state: BrewActivityAttributes.ContentState

    var body: some View {
        Group {
            if let start = state.startDate {
                if let finishedAt = state.finishedAt, finishedAt >= start {
                    Text(timerInterval: start...finishedAt, pauseTime: finishedAt, countsDown: false)
                } else {
                    Text(timerInterval: start...Date.distantFuture, countsDown: false)
                }
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(.leading)
    }
}

/// "213 / 214 g": the live weight large, the target of this pour next to it.
private struct WeightText: View {
    let state: BrewActivityAttributes.ContentState
    let size: CGFloat

    var body: some View {
        if let weight = state.weight {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(state.amount(weight))
                    .font(.system(size: size, weight: .semibold, design: .rounded))
                    .foregroundStyle(state.pourColor(accent: .primary))
                    .contentTransition(.numericText())
                Text(state.pourTarget.map { "/ \(state.amount($0)) g" } ?? "g")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .lineLimit(1)
        }
    }
}

/// What to do now, and how far the pour is.
private struct StepRow: View {
    let state: BrewActivityAttributes.ContentState
    let accent: Color

    var body: some View {
        HStack(spacing: 8) {
            Label {
                Text(state.isUpcoming ? tr("Next: {step}", ["step": state.stepTitle]) : state.stepTitle)
            } icon: {
                Image(systemName: state.stepSymbol).foregroundStyle(accent)
            }
            .font(.headline)
            .lineLimit(1)
            Spacer(minLength: 4)
            if let status = state.pourStatus {
                Text(status)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(state.pourColor(accent: accent))
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
    }
}

/// The pour while pouring; otherwise the time until the next step, which runs by itself.
private struct StepBar: View {
    let state: BrewActivityAttributes.ContentState
    let accent: Color

    var body: some View {
        if let progress = state.pourProgress, !state.targetReached, !state.isUpcoming {
            ProgressView(value: progress).tint(accent)
        } else if let start = state.stepDate, let end = state.nextDate, end > start {
            ProgressView(timerInterval: start...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                .tint(state.pourColor(accent: accent))
        }
    }
}

/// What comes next, with a countdown.
private struct NextRow: View {
    let state: BrewActivityAttributes.ContentState

    var body: some View {
        if let label = state.nextLabel, let date = state.nextDate, date > Date() {
            HStack(spacing: 4) {
                Text(state.isUpcoming ? tr("Starts in") : tr("Then: {step}", ["step": label])).lineLimit(1)
                Spacer(minLength: 4)
                Text(timerInterval: Date()...date, countsDown: true)
                    .monospacedDigit()
                    .fontWeight(.semibold)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 48, alignment: .trailing)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }
}

private struct FinishedRow: View {
    let attributes: BrewActivityAttributes
    let state: BrewActivityAttributes.ContentState
    let accent: Color

    var body: some View {
        HStack(spacing: 8) {
            Label(state.stepTitle, systemImage: state.stepSymbol)
                .font(.headline)
                .foregroundStyle(accent)
            Spacer(minLength: 4)
            if let weight = state.weight, state.dose > 0 {
                Text("1:\(num1(weight / state.dose))")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            Text(tr("Tap to rate")).font(.subheadline).foregroundStyle(.secondary)
        }
        .lineLimit(1)
    }
}
