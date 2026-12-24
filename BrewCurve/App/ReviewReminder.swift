import Foundation
import UserNotifications

/// A nudge some time after a brew to rate it while you still remember the cup. The delay is set in Settings → Brew
/// assistant (0 = off); reviewing the brew cancels it; tapping it opens that brew.
@Observable
final class ReviewReminder: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReviewReminder()
    static let choices = [0, 15, 30, 60, 120]

    /// The brew whose reminder was tapped; the app shows it to review.
    var openBrewID: UUID?

    private static let prefix = "review."
    private static let brewKey = "brewID"

    /// Becomes the notification delegate, so a tapped reminder reaches the app.
    func install() {
        UNUserNotificationCenter.current().delegate = self
    }

    static func title(minutes: Int) -> String {
        switch minutes {
        case 0: return tr("Off")
        case 60: return tr("After 1 hour")
        case let m where m % 60 == 0: return tr("After {n} hours", ["n": m / 60])
        default: return tr("After {n} min", ["n": minutes])
        }
    }

    func schedule(brewID: UUID, name: String) {
        let minutes = UserDefaults.standard.integer(forKey: SettingsKey.reviewReminder)
        guard minutes > 0 else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = tr("How was it?")
            content.body = name.isEmpty
                ? tr("Rate your brew while you still taste it. BrewCurve turns it into a tip for next time.")
                : tr("Rate your {name} while you still taste it. BrewCurve turns it into a tip for next time.", ["name": name])
            content.sound = .default
            content.userInfo = [Self.brewKey: brewID.uuidString]
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(minutes * 60), repeats: false)
            center.add(UNNotificationRequest(identifier: Self.prefix + brewID.uuidString, content: content, trigger: trigger))
        }
    }

    /// Reviewed (or deleted): no reminder anymore.
    func cancel(brewID: UUID) {
        let id = Self.prefix + brewID.uuidString
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
    }

    // MARK: UNUserNotificationCenterDelegate

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let raw = response.notification.request.content.userInfo[Self.brewKey] as? String, let id = UUID(uuidString: raw) {
            DispatchQueue.main.async { self.openBrewID = id }
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // In the app: the reminder still shows as a banner; other notifications as before (not at all).
        completionHandler(notification.request.identifier.hasPrefix(Self.prefix) ? [.banner, .sound] : [])
    }
}
