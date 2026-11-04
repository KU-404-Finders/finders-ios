import Foundation

/// Keeps the Firebase installation ID and links it to the logged-in user on the server.
/// Mirrors Android PushDeviceManager.kt; the contract is server docs/push-notifications.md:
/// `PUT /api/v1/users/me/push-devices {platform, installationId}` and `DELETE .../{installationId}`.
/// Foundation-only so the contract tests can compile it; Firebase glue lives in Finders/Notifications.
@MainActor
final class PushDeviceRegistrar {
    static let shared = PushDeviceRegistrar()
    static let platform = "IOS"
    /// Server PR #54 (2026-11-04) accepts `platform: IOS` and sends APNs alerts, so registration is on.
    /// It only ever fires once Firebase is configured (GoogleService-Info.plist) and FCM registration has
    /// completed, so builds without Firebase never call the server. Existing production databases need
    /// `deploy/sql/20261104-ios-push-platform.sql` before the first IOS row can be stored.
    static let serverSyncEnabled = true
    private static let storageKey = "finders.push.installationId"

    private let defaults: UserDefaults
    private weak var api: APIClient?
    private var sessionClosed = false
    private var inFlight: Task<Void, Never>?
    private(set) var installationID: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        installationID = defaults.string(forKey: Self.storageKey)
    }

    /// AppSession hands over its client; the registrar never owns credentials.
    func attach(api: APIClient) { self.api = api }

    var isLoggedIn: Bool { api?.hasCredentials ?? false }

    /// Called whenever Firebase reports an installation ID (app start, foreground, ID rotation).
    func onInstallationIDUpdated(_ value: String) {
        let id = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, id.count <= 255 else { return }
        installationID = id
        defaults.set(id, forKey: Self.storageKey)
        syncIfLoggedIn()
    }

    func onLoginSucceeded() {
        sessionClosed = false
        syncIfLoggedIn()
    }

    /// Registers the current installation; requests are serialized like Android's mutex.
    func syncIfLoggedIn() {
        guard Self.serverSyncEnabled, !sessionClosed, let id = installationID, let api, api.hasCredentials else { return }
        let previous = inFlight
        inFlight = Task { [weak self, weak api] in
            await previous?.value
            guard let self, let api, !self.sessionClosed, api.hasCredentials else { return }
            do { try await api.registerPushDevice(installationID: id) }
            catch is CancellationError {}
            catch { NSLog("FindersPush: device registration failed") }
        }
    }

    /// Runs before the JWT is discarded, bounded so a slow server cannot stall logout (Android: 4 s).
    func unregisterBeforeLogout(timeout: Duration = .seconds(4)) async {
        sessionClosed = true
        guard Self.serverSyncEnabled, let id = installationID, let api, api.hasCredentials else { return }
        await inFlight?.value
        let work = Task { try await api.unregisterPushDevice(installationID: id) }
        let timer = Task { try await Task.sleep(for: timeout); work.cancel() }
        _ = try? await work.value
        timer.cancel()
    }
}
