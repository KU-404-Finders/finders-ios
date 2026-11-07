import UIKit
import UserNotifications
#if canImport(FirebaseCore)
import FirebaseCore
#endif
#if canImport(FirebaseInstallations)
import FirebaseInstallations
#endif
#if canImport(FirebaseMessaging)
import FirebaseMessaging
#endif

/// Firebase setup, APNs registration, display of data-only pushes and routing of notification taps.
/// Android: MainActivity.kt + FindersFirebaseMessagingService.kt. Firebase is configured only when
/// `GoogleService-Info.plist` is bundled (Finders/Resources), so builds without it keep working.
@MainActor
final class FindersAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    private(set) var firebaseConfigured = false
    /// Set once FCM reports a registration token; the server wants the installation ID only after that.
    private var fcmRegistered = false

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        configureFirebaseIfAvailable()
        // Harmless without the aps-environment entitlement: didFailToRegister is logged and nothing else changes.
        application.registerForRemoteNotifications()
        #if DEBUG
        // `xcrun simctl launch <udid> kr.ac.konkuk.finders.app -FindersNotificationTarget CHAT:3` acts like a notification tap.
        if let value = UserDefaults.standard.string(forKey: "FindersNotificationTarget") {
            NotificationRouter.shared.openLaunchArgument(value)
        }
        #endif
        return true
    }

    private func configureFirebaseIfAvailable() {
        #if canImport(FirebaseCore)
        guard FirebaseApp.app() == nil,
              Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") != nil else { return }
        FirebaseApp.configure()
        firebaseConfigured = true
        #if canImport(FirebaseMessaging)
        Messaging.messaging().delegate = self
        #endif
        refreshInstallationID()
        #endif
    }

    /// The server identifies a device by its Firebase installation ID (FID), not by the FCM token, and
    /// wants it only after FCM registration has completed (server docs/push-notifications.md): the FID
    /// is read once Messaging holds a registration token, which also implies the APNs token was set.
    func refreshInstallationID() {
        #if canImport(FirebaseInstallations)
        guard firebaseConfigured, fcmRegistered else { return }
        Installations.installations().installationID { id, _ in
            guard let id else { return }
            Task { @MainActor in PushDeviceRegistrar.shared.onInstallationIDUpdated(id) }
        }
        #endif
    }

    private func fcmRegistrationCompleted() {
        fcmRegistered = true
        refreshInstallationID()
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        #if canImport(FirebaseMessaging)
        if firebaseConfigured { Messaging.messaging().apnsToken = deviceToken }
        #endif
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // Expected on simulators and on builds signed without the Push Notifications capability.
        NSLog("FindersPush: APNs registration unavailable: %@", error.localizedDescription)
    }

    /// Data-only FCM messages arrive here (with content-available) and become local notifications.
    func application(_ application: UIApplication,
                     didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        #if canImport(FirebaseMessaging)
        if firebaseConfigured { Messaging.messaging().appDidReceiveMessage(userInfo) }
        #endif
        guard await FindersNotifications.showDataMessage(userInfo) else { return .noData }
        ChatUnreadStore.shared.notificationArrived()
        return .newData
    }

    // MARK: UNUserNotificationCenterDelegate (called off the main actor; state is read on it)

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // Android skips display while logged out; iOS can only do that in the foreground.
        let loggedIn = await MainActor.run { PushDeviceRegistrar.shared.isLoggedIn }
        guard loggedIn else { return [] }
        // The banner alone would leave the chat tab and icon badges stale until the next foreground return.
        await MainActor.run { ChatUnreadStore.shared.notificationArrived() }
        return [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let target = NotificationTarget(userInfo: response.notification.request.content.userInfo) else { return }
        await MainActor.run { NotificationRouter.shared.open(target: target) }
    }
}

#if canImport(FirebaseMessaging)
extension FindersAppDelegate: MessagingDelegate {
    /// FCM registration finished (or the token rotated): now the installation ID may be sent to the server.
    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard fcmToken != nil else { return }
        Task { @MainActor in self.fcmRegistrationCompleted() }
    }
}
#endif
