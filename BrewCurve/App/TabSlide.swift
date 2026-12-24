import UIKit

/// The pages fade into each other when the tab changes, with a small shift towards the chosen tab; iOS itself swaps
/// them at once.
///
/// The new page is laid out at its final place right away. Only the layer that holds the tabs' pages moves, and a
/// picture of the old page fades out above it, so nothing is scaled, dimmed or cut off above the tab bar. Moving or
/// fading the pages in SwiftUI did that: a page loses its safe area while it's being transformed.
enum TabSlide {
    static let duration = 0.1
    /// How far the pages move, in points.
    static let shift: CGFloat = 18

    /// The picture of the page that's fading out.
    private static weak var leaving: UIView?

    /// Call it in the same pass as the tab change: the picture shows what's on screen at that moment.
    /// `forward` is towards a tab further right. With Reduce Motion the pages only fade.
    static func run(forward: Bool) {
        let offset = UIAccessibility.isReduceMotionEnabled ? 0 : (forward ? shift : -shift)
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                guard let tabs = window.rootViewController.flatMap(tabBarController(in:)),
                      let pages = pages(of: tabs) else { continue }
                fadeOutOldPage(of: pages, by: -offset)
                slideIn(pages, from: offset)
            }
        }
    }

    private static func fadeOutOldPage(of pages: UIView, by offset: CGFloat) {
        // A quick second tap: the first picture makes way for the new one.
        leaving?.removeFromSuperview()
        guard let picture = pages.snapshotView(afterScreenUpdates: false) else { return }
        picture.frame = pages.frame
        picture.isUserInteractionEnabled = false
        picture.accessibilityElementsHidden = true
        // Right above the pages, so it stays below the tab bar.
        pages.superview?.insertSubview(picture, aboveSubview: pages)
        leaving = picture
        let fade = UIViewPropertyAnimator(duration: duration, curve: .easeOut) {
            picture.alpha = 0
            picture.transform = CGAffineTransform(translationX: offset, y: 0)
        }
        fade.addCompletion { _ in picture.removeFromSuperview() }
        fade.startAnimation()
    }

    private static func slideIn(_ pages: UIView, from offset: CGFloat) {
        pages.layer.removeAnimation(forKey: "tabSlide")
        guard offset != 0 else { return }
        let slide = CABasicAnimation(keyPath: "transform.translation.x")
        slide.fromValue = offset
        slide.toValue = 0
        slide.duration = duration
        slide.timingFunction = CAMediaTimingFunction(name: .easeOut)
        pages.layer.add(slide, forKey: "tabSlide")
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
