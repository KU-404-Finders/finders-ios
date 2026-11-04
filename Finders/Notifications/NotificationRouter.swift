import Foundation
import UserNotifications

/// Holds the target of the last tapped notification until a signed-in main screen can open it.
/// Android keeps the same state in MainActivity.pendingNotificationTarget.
@MainActor
final class NotificationRouter: ObservableObject {
    static let shared = NotificationRouter()
    @Published var pending: NotificationTarget?

    func open(_ userInfo: [AnyHashable: Any]) {
        guard let target = NotificationTarget(userInfo: userInfo) else { return }
        pending = target
    }

    func open(target: NotificationTarget) { pending = target }

    /// Debug launch argument that behaves like a notification tap, for simulator checks where tapping a
    /// banner is unreliable: `-FindersNotificationTarget CHAT:3`, `COMMENT:FOUND:1`, `MATCH:LOST:2`, `POST:FOUND:1`.
    func openLaunchArgument(_ value: String) {
        let parts = value.split(separator: ":").map(String.init)
        let target: NotificationTarget?
        switch parts.count {
        case 2: target = NotificationTarget(type: parts[0], roomId: parts[1], postId: nil, postType: nil)
        case 3: target = NotificationTarget(type: parts[0], roomId: nil, postId: parts[2], postType: parts[1])
        default: target = nil
        }
        if let target { open(target: target) }
    }
}

/// Permission request and local display of data-only pushes.
/// Android: MainActivity (POST_NOTIFICATIONS once) and FindersNotificationHelper.showNotification.
enum FindersNotifications {
    private static let requestedOnceKey = "finders.notifications.requestedOnce"

    /// Asked once when the main tabs first appear; afterwards the user changes it in Settings.
    static func requestAuthorizationOnce() async {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: requestedOnceKey) else { return }
        defaults.set(true, forKey: requestedOnceKey)
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
    }

    /// Shows a data-only message (the server sends FCM data without a `notification` block) as a local
    /// notification. Alert pushes are displayed by the system and return false here. Nothing is shown
    /// while logged out, and a notification for the same chat room or post replaces the previous one.
    @MainActor
    static func showDataMessage(_ userInfo: [AnyHashable: Any]) async -> Bool {
        if let aps = userInfo["aps"] as? [String: Any], aps["alert"] != nil { return false }
        guard PushDeviceRegistrar.shared.isLoggedIn else { return false }
        func string(_ key: String) -> String? {
            if let value = userInfo[key] as? String { return value }
            if let number = userInfo[key] as? NSNumber { return number.stringValue }
            return nil
        }
        let body = (string("body") ?? string("message") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return false }
        let type = string("type")
        let target = NotificationTarget(userInfo: userInfo)
        let content = UNMutableNotificationContent()
        content.title = string("title")?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? "찾을건대"
        content.body = body
        content.sound = .default
        var info = target?.userInfo ?? [:]
        if let type { info["type"] = type }
        if let messageID = string("messageId") { info["messageId"] = messageID }
        content.userInfo = info
        let identifier = target?.tag(kind: type) ?? UUID().uuidString
        content.threadIdentifier = identifier
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
            return true
        } catch {
            return false
        }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
