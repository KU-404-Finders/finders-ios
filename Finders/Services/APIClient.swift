import Foundation
import Combine

enum APIError: LocalizedError {
    case invalidURL, loginRequired, invalidResponse
    // 토큰을 오류 값에 담지 않아 화면 상태와 로그에 노출하지 않는다.
    case suspendedAccount
    case validation(String), server(String, Int), connection(String)
    /// HTTP error whose body carries a field → message map (`errors`), e.g. password reset inputs.
    case invalidFields(String, [String: String], Int)
    /// HTTP 429 with the server's `Retry-After` seconds.
    case rateLimited(String, Int)
    /// The server build does not have this endpoint (a feature that is switched on per deployment).
    case unsupported(String)
    var errorDescription: String? {
        switch self {
        case .invalidURL: return "서버와 연결할 수 없습니다. 잠시 후 다시 시도해주세요."
        case .loginRequired: return "로그인이 필요합니다."
        case .suspendedAccount: return "이용이 정지된 계정입니다."
        case .invalidResponse: return "오류가 발생했습니다."
        case .validation(let message), .server(let message, _), .connection(let message),
             .invalidFields(let message, _, _), .rateLimited(let message, _), .unsupported(let message): return message
        }
    }
    var statusCode: Int? {
        switch self {
        case .server(_, let status), .invalidFields(_, _, let status): return status
        case .rateLimited: return 429
        case .suspendedAccount: return 403
        default: return nil
        }
    }
    var isUnsupported: Bool {
        if case .unsupported = self { return true }
        return false
    }
    var fieldErrors: [String: String] {
        if case .invalidFields(_, let fields, _) = self { return fields }
        return [:]
    }
}

struct APIEnvelope<T: Decodable>: Decodable {
    let success: Bool
    let message: String
    let data: T?
}
struct AuthTokens: Codable { let accessToken: String; let refreshToken: String }
private struct SuspendedLogin: Decodable {
    let suspended: Bool
    let withdrawalToken: String
}
private struct MyItems: Decodable { let count: Int; let items: [FinderItem] }
private struct MatchPayload: Decodable { let status: MatchStatus; let matches: [MatchPayloadItem] }
private struct MatchPayloadItem: Decodable {
    let foundItem: FinderItem?
    let lostItem: FinderItem?
    let locationScore: Double
    let textScore: Double?
    let imageScore: Double?
    let totalScore: Double?
    let weightsCase: String?
}

@MainActor
final class APIClient: ObservableObject {
    // Debug builds talk to the iOS-only local backend (Backend/README.md); Release builds use the
    // same production server as Android RetrofitClient.BASE_URL.
    #if DEBUG
    static let defaultBaseURL = "http://localhost:18081"
    #else
    static let defaultBaseURL = "https://finders.hyungyu.dev"
    #endif
    @Published private(set) var baseURLString: String
    @Published private(set) var hasCredentials = false
    private let session: URLSession
    private let tokenStore: TokenStore
    private var tokens: AuthTokens?
    // 탈퇴 전용 인증은 영속 저장하지 않고 취소·실패·환경 전환 때 폐기한다.
    private var withdrawalToken: String?
    private var refreshTask: Task<AuthTokens, Error>?
    private var environmentVersion = 0
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(baseURL: String? = nil, session: URLSession = .shared, tokenStore: TokenStore = KeychainTokenStore()) {
        let saved = baseURL ?? UserDefaults.standard.string(forKey: "finders.serverURL") ?? Self.defaultBaseURL
        baseURLString = (try? Self.normalizeURL(saved)) ?? Self.defaultBaseURL
        self.session = session
        self.tokenStore = tokenStore
        tokens = try? tokenStore.load(for: baseURLString)
        hasCredentials = tokens != nil
    }

