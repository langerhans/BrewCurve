import SwiftUI

/// Lies over a row of values: a tap picks one, sliding sideways picks finely. Up and down still scrolls the page,
/// and sliding to the right doesn't go back. (A SwiftUI drag gesture can't tell the directions apart in time.)
struct SlideArea: UIViewRepresentable {
    /// Where, from 0 (left edge) to 1 (right edge).
    let onTap: (Double) -> Void
    let onSlide: (Double) -> Void
    let onEnd: () -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isAccessibilityElement = false
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap)))
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.area = self }

    func makeCoordinator() -> Coordinator { Coordinator(area: self) }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var area: SlideArea

        init(area: SlideArea) { self.area = area }

        @objc func tap(_ gesture: UITapGestureRecognizer) { area.onTap(part(gesture)) }

        @objc func pan(_ gesture: UIPanGestureRecognizer) {
            switch gesture.state {
            case .began, .changed: area.onSlide(part(gesture))
            case .ended, .cancelled, .failed: area.onEnd()
            default: break
            }
        }

        private func part(_ gesture: UIGestureRecognizer) -> Double {
            guard let view = gesture.view, view.bounds.width > 0 else { return 0 }
            return min(max(gesture.location(in: view).x / view.bounds.width, 0), 1)
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y)
        }

        /// Scrolling and swiping back wait until it is clear that this isn't a slide.
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            gesture is UIPanGestureRecognizer && other.view !== gesture.view
        }
    }
}
