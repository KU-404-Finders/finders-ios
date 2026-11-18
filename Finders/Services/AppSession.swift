import Foundation
import Combine

@MainActor
final class AppSession: ObservableObject {
    let client: APIClient
    @Published private(set) var user: UserProfile?
    @Published private(set) var isDemo = false
    @Published private(set) var isRestoring = false
    @Published var errorMessage: String?
    var isAuthenticated: Bool { user != nil && !isDemo }
    private var credentialObserver: AnyCancellable?
    private var hasAttemptedRestore = false

    init(client: APIClient? = nil) {
        self.client = client ?? APIClient()
        PushDeviceRegistrar.shared.attach(api: self.client)
        credentialObserver = self.client.$hasCredentials.sink { [weak self] available in
            guard !available else { return }
            // Publish after APIClient's willSet notification has completed.
            Task { @MainActor [weak self] in
                guard let self, !self.client.hasCredentials, !self.isDemo else { return }
                self.user = nil
            }
        }
    }

    func restore() async {
        guard !hasAttemptedRestore, !isRestoring else { return }
        hasAttemptedRestore = true
        guard !isDemo, client.hasCredentials else { return }
        isRestoring = true
        defer { isRestoring = false }
        do {
            let restoredUser = try await client.me()
            guard !isDemo else { return }
            user = restoredUser; errorMessage = nil
        }
        catch is CancellationError {}
        catch { errorMessage = error.localizedDescription }
    }

    func login(email: String, password: String) async throws {
        do {
            user = try await client.login(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
        } catch APIError.suspendedAccount {
            user = nil; isDemo = false; errorMessage = nil
            throw APIError.suspendedAccount
        }
        isDemo = false; errorMessage = nil
        // Android LoginViewModel: link this device's Firebase installation to the signed-in user.
        PushDeviceRegistrar.shared.onLoginSucceeded()
    }

    func refreshProfile() async throws { user = try await client.me() }

    func logout() async {
        if !isDemo {
            // Unlink the device while the JWT is still valid; the server also drops tokens on withdrawal.
            await PushDeviceRegistrar.shared.unregisterBeforeLogout()
            do { try await client.logout() }
            catch { errorMessage = error.localizedDescription }
        }
        user = nil; isDemo = false
    }

    func cancelWithdrawal() { client.cancelWithdrawal() }

    func withdraw() async throws {
        // 기기 연결 삭제는 서버의 탈퇴 트랜잭션에 맡긴다.
        try await client.withdraw()
        PushDeviceRegistrar.shared.onSessionClosed()
        user = nil; isDemo = false; errorMessage = nil
    }

    func enterDemo() { hasAttemptedRestore = true; isDemo = true; user = DemoContent.user; errorMessage = nil }
    func leaveDemo() { isDemo = false; user = nil; errorMessage = nil }

    func changeServer(_ value: String) throws {
        try client.updateBaseURL(value)
        isDemo = false; user = nil; errorMessage = nil
    }
}