    static func normalizeURL(_ value: String) throws -> String {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: value),
              ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil else { throw APIError.invalidURL }
        return value.replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
    }

    func updateBaseURL(_ value: String) throws {
        let normalized = try Self.normalizeURL(value)
        guard normalized != baseURLString else { return }
        withdrawalToken = nil
        environmentVersion += 1
        refreshTask?.cancel(); refreshTask = nil
        baseURLString = normalized
        UserDefaults.standard.set(normalized, forKey: "finders.serverURL")
        tokens = try tokenStore.load(for: normalized)
        hasCredentials = tokens != nil
    }

    func imageURL(_ value: String?) -> URL? {
        guard let value, !value.isEmpty else { return nil }
        if let url = URL(string: value), url.scheme != nil { return url }
        return URL(string: value, relativeTo: URL(string: baseURLString + "/"))?.absoluteURL
    }

    func login(email: String, password: String) async throws -> UserProfile {
        withdrawalToken = nil
        let result: AuthTokens = try await request("auth/login", method: "POST", json: ["email": email, "password": password], authorize: false)
        try saveTokens(result)
        return try await me()
    }

    func sendVerification(email: String) async throws {
        try await requestVoid("auth/email/send", method: "POST", query: [.init(name: "email", value: email)], authorize: false)
    }

    func signup(email: String, authCode: String, password: String, name: String) async throws {
        try await requestVoid("auth/join", method: "POST", json: ["email": email, "authCode": authCode, "password": password, "name": name], authorize: false)
    }

    func me() async throws -> UserProfile { try await request("users/me", requiresLogin: true) }

    func logout() async throws {
        defer { clearCredentials() }
        if tokens != nil { try await requestVoid("auth/logout", method: "POST", requiresLogin: true) }
    }

    func cancelWithdrawal() { withdrawalToken = nil }

    func withdraw() async throws {
        defer { withdrawalToken = nil }
        if let withdrawalToken {
            // 임시 토큰은 이 요청에만 명시적으로 전달하며 일반 토큰 재발급을 시도하지 않는다.
            _ = try await perform("auth/withdraw", method: "DELETE", query: [], body: nil,
                contentType: "application/json", requiresLogin: false, authorize: false,
                bearerOverride: withdrawalToken)
        } else {
            try await requestVoid("auth/withdraw", method: "DELETE", requiresLogin: true)
        }
        clearCredentials()
    }

    // MARK: Password reset (public endpoints; server docs/android-password-reset.md)

    /// Accepted for registered and unregistered addresses alike; the server never reveals which.
    func requestPasswordReset(email: String) async throws {
        try await requestVoid("auth/password-reset/request", method: "POST", json: ["email": email], authorize: false)
    }

    /// Returns the one-time reset token (10 minutes, single use).
    func verifyPasswordReset(email: String, authCode: String) async throws -> String {
        let result: PasswordResetToken = try await request("auth/password-reset/verify", method: "POST",
            json: ["email": email, "authCode": authCode], authorize: false)
        guard let token = result.resetToken?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty else {
            throw APIError.invalidResponse
        }
        return token
    }

    func confirmPasswordReset(resetToken: String, newPassword: String, newPasswordConfirm: String) async throws {
        try await requestVoid("auth/password-reset/confirm", method: "POST",
            json: ["resetToken": resetToken, "newPassword": newPassword, "newPasswordConfirm": newPasswordConfirm], authorize: false)
    }

    // MARK: Reports and blocks (server PR #52, docs/report-block.md)

    func reportReasons() async throws -> [ReportReasonOption] { try await request("reports/reasons", requiresLogin: true) }

    /// Re-reporting the same post returns the first receipt; the server rejects reports on own posts (400).
    func report(type: ItemType, id: Int64, reason: ReportReason, detail: String? = nil) async throws -> ReportReceipt {
        struct Body: Encodable { let postType: String; let postId: Int64; let reason: String; let detail: String? }
        let trimmed = detail?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (trimmed ?? "").count <= 1000 else { throw APIError.validation("신고 내용은 1000자 이하여야 합니다.") }
        let body = Body(postType: type.rawValue.uppercased(), postId: id, reason: reason.rawValue,
                        detail: trimmed?.isEmpty == false ? trimmed : nil)
        return try await request("reports", method: "POST", body: try encoder.encode(body), requiresLogin: true)
    }

    func myReports(page: Int = 0) async throws -> [ReportReceipt] {
        try await request("reports/me", query: [.init(name: "page", value: String(page))], requiresLogin: true)
    }

    /// `userID` is the post's `userId`, never the post id. Blocking twice succeeds.
    func block(userID: Int64) async throws -> BlockReceipt {
        try await request("users/\(userID)/block", method: "POST", requiresLogin: true)
    }

    func unblock(userID: Int64) async throws {
        try await requestVoid("users/\(userID)/block", method: "DELETE", requiresLogin: true)
    }

    func blockedUsers(page: Int = 0) async throws -> [BlockReceipt] {
        try await request("users/me/blocks", query: [.init(name: "page", value: String(page))], requiresLogin: true)
    }

    // MARK: Admin (server PR #59, docs/admin/README.md) — ADMIN role only; the server answers 403 otherwise.

    private func adminPageQuery(_ page: Int, _ size: Int, extra: [URLQueryItem] = []) -> [URLQueryItem] {
        [URLQueryItem(name: "page", value: String(max(0, page))),
         URLQueryItem(name: "size", value: String(min(100, max(1, size))))] + extra
    }

    func adminDashboard() async throws -> AdminDashboard { try await request("admin/dashboard", requiresLogin: true) }

    /// `status` nil lists every report; the server pages by `page`/`size` (max 100) and returns `hasNext`.
    func adminReports(status: AdminReportStatus? = nil, page: Int = 0, size: Int = 20) async throws -> AdminPage<AdminReport> {
        let extra = status.map { [URLQueryItem(name: "status", value: $0.rawValue)] } ?? []
        return try await request("admin/reports", query: adminPageQuery(page, size, extra: extra), requiresLogin: true)
    }

    func adminReport(id: Int64) async throws -> AdminReport { try await request("admin/reports/\(id)", requiresLogin: true) }

    /// Repeating the same action is a no-op on the server; a different action on a processed report is 409.
    func adminProcessReport(id: Int64, action: AdminReportAction, note: String? = nil) async throws -> AdminReport {
        struct Body: Encodable { let action: String; let note: String? }
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (trimmed ?? "").count <= 1000 else { throw APIError.validation("처리 메모는 1000자 이하여야 합니다.") }
        return try await request("admin/reports/\(id)", method: "PATCH",
            body: try encoder.encode(Body(action: action.rawValue, note: trimmed?.isEmpty == false ? trimmed : nil)), requiresLogin: true)
    }

    func adminUsers(keyword: String? = nil, page: Int = 0, size: Int = 20) async throws -> AdminPage<AdminUser> {
        let trimmed = keyword?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard trimmed.count <= 100 else { throw APIError.validation("검색어는 100자 이하여야 합니다.") }
        let extra = trimmed.isEmpty ? [] : [URLQueryItem(name: "keyword", value: trimmed)]
        return try await request("admin/users", query: adminPageQuery(page, size, extra: extra), requiresLogin: true)
    }

    func adminUser(id: Int64) async throws -> AdminUser { try await request("admin/users/\(id)", requiresLogin: true) }

    /// The server refuses to suspend the caller or another ADMIN (403).
    func adminSetSuspension(userID: Int64, suspended: Bool, reason: String? = nil) async throws -> AdminUser {
        struct Body: Encodable { let suspended: Bool; let reason: String? }
        let trimmed = reason?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (trimmed ?? "").count <= 1000 else { throw APIError.validation("사유는 1000자 이하여야 합니다.") }
        return try await request("admin/users/\(userID)/suspension", method: "PATCH",
            body: try encoder.encode(Body(suspended: suspended, reason: trimmed?.isEmpty == false ? trimmed : nil)), requiresLogin: true)
    }

    /// Includes resolved posts, unlike the public boards.
    func adminPosts(type: ItemType, page: Int = 0, size: Int = 20) async throws -> AdminPage<AdminPost> {
        try await request("admin/posts", query: adminPageQuery(page, size, extra: [URLQueryItem(name: "postType", value: type.rawValue.uppercased())]),
                          requiresLogin: true)
    }

    func adminDeletePost(type: ItemType, id: Int64, note: String? = nil) async throws {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let query = trimmed.isEmpty ? [] : [URLQueryItem(name: "note", value: trimmed)]
        try await requestVoid("admin/posts/\(type.rawValue.uppercased())/\(id)", method: "DELETE", query: query, requiresLogin: true)
    }

    /// Newest first; every report decision, suspension change and admin post deletion leaves one row.
    func adminAuditLogs(page: Int = 0, size: Int = 20) async throws -> AdminPage<AdminAudit> {
        try await request("admin/audit-logs", query: adminPageQuery(page, size), requiresLogin: true)
    }

    // MARK: Notification inbox and settings (server PR #61, docs/notification-inbox.md)

    /// First page: no cursor. Next pages: the first page's `snapshotSequence` plus `nextBeforeSequence`.
    func notifications(limit: Int = 20, snapshot: Int64? = nil, before: Int64? = nil) async throws -> InboxPage {
        guard (snapshot == nil) == (before == nil) else { throw APIError.invalidURL }
        var query = [URLQueryItem(name: "limit", value: String(min(100, max(1, limit))))]
        if let snapshot, let before {
            query.append(.init(name: "snapshotSequence", value: String(snapshot)))
            query.append(.init(name: "beforeSequence", value: String(before)))
        }
        return try await inbox { try await self.request("notifications", query: query, requiresLogin: true) }
    }

    /// Number of chat rooms with unread notifications, not the number of messages.
    func unreadNotificationCount() async throws -> Int {
        struct Count: Decodable { let count: Int }
        let result: Count = try await inbox { try await self.request("notifications/unread-count", requiresLogin: true) }
        return max(0, result.count)
    }

    /// Reads the selected unread group (the whole room up to that row). 404 when the row is not visible.
    func markNotificationRead(id: String) async throws {
        guard UUID(uuidString: id) != nil else { throw APIError.invalidURL }
        try await inbox { try await self.requestVoid("notifications/\(id)/read", method: "PATCH", requiresLogin: true) }
    }

    /// `through` is the `snapshotSequence` the user saw, so notifications created later stay unread.
    @discardableResult
    func markAllNotificationsRead(through: Int64) async throws -> Int {
        struct Updated: Decodable { let updated: Int }
        let body = try encoder.encode(["throughSequence": through])
        let result: Updated = try await inbox {
            try await self.request("notifications/read-all", method: "PATCH", body: body, requiresLogin: true)
        }
        return result.updated
    }

    func notificationSettings() async throws -> NotificationSettings {
        try await inbox { try await self.request("users/me/notification-settings", requiresLogin: true) }
    }

    /// Sends only the changed fields and returns the full settings after the change.
    func updateNotificationSettings(_ patch: NotificationSettingsPatch) async throws -> NotificationSettings {
        let body = try encoder.encode(patch)
        return try await inbox {
            try await self.request("users/me/notification-settings", method: "PATCH", body: body, requiresLogin: true)
        }
    }

    /// A server without the notification mode has no such route: Spring answers 404, and this
    /// server's catch-all handler turns the missing route into HTTP 500 "NoResourceFoundException".
    private func inbox<T>(_ work: () async throws -> T) async throws -> T {
        do { return try await work() }
        catch APIError.server(let message, let status) where status == 404 && message.contains("HTTP 404")
            || status == 500 && message.contains("NoResourceFoundException") {
            throw APIError.unsupported("이 서버는 아직 알림함을 지원하지 않습니다. 서버가 업데이트되면 이용할 수 있습니다.")
        }
    }

    // MARK: Push devices (server PR #53, docs/push-notifications.md)

    /// Registers or refreshes this installation for the logged-in user. The identifier is the Firebase
    /// installation ID, not an FCM registration token.
    func registerPushDevice(installationID: String) async throws {
        let id = installationID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, id.count <= 255 else { throw APIError.validation("설치 식별자가 올바르지 않습니다.") }
        try await requestVoid("users/me/push-devices", method: "PUT",
            json: ["platform": PushDeviceRegistrar.platform, "installationId": id], requiresLogin: true)
    }

    /// Removes only the current user's link to the installation; repeating the call also succeeds.
    func unregisterPushDevice(installationID: String) async throws {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let encoded = installationID.trimmingCharacters(in: .whitespacesAndNewlines)
            .addingPercentEncoding(withAllowedCharacters: allowed), !encoded.isEmpty else { throw APIError.invalidURL }
        try await requestVoid("users/me/push-devices/\(encoded)", method: "DELETE", requiresLogin: true)
    }

    func clearCredentials() {
        withdrawalToken = nil
        environmentVersion += 1
        refreshTask?.cancel(); refreshTask = nil
        tokens = nil; hasCredentials = false
        try? tokenStore.remove(for: baseURLString)
    }

    func items(type: ItemType, buildingName: String? = nil) async throws -> [FinderItem] {
        let query = type == .found && buildingName != nil ? [URLQueryItem(name: "buildingName", value: buildingName)] : []
        let items: [FinderItem] = try await request(type.path, query: query)
        return items.map { var item = $0; item.type = type; return item }
    }

    func item(type: ItemType, id: Int64) async throws -> FinderItem {
        var result: FinderItem = try await request("\(type.path)/\(id)")
        result.type = type
        return result
    }

    func myItems(type: ItemType) async throws -> [FinderItem] {
        let result: MyItems = try await request("users/me/\(type.path)", requiresLogin: true)
        return result.items.map { var item = $0; item.type = type; return item }
    }

    func saveItem(type: ItemType, draft: ItemDraft, imageData: Data?, editingID: Int64? = nil) async throws -> FinderItem {
        try draft.validated(type: type, hasImage: imageData != nil, isEditing: editingID != nil)
        let requestData = try ItemRequestEncoder.encode(type: type, draft: draft)
        let multipart = try MultipartBody(requestJSON: requestData, image: imageData)
        let path = type.path + (editingID.map { "/\($0)" } ?? "")
        var result: FinderItem = try await request(path, method: editingID == nil ? "POST" : "PATCH",
            body: multipart.data, contentType: multipart.contentType, requiresLogin: true)
        result.type = type
        return result
    }

    func deleteItem(type: ItemType, id: Int64) async throws {
        try await requestVoid("\(type.path)/\(id)", method: "DELETE", requiresLogin: true)
    }

    func markReturned(type: ItemType, id: Int64) async throws -> FinderItem {
        var result: FinderItem = try await request("\(type.path)/\(id)/status", method: "PATCH", requiresLogin: true)
        result.type = type
        return result
    }

    func comments(type: ItemType, id: Int64) async throws -> [ItemComment] {
        try await request("\(type.path)/\(id)/comments")
    }

    func addComment(type: ItemType, id: Int64, content: String) async throws -> ItemComment {
        try validateComment(content)
        return try await request("\(type.path)/\(id)/comments", method: "POST", json: ["content": content], requiresLogin: true)
    }

    func updateComment(type: ItemType, id: Int64, commentID: Int64, content: String) async throws -> ItemComment {
        try validateComment(content)
        return try await request("\(type.path)/\(id)/comments/\(commentID)", method: "PATCH", json: ["content": content], requiresLogin: true)
    }

    func deleteComment(type: ItemType, id: Int64, commentID: Int64) async throws {
        try await requestVoid("\(type.path)/\(id)/comments/\(commentID)", method: "DELETE", requiresLogin: true)
    }

    func matches(type: ItemType, id: Int64) async throws -> MatchResult {
        let result: MatchPayload = try await request("\(type.path)/\(id)/matches", acceptsMatchFailure: true)
        let matches = result.matches.compactMap { match -> ItemMatch? in
            guard var item = type == .lost ? match.foundItem : match.lostItem else { return nil }
            item.type = type == .lost ? .found : .lost
            return ItemMatch(item: item, locationScore: match.locationScore, textScore: match.textScore,
                             imageScore: match.imageScore, totalScore: match.totalScore, weightsCase: match.weightsCase)
        }
        return MatchResult(status: result.status, matches: matches)
    }

    /// Cancellation-aware polling. A calculation taking longer than the limit remains visibly calculating.
    func waitForMatches(type: ItemType, id: Int64, attempts: Int = 12) async throws -> MatchResult {
        var result = try await matches(type: type, id: id)
        for _ in 0..<max(0, attempts - 1) where result.status == .calculating {
            try await Task.sleep(nanoseconds: 2_000_000_000)
            result = try await matches(type: type, id: id)
        }
        return result
    }

    func rooms(page: Int = 0) async throws -> [ChatRoom] {
        try await request("chat/rooms", query: [.init(name: "page", value: String(page))], requiresLogin: true)
    }

    /// Single room (server PR #56, `GET /chat/rooms/{id}`): members only, no read-cursor or rejoin side effects.
    func room(id: Int64) async throws -> ChatRoom {
        try await request("chat/rooms/\(id)", requiresLogin: true)
    }

    /// Room for a push notification's id; nil when the room does not exist or the user is not a member
    /// (the server answers 403 for both, 404 on older deployments).
    func findRoom(id: Int64) async throws -> ChatRoom? {
        do { return try await room(id: id) }
        catch let error as APIError where error.statusCode == 403 || error.statusCode == 404 { return nil }
    }

    /// Post-scoped room (postType "LOST"/"FOUND" + postId) or, with both nil, the legacy general room.
    /// The server rejects a request that carries only one of the two values.
    func createRoom(recipientId: Int64, postType: String? = nil, postId: Int64? = nil) async throws -> ChatRoom {
        struct CreateRoom: Encodable { let recipientId: Int64; let postType: String?; let postId: Int64? }
        guard (postType == nil) == (postId == nil) else { throw APIError.invalidURL }
        return try await request("chat/rooms", method: "POST",
            body: try encoder.encode(CreateRoom(recipientId: recipientId, postType: postType, postId: postId)), requiresLogin: true)
    }

    func messages(roomId: Int64, beforeID: Int64? = nil, size: Int = 50) async throws -> [ChatMessage] {
        var query = [URLQueryItem(name: "size", value: String(min(100, max(1, size))))]
        if let beforeID { query.append(.init(name: "beforeId", value: String(beforeID))) }
        let items: [ChatMessage] = try await request("chat/rooms/\(roomId)/messages", query: query, requiresLogin: true)
        return items.sorted { $0.id < $1.id }
    }

    func readState(roomId: Int64) async throws -> ChatReadState {
        try await request("chat/rooms/\(roomId)/read", requiresLogin: true)
    }

    @discardableResult
    func markRead(roomId: Int64, lastReadMessageID: Int64) async throws -> ChatReadReceipt {
        try await request("chat/rooms/\(roomId)/read", method: "PATCH",
            body: try encoder.encode(["lastReadMessageId": lastReadMessageID]), requiresLogin: true)
    }

    func leaveRoom(roomId: Int64) async throws {
        try await requestVoid("chat/rooms/\(roomId)/membership", method: "DELETE", requiresLogin: true)
    }

    func freshAccessToken() async throws -> String {
        guard let tokens else { throw APIError.loginRequired }
        if let expiry = Self.claims(of: tokens.accessToken)?["exp"] as? Double, expiry < Date().timeIntervalSince1970 + 30 {
            return try await refresh().accessToken
        }
        return tokens.accessToken
    }

    /// ID of the signed-in user, read from the token's `user_id` claim (server JwtProvider) so it is
    /// known the moment the app starts, before `/users/me` answers. Nil when logged out or when the
    /// token has no such claim. Used to drop pushes addressed to another account (`PushRecipient`).
    var currentUserID: Int64? {
        guard let tokens, let claims = Self.claims(of: tokens.accessToken) ?? Self.claims(of: tokens.refreshToken) else { return nil }
        if let number = claims["user_id"] as? NSNumber { return number.int64Value }
        return (claims["user_id"] as? String).flatMap(Int64.init)
    }

    /// Payload of a JWT, unverified: the server checks the signature, the app only reads fields.
    private static func claims(of token: String) -> [String: Any]? {
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var payload = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private func saveTokens(_ tokens: AuthTokens) throws {
        try tokenStore.save(tokens, for: baseURLString)
        self.tokens = tokens; hasCredentials = true
    }

    private func refresh() async throws -> AuthTokens {
        if let refreshTask { return try await refreshTask.value }
        guard let tokens else { throw APIError.loginRequired }
        let version = environmentVersion
        let task = Task { @MainActor [weak self] () throws -> AuthTokens in
            guard let self else { throw CancellationError() }
            let result: AuthTokens = try await self.request("auth/reissue", method: "POST", json: ["refreshToken": tokens.refreshToken], authorize: false)
            guard version == self.environmentVersion else { throw CancellationError() }
            try self.saveTokens(result)
            return result
        }
        refreshTask = task
        defer { if version == environmentVersion { refreshTask = nil } }
        do {
            let result = try await task.value
            guard version == environmentVersion else { throw CancellationError() }
            return result
        } catch {
            if version == environmentVersion, let code = (error as? APIError)?.statusCode, [400, 401, 403].contains(code) {
                clearCredentials()
                throw APIError.loginRequired
            }
            throw error
        }
    }

    private func request<T: Decodable>(_ path: String, method: String = "GET", query: [URLQueryItem] = [],
        json: [String: String]? = nil, body: Data? = nil, contentType: String = "application/json",
        requiresLogin: Bool = false, authorize: Bool = true, acceptsMatchFailure: Bool = false) async throws -> T {
        let data = try await perform(path, method: method, query: query, body: try json.map(encoder.encode) ?? body,
                                    contentType: contentType, requiresLogin: requiresLogin, authorize: authorize,
                                    acceptsMatchFailure: acceptsMatchFailure)
        do {
            let envelope = try decoder.decode(APIEnvelope<T>.self, from: data)
            guard envelope.success, let result = envelope.data else { throw APIError.server(envelope.message, 200) }
            return result
        } catch let error as APIError { throw error }
          catch { throw APIError.invalidResponse }
    }

    private func requestVoid(_ path: String, method: String, query: [URLQueryItem] = [], json: [String: String]? = nil,
        requiresLogin: Bool = false, authorize: Bool = true) async throws {
        _ = try await perform(path, method: method, query: query, body: try json.map(encoder.encode),
            contentType: "application/json", requiresLogin: requiresLogin, authorize: authorize)
    }

    private func perform(_ path: String, method: String, query: [URLQueryItem], body: Data?, contentType: String,
        requiresLogin: Bool, authorize: Bool, acceptsMatchFailure: Bool = false, retried: Bool = false, bearerOverride: String? = nil) async throws -> Data {
        let version = environmentVersion
        if requiresLogin && tokens == nil { throw APIError.loginRequired }
        guard var components = URLComponents(string: baseURLString + "/api/v1/" + path) else { throw APIError.invalidURL }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw APIError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = method; request.httpBody = body; request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        // The existing Spring security chain can return 403 for an expired bearer token.
        // Refresh by JWT expiry before REST calls; genuine ownership 403 errors stay forbidden.
        if let bearerOverride {
            request.setValue("Bearer \(bearerOverride)", forHTTPHeaderField: "Authorization")
        } else if authorize, tokens != nil {
            let token = try await freshAccessToken()
            guard version == environmentVersion else { throw CancellationError() }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw APIError.connection("서버와 연결할 수 없습니다. 잠시 후 다시 시도해주세요.")
        }
        guard version == environmentVersion else { throw CancellationError() }
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        if http.statusCode == 401, authorize, tokens != nil, !retried {
            // Another request may already have refreshed while this request was in flight.
            if request.value(forHTTPHeaderField: "Authorization") == tokens.map({ "Bearer \($0.accessToken)" }) {
                _ = try await refresh()
            }
            return try await perform(path, method: method, query: query, body: body, contentType: contentType,
                requiresLogin: requiresLogin, authorize: authorize, acceptsMatchFailure: acceptsMatchFailure, retried: true)
        }
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let isFailedMatch = acceptsMatchFailure && http.statusCode == 503 && object?["success"] as? Bool == true
            && (object?["data"] as? [String: Any])?["status"] as? String == "FAILED"
        guard (200..<300).contains(http.statusCode) || isFailedMatch else {
            if path == "auth/login", method == "POST", http.statusCode == 403,
               let envelope = try? decoder.decode(APIEnvelope<SuspendedLogin>.self, from: data),
               !envelope.success, let suspended = envelope.data, suspended.suspended,
               !suspended.withdrawalToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                clearCredentials()
                withdrawalToken = suspended.withdrawalToken
                throw APIError.suspendedAccount
            }
            if http.statusCode == 401, authorize { clearCredentials(); throw APIError.loginRequired }
            let message = object?["message"] as? String ?? (http.statusCode == 403 ? "요청을 처리할 수 없습니다." : "요청을 처리할 수 없습니다. (HTTP \(http.statusCode))")
            if let errors = object?["errors"] as? [String: String], !errors.isEmpty {
                throw APIError.invalidFields(errors.sorted { $0.key < $1.key }.map(\.value).joined(separator: "\n"), errors, http.statusCode)
            }
            if http.statusCode == 429 {
                let retryAfter = Int(http.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespaces) ?? "") ?? 60
                throw APIError.rateLimited(message, max(1, retryAfter))
            }
            throw APIError.server(message, http.statusCode)
        }
        if let success = object?["success"] as? Bool, !success {
            throw APIError.server(object?["message"] as? String ?? "요청을 처리할 수 없습니다.", http.statusCode)
        }
        return data
    }

    private func validateComment(_ content: String) throws {
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, content.count <= 1000 else {
            throw APIError.validation("댓글은 1자 이상 1000자 이하여야 합니다.")
        }
    }
}

