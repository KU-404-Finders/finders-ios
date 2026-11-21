import Foundation

// Server PR #61 (2026-11-10, docs/notification-inbox.md): the inbox and settings API exists only when the
// server runs with FINDERS_NOTIFICATIONS_ENABLED=true. PR #63 (2026-11-18) adds comment notifications.

/// `NotificationInbox.Item`. Unread notifications of one chat room arrive as a single row whose
/// `body`/`messageId` belong to the newest message; read rows stay separate. A comment on the
/// user's own post is one row per comment: the chat fields are null and `postType`, `postId` and
/// `commentId` name the post.
struct InboxNotification: Decodable, Identifiable, Hashable {
    let id: String              // UUID
    let type: String            // CHAT or COMMENT; similar-post notifications are a later server stage
    let roomId: Int64?
    let messageId: Int64?
    let title: String?
    let body: String?
    let sequence: Int64
    let createdAt: String?      // Instant
    let readAt: String?         // Instant, null while unread
    let unreadMessages: Int64?
    let postType: String?       // LOST or FOUND, comment rows only
    let postId: Int64?
    let commentId: Int64?

    var isUnread: Bool { readAt == nil }
    var titleLabel: String { title.nonBlank ?? "새 알림" }
    var bodyLabel: String { body.nonBlank ?? "" }
    /// "새 메시지 3개" when one row stands for several unread messages.
    var unreadLabel: String? {
        guard isUnread, let count = unreadMessages, count > 1 else { return nil }
        return "새 메시지 \(count > 99 ? "99+" : String(count))개"
    }
    var timeLabel: String { createdAt.map(ServerDate.relative) ?? "" }
    /// Screen the row opens, by the same rule as a push tap: the chat room, or the post a comment
    /// was written on. Nil when the row names no usable target.
    var target: NotificationTarget? {
        NotificationTarget(type: type, roomId: roomId.map { String($0) }, postId: postId.map { String($0) }, postType: postType)
    }
    var symbolName: String {
        switch type.uppercased() {
        case "CHAT": return "bubble.left.fill"
        case "COMMENT": return "text.bubble.fill"
        case "MATCH", "SIMILAR_ITEM": return "sparkles"
        default: return "bell.fill"
        }
    }
}

/// `NotificationInbox.Page`. Keep `snapshotSequence` from the first page and send it with
/// `beforeSequence = nextBeforeSequence` for the next one; a nil `nextBeforeSequence` is the last page.
struct InboxPage: Decodable {
    let items: [InboxNotification]
    let snapshotSequence: Int64
    let nextBeforeSequence: Int64?
}

/// `GET /users/me/notification-settings`. Times are `HH:mm:ss` wall-clock values in `timeZone`.
struct NotificationSettings: Decodable, Equatable {
    var chatEnabled: Bool
    var commentEnabled: Bool
    var similarItemEnabled: Bool
    var similarityThreshold: Double
    var quietHours: QuietHours

    struct QuietHours: Decodable, Equatable {
        var enabled: Bool
        var start: String
        var end: String
        var timeZone: String
    }

    /// Hundredths, the precision the server stores (0.01...1.00, two decimals).
    var thresholdPercent: Int { Int((similarityThreshold * 100).rounded()) }

    /// Only the fields that differ from `self`; nil when nothing changed. A quiet-hours change always
    /// carries `timeZone` so the times mean the clock the user is looking at.
    func patch(to next: NotificationSettings, timeZone: String) -> NotificationSettingsPatch? {
        var patch = NotificationSettingsPatch()
        if next.chatEnabled != chatEnabled { patch.chatEnabled = next.chatEnabled }
        if next.commentEnabled != commentEnabled { patch.commentEnabled = next.commentEnabled }
        if next.similarItemEnabled != similarItemEnabled { patch.similarItemEnabled = next.similarItemEnabled }
        if next.thresholdPercent != thresholdPercent { patch.similarityThreshold = Decimal(next.thresholdPercent) / 100 }
        let before = quietHours, after = next.quietHours
        let timesChanged = QuietTime.minutes(before.start) != QuietTime.minutes(after.start)
            || QuietTime.minutes(before.end) != QuietTime.minutes(after.end)
        if before.enabled != after.enabled || timesChanged {
            var quiet = NotificationSettingsPatch.Quiet()
            if before.enabled != after.enabled { quiet.enabled = after.enabled }
            if timesChanged {
                quiet.start = QuietTime.minutes(after.start).map(QuietTime.string)
                quiet.end = QuietTime.minutes(after.end).map(QuietTime.string)
            }
            quiet.timeZone = timeZone
            patch.quietHours = quiet
        }
        return patch == NotificationSettingsPatch() ? nil : patch
    }
}

