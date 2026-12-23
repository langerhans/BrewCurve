import UIKit

/// The pages glide sideways when the tab changes, in the direction of the chosen tab; iOS itself swaps them at once.
///
/// The slide runs on the layer that holds the tabs' pages. The new page is laid out at its final place right away and
/// only its picture moves, so nothing is scaled, dimmed or cut off above the tab bar. Moving or fading the pages in
/// SwiftUI did that: a page loses its safe area while it's being transformed.
enum TabSlide {
    static let duration = 0.34

    /// Call it in the same pass as the tab change: the slide starts from what's on screen at that moment.
    /// `forward` is towards a tab further right. With Reduce Motion the pages fade into each other instead.
    static func run(forward: Bool) {
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                guard let tabs = window.rootViewController.flatMap(tabBarController(in:)),
                      let pages = pages(of: tabs) else { continue }
                let slide = CATransition()
                slide.type = reduceMotion ? .fade : .push
                if !reduceMotion { slide.subtype = forward ? .fromRight : .fromLeft }
                slide.duration = duration
                slide.timingFunction = CAMediaTimingFunction(name: .easeOut)
                pages.layer.add(slide, forKey: "tabSlide")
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

    /// The view that holds the pages, without the tab bar, which has its own animation. Nil (no slide) if iOS keeps
    /// both in one view.
    private static func pages(of tabs: UITabBarController) -> UIView? {
        let candidates = tabs.view.subviews.filter { !tabs.tabBar.isDescendant(of: $0) }
        guard let page = tabs.selectedViewController?.viewIfLoaded else { return candidates.first }
        return candidates.first { page.isDescendant(of: $0) } ?? candidates.first
    }
}