enum ItemRequestEncoder {
    static func encode(type: ItemType, draft: ItemDraft) throws -> Data {
        var request: [String: Any] = ["title": draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
                                      "kind": draft.kind, "content": draft.content.trimmingCharacters(in: .whitespacesAndNewlines)]
        if type == .found {
            request["location"] = draft.locationType == .indoor
                ? ["type": "INDOOR", "buildingName": draft.buildingName, "floor": draft.floor]
                : ["type": "OUTDOOR", "latitude": draft.latitude, "longitude": draft.longitude]
        } else {
            request["indoorSpots"] = draft.indoorSpots.map { ["buildingName": $0.buildingName, "floor": $0.floor] as [String: Any] }
            request["outdoorPoints"] = draft.outdoorPoints.map { ["latitude": $0.latitude, "longitude": $0.longitude] }
        }
        return try JSONSerialization.data(withJSONObject: request, options: [.sortedKeys])
    }
}

struct MultipartBody {
    let data: Data
    let contentType: String
    init(requestJSON: Data, image: Data?, boundary: String = "Finders-\(UUID().uuidString)") throws {
        var body = Data()
        func append(_ string: String) { body.append(Data(string.utf8)) }
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"request\"\r\nContent-Type: application/json; charset=utf-8\r\n\r\n")
        body.append(requestJSON); append("\r\n")
        if let image {
            guard !image.isEmpty, image.count <= 10 * 1024 * 1024 else { throw APIError.validation("이미지는 최대 10MB까지 등록할 수 있습니다.") }
            let mime: String, ext: String
            if image.starts(with: [0xFF, 0xD8, 0xFF]) { mime = "image/jpeg"; ext = "jpg" }
            else if image.starts(with: [0x89, 0x50, 0x4E, 0x47]) { mime = "image/png"; ext = "png" }
            else if image.count > 12, String(data: image.prefix(4), encoding: .ascii) == "RIFF",
                    String(data: image[8..<12], encoding: .ascii) == "WEBP" { mime = "image/webp"; ext = "webp" }
            else { throw APIError.validation("JPEG, PNG, WEBP 이미지만 등록할 수 있습니다.") }
            append("--\(boundary)\r\nContent-Disposition: form-data; name=\"image\"; filename=\"photo.\(ext)\"\r\nContent-Type: \(mime)\r\n\r\n")
            body.append(image); append("\r\n")
        }
        append("--\(boundary)--\r\n")
        data = body; contentType = "multipart/form-data; boundary=\(boundary)"
    }
}