/// `NotificationPreferences.Patch`: omitted fields keep their stored value.
struct NotificationSettingsPatch: Encodable, Equatable {
    var chatEnabled: Bool?
    var commentEnabled: Bool?
    var similarItemEnabled: Bool?
    var similarityThreshold: Decimal?
    var quietHours: Quiet?

    struct Quiet: Encodable, Equatable {
        var enabled: Bool?
        var start: String?
        var end: String?
        var timeZone: String?
    }
}

/// Quiet-hours clock values. The server accepts `HH:mm` and `HH:mm:ss` and answers `HH:mm:ss`.
enum QuietTime {
    static func minutes(_ value: String) -> Int? {
        let parts = value.split(separator: ":").map { Int($0) }
        guard parts.count >= 2, let hour = parts[0], let minute = parts[1],
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return hour * 60 + minute
    }
    static func string(minutes: Int) -> String {
        let value = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d:00", value / 60, value % 60)
    }
}

/// Notifications the user deleted from the inbox. The server (PR #61) can only mark notifications
/// read, so a deletion is remembered per account on this device and the rows are filtered out here;
/// another device or a reinstall shows them again. Spans are `(from, through]` in the per-user
/// `sequence`; a nil `roomId` matches any row.
struct InboxDeletions {
    struct Span: Codable, Equatable {
        let roomId: Int64?
        let from: Int64
        let through: Int64
    }
    private struct State: Codable {
        var clearedThrough: Int64 = 0
        var spans: [Span] = []
    }
    static let maxSpans = 500
    private let key: String
    private let defaults: UserDefaults

    init(accountID: Int64, defaults: UserDefaults = .standard) {
        key = "finders.inboxDeletions.\(accountID)"
        self.defaults = defaults
    }

    private var state: State {
        get { defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State() }
        nonmutating set { defaults.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }

    /// Everything up to this sequence was removed by "전체 삭제".
    var clearedThrough: Int64 { state.clearedThrough }

    func visible(_ items: [InboxNotification]) -> [InboxNotification] {
        let state = state
        return items.filter { item in
            guard item.sequence > state.clearedThrough else { return false }
            return !state.spans.contains { span in
                (span.roomId == nil || span.roomId == item.roomId) && item.sequence > span.from && item.sequence <= span.through
            }
        }
    }

    /// An unread row stands for every unread notification of its room, which the server lists one by
    /// one once they are read. The span therefore reaches down to the newest read row of that room
    /// among `loaded`, so the whole group stays hidden and older history rows stay visible.
    func delete(_ item: InboxNotification, among loaded: [InboxNotification]) {
        var state = state
        if item.isUnread, let room = item.roomId {
            let newestRead = loaded.filter { $0.roomId == room && !$0.isUnread && $0.sequence < item.sequence }.map(\.sequence).max() ?? 0
            state.spans.append(Span(roomId: room, from: max(newestRead, state.clearedThrough), through: item.sequence))
        } else {
            state.spans.append(Span(roomId: nil, from: item.sequence - 1, through: item.sequence))
        }
        if state.spans.count > Self.maxSpans { state.spans.removeFirst(state.spans.count - Self.maxSpans) }
        self.state = state
    }

    /// `through` is the snapshot the user was looking at, so later notifications still appear.
    func deleteAll(through: Int64) {
        var state = state
        state.clearedThrough = max(state.clearedThrough, through)
        state.spans.removeAll { $0.through <= state.clearedThrough }
        self.state = state
    }
}
