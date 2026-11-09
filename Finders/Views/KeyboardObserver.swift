import SwiftUI
import UIKit

/// Keyboard overlap with the window, driven by UIKit frame notifications so the chat composer rises
/// with the keyboard on every iOS version instead of relying on SwiftUI's automatic avoidance.
@MainActor
final class KeyboardObserver: ObservableObject {
    /// Points the keyboard covers above the window's bottom safe area; 0 when hidden or hardware-only.
    @Published private(set) var height: CGFloat = 0
    @Published private(set) var animation: Animation = .easeOut(duration: 0.25)
    /// Length of the system keyboard animation; layout settles only after it, so follow-up scrolls wait this long.
    @Published private(set) var duration: Double = 0.25
    private var observers: [NSObjectProtocol] = []

    init() {
        let center = NotificationCenter.default
        for name in [UIResponder.keyboardWillChangeFrameNotification, UIResponder.keyboardWillHideNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let info = note.userInfo
                Task { @MainActor [weak self] in self?.apply(info, hiding: name == UIResponder.keyboardWillHideNotification) }
            })
        }
    }

    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

    private func apply(_ info: [AnyHashable: Any]?, hiding: Bool) {
        let duration = info?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
        self.duration = duration
        let curveValue = info?[UIResponder.keyboardAnimationCurveUserInfoKey] as? Int ?? 7
        animation = curveValue == UIView.AnimationCurve.linear.rawValue ? .linear(duration: duration) : .easeOut(duration: duration)
        guard !hiding, let frame = (info?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue,
              let window = UIApplication.shared.connectedScenes
                .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else {
            height = 0
            return
        }
        let overlap = window.bounds.maxY - window.convert(frame, from: nil).minY
        // The window's bottom safe area is already part of the layout; only the rest pushes content up.
        height = max(0, overlap - window.safeAreaInsets.bottom)
    }
}
