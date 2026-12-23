import UIKit

/// A short cross-fade when the tab changes; iOS itself swaps the pages without one.
///
/// The fade runs on the layer that holds the tabs' pages. The new page is laid out at its final place right away and
/// only its picture blends in, so nothing is scaled, cut off above the tab bar or shifted. Changing the opacity or the
/// scale of the pages in SwiftUI did all of that: a page loses its safe area while it's being transformed.
enum TabFade {
    static let duration = 0.22

    /// Call it in the same pass as the tab change: the fade starts from what's on screen at that moment.
    static func run() {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                guard let tabs = window.rootViewController.flatMap(tabBarController(in:)),
                      let pages = pages(of: tabs) else { continue }
                let fade = CATransition()
                fade.type = .fade
                fade.duration = duration
                fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                pages.layer.add(fade, forKey: "tabFade")
            }
        }
    }

    private static func tabBarController(in controller: UIViewController) -> UITabBarController? {
        if let tabs = controller as? UITabBarController { return tabs }
        for child in controller.children {
            if let tabs = tabBarController(in: child) { return tabs }
        }
        return nil
    }

    /// The view that holds the pages, without the tab bar, which has its own animation. Nil (no fade) if iOS keeps
    /// both in one view.
    private static func pages(of tabs: UITabBarController) -> UIView? {
        let candidates = tabs.view.subviews.filter { !tabs.tabBar.isDescendant(of: $0) }
        guard let page = tabs.selectedViewController?.viewIfLoaded else { return candidates.first }
        return candidates.first { page.isDescendant(of: $0) } ?? candidates.first
    }
}
