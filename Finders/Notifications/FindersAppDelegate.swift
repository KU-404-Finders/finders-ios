import UIKit
import UserNotifications
#if canImport(FirebaseCore)
import FirebaseCore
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
    /// FCM refuses FID registration until the APNs token is known, so `register` waits for it.
    private var apnsTokenSet = false

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        configureFirebaseIfAvailable()
        // Harmless without the aps-environment entitlement: didFailToRegister is logged and nothing else changes.
        application.registerForRemoteNotifications()
        // Region events relaunch the app in the background; the monitor must be listening by then.
        LeaveReminderMonitor.shared.start()
        #if DEBUG
        // `xcrun simctl launch <udid> kr.ac.konkuk.finders.app -FindersNotificationTarget CHAT:3` acts like a notification tap.
        if UserDefaults.standard.bool(forKey: "FindersWeatherProbe") {
            Task {
                print(await LeaveReminderWeather.probe())
                fflush(stdout)
                exit(0)
            }
        }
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
        #endif
    }

    /// The server identifies a device by its Firebase installation ID (FID) and sends with the Admin SDK's
    /// `setFid`, so the app instance must be registered with FCM *by FID*
    /// (`FirebaseMessagingInstallationIdEnabled` in Info.plist; server docs/push-notifications.md). A plain
    /// `Installations.installationID` is not enough: FCM answers UNREGISTERED and the server drops the device.
    /// `register` is idempotent and always answers through `messaging(_:didReceiveRegistration:)`, which is
    /// the only place the FID is handed to the server. Called once the APNs token is set and on every
    /// return to the foreground; without an APNs token (simulator builds without push) nothing is sent.
    func refreshInstallationID() {
        #if canImport(FirebaseMessaging)
        guard firebaseConfigured, apnsTokenSet else { return }
        Messaging.messaging().register { error in
            if let error { NSLog("FindersPush: FCM registration failed: %@", error.localizedDescription) }
        }
        #endif
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        #if canImport(FirebaseMessaging)
        guard firebaseConfigured else { return }
        Messaging.messaging().apnsToken = deviceToken
        apnsTokenSet = true
        // Register now that the FID registration can carry this APNs token.
        refreshInstallationID()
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
        // If the server ever adds `content-available` to its alert pushes, iOS wakes the app here in the
        // background too, and a push the system has just shown for another account is taken down again.
        await FindersNotifications.removeMisdirected()
        guard await FindersNotifications.showDataMessage(userInfo) else { return .noData }
        ChatUnreadStore.shared.notificationArrived()
        return .newData
    }

    // MARK: UNUserNotificationCenterDelegate
    //
    // The completion-handler forms are used on purpose. With the `async` forms Swift answers UIKit from a
    // cooperative thread, and UIKit asserts (`_performBlockAfterCATransactionCommitSynchronizes:`) when the
    // answer to a tap arrives off the main thread while the app is still in the background. 1.0.1 (12)
    // crashed that way on every tap of a notification without a target, i.e. the leave reminder, which
    // returned at once; chat and comment taps hopped to the main actor first and usually got away with it.
    // Both handlers therefore do their work and call the handler on the main actor.

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let recipient = PushRecipient(userInfo: notification.request.content.userInfo)
        Task { @MainActor in
            // Android skips display while logged out or when the push names another account
            // (`recipientUserId`); iOS can only do that here, in the foreground. In the background the
            // system shows an alert push without running the app: see `removeMisdirected`.
            guard PushDeviceRegistrar.shared.allows(recipient) else { completionHandler([]); return }
            // The banner alone would leave the chat tab and icon badges stale until the next foreground return.
            ChatUnreadStore.shared.notificationArrived()
            completionHandler([.banner, .list, .sound])
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let userInfo = response.notification.request.content.userInfo
        let target = response.actionIdentifier == UNNotificationDefaultActionIdentifier ? NotificationTarget(userInfo: userInfo) : nil
        let recipient = PushRecipient(userInfo: userInfo)
        Task { @MainActor in
            // A notification the system showed for another account must not open that account's chat.
            if let target, PushDeviceRegistrar.shared.allows(recipient) { NotificationRouter.shared.open(target: target) }
            await FindersNotifications.removeMisdirected()
            completionHandler()
        }
    }
}

#if canImport(FirebaseMessaging)
extension FindersAppDelegate: MessagingDelegate {
    /// FID registration with FCM finished (or was refreshed): this installation ID is what the server
    /// must store, because the server targets it with `setFid`.
    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistration installationId: String?) {
        guard let installationId else { return }
        Task { @MainActor in PushDeviceRegistrar.shared.onInstallationIDUpdated(installationId) }
    }

    /// FCM no longer knows this installation (explicit unregister or SDK reset): forget it locally so a
    /// stale ID is never re-sent; the next `register` delivers the current one.
    nonisolated func messaging(_ messaging: Messaging, didUnregister installationId: String) {
        Task { @MainActor in PushDeviceRegistrar.shared.onInstallationIDUnregistered(installationId) }
    }
}
#endif
