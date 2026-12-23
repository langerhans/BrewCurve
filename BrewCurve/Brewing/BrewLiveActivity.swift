import ActivityKit
import Foundation

/// Shows a brew on the Lock Screen and in the Dynamic Island, so you can leave the app while brewing. It is there from
/// "Start brew" on: iOS only lets an app start an activity while it is open, and by the first pour the phone may be locked.
/// The widget counts the timer itself. The app only sends new content when the step changes,
/// and the weight at most about once per second.
final class BrewLiveActivity {
    typealias State = BrewActivityAttributes.ContentState

    private var activity: Activity<BrewActivityAttributes>?
    private var lastState: State?
    private var lastUpdate = Date.distantPast

    /// Starts the activity, or updates it when it is already there.
    func show(recipe: Recipe, brewerName: String?, brewerShape: BrewerShape, state: State) {
        guard activity == nil else { return update(state) }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = BrewActivityAttributes(recipeName: recipe.name, stepCount: recipe.steps.count,
                                                accentLight: AccentChoice.current.hex.light, accentDark: AccentChoice.current.hex.dark,
                                                brewerName: brewerName, brewerShape: brewerShape.rawValue)
        activity = try? Activity.request(attributes: attributes,
                                         content: ActivityContent(state: state, staleDate: nil),
                                         pushType: nil)
        lastState = state
        lastUpdate = Date()
    }

    func update(_ state: State) {
        guard let activity, state != lastState else { return }
        let stepChanged = state.stepTitle != lastState?.stepTitle || state.nextDate != lastState?.nextDate
            || state.targetReached != lastState?.targetReached || state.startDate != lastState?.startDate
        guard stepChanged || Date().timeIntervalSince(lastUpdate) >= 1 else { return }
        lastState = state
        lastUpdate = Date()
        Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
    }

    /// Ends the activity. A finished brew stays visible for a moment, a discarded one disappears right away.
    func end(_ state: State?, keepFor seconds: TimeInterval = 0) {
        guard let activity else { return }
        self.activity = nil
        let content = state.map { ActivityContent(state: $0, staleDate: nil) }
        let policy: ActivityUIDismissalPolicy = seconds > 0 ? .after(Date().addingTimeInterval(seconds)) : .immediate
        Task { await activity.end(content, dismissalPolicy: policy) }
    }

    /// Removes activities left over from a brew that never finished (e.g. the app was closed while brewing).
    static func endAll() {
        // Listed right away, so a brew started in the meantime keeps its own.
        let leftovers = Activity<BrewActivityAttributes>.activities
        Task {
            for activity in leftovers {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
