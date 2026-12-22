import UIKit

/// BrewCurve is a portrait app. The full-screen brew chart is turned inside the app (`LandscapeChartView`), so nothing
/// but the system camera ever needs another orientation.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        .portrait
    }
}
