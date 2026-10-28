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
        user = try await client.login(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
        isDemo = false; errorMessage = nil
    }

    func refreshProfile() async throws { user = try await client.me() }

    func logout() async {
        if !isDemo {
            do { try await client.logout() }
            catch { errorMessage = error.localizedDescription }
        }
        user = nil; isDemo = false
    }

    func withdraw() async throws {
        try await client.withdraw()
        user = nil; isDemo = false
    }

    func enterDemo() { hasAttemptedRestore = true; isDemo = true; user = DemoContent.user; errorMessage = nil }
    func leaveDemo() { isDemo = false; user = nil; errorMessage = nil }

    func changeServer(_ value: String) throws {
        try client.updateBaseURL(value)
        isDemo = false; user = nil; errorMessage = nil
    }
}
