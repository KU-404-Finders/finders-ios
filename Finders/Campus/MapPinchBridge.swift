import SwiftUI
import UIKit

/// Routes pinch gestures to the map through UIKit.
///
/// On a device the two fingers of a pinch land a few milliseconds apart. The enclosing ScrollView's pan
/// recognizer claims the first finger, and SwiftUI's MagnifyGesture then never starts. This zero-size
/// view attaches a UIPinchGestureRecognizer to the nearest scroll view (or the top-most ancestor) and
/// limits that scroll view's pan to one finger, so a two-finger pinch always reaches the map.
struct MapPinchBridge: UIViewRepresentable {
    let mapSize: CGSize
    var onChanged: (_ scale: CGFloat, _ startAnchor: CGPoint) -> Void
    var onEnded: (_ scale: CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> BridgeView {
        let view = BridgeView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.coordinator = context.coordinator
        context.coordinator.anchorView = view
        return view
    }

    func updateUIView(_ uiView: BridgeView, context: Context) {
        context.coordinator.mapSize = mapSize
        context.coordinator.onChanged = onChanged
        context.coordinator.onEnded = onEnded
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var mapSize: CGSize = .zero
        var onChanged: ((CGFloat, CGPoint) -> Void)?
        var onEnded: ((CGFloat) -> Void)?
        weak var anchorView: UIView?
        weak var scrollView: UIScrollView?
        private var startAnchor: CGPoint = .zero

        lazy var pinch: UIPinchGestureRecognizer = {
            let recognizer = UIPinchGestureRecognizer(target: self, action: #selector(handle(_:)))
            recognizer.delegate = self
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            return recognizer
        }()

        @objc private func handle(_ recognizer: UIPinchGestureRecognizer) {
            guard let anchorView else { return }
            switch recognizer.state {
            case .began:
                // Freeze the page while zooming: a pan the first finger already started would otherwise keep scrolling.
                scrollView?.isScrollEnabled = false
                startAnchor = recognizer.location(in: anchorView)
                onChanged?(recognizer.scale, startAnchor)
            case .changed:
                onChanged?(recognizer.scale, startAnchor)
            case .ended:
                scrollView?.isScrollEnabled = true
                onEnded?(recognizer.scale)
            case .cancelled, .failed:
                scrollView?.isScrollEnabled = true
                onEnded?(1)
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let anchorView else { return false }
            return CGRect(origin: .zero, size: mapSize).contains(gestureRecognizer.location(in: anchorView))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
    }

    final class BridgeView: UIView {
        var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, let coordinator else { return }
            var scrollView: UIScrollView?
            var topMost: UIView = self
            var current = superview
            while let view = current {
                if scrollView == nil, let scroll = view as? UIScrollView { scrollView = scroll }
                topMost = view
                current = view.superview
            }
            // Two-finger drags should zoom the map, not scroll the page.
            scrollView?.panGestureRecognizer.maximumNumberOfTouches = 1
            coordinator.scrollView = scrollView
            let target = scrollView ?? topMost
            if coordinator.pinch.view !== target {
                coordinator.pinch.view?.removeGestureRecognizer(coordinator.pinch)
                target.addGestureRecognizer(coordinator.pinch)
            }
        }
    }
}
