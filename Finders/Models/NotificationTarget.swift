import Foundation

/// Where a push notification tap lands. Mirrors Android NotificationTarget.kt: the FCM data keys
/// `type`, `roomId`, `postId` and `postType` decide the screen; `COMMENT` and `MATCH` open the post
/// like `POST` but keep their own notification slot.
enum NotificationTarget: Equatable, Hashable {
    case chat(roomID: Int64)
    case post(postID: Int64, postType: ItemType)

    init?(type: String?, roomId: String?, postId: String?, postType: String?) {
        switch type?.uppercased() {
        case "CHAT":
            guard let id = roomId.flatMap(Int64.init), id > 0 else { return nil }
            self = .chat(roomID: id)
        case "POST", "COMMENT", "MATCH":
            guard let id = postId.flatMap(Int64.init), id > 0,
                  let kind = postType.flatMap({ ItemType(rawValue: $0.lowercased()) }) else { return nil }
            self = .post(postID: id, postType: kind)
        default:
            return nil
        }
    }

    /// Remote payloads carry strings; local notifications we create carry the same keys.
    init?(userInfo: [AnyHashable: Any]) {
        func string(_ key: String) -> String? {
            if let value = userInfo[key] as? String { return value }
            if let number = userInfo[key] as? NSNumber { return number.stringValue }
            return nil
        }
        self.init(type: string("type"), roomId: string("roomId"), postId: string("postId"), postType: string("postType"))
    }

    /// Android FindersNotificationHelper: one slot per chat room, and per post for each of
    /// comment, match and plain post notifications, so a newer notification replaces the older one.
    func tag(kind: String?) -> String {
        switch self {
        case .chat(let roomID):
            return "CHAT_\(roomID)"
        case .post(let postID, let postType):
            let prefix: String
            switch kind?.uppercased() {
            case "COMMENT": prefix = "COMMENT"
            case "MATCH": prefix = "MATCH"
            default: prefix = "POST"
            }
            return "\(prefix)_\(postType.rawValue.uppercased())_\(postID)"
        }
    }

    /// Keys written into locally created notifications (Android NotificationTarget.putInto).
    var userInfo: [String: String] {
        switch self {
        case .chat(let roomID):
            return ["type": "CHAT", "roomId": String(roomID)]
        case .post(let postID, let postType):
            return ["type": "POST", "postId": String(postID), "postType": postType.rawValue.uppercased()]
        }
    }
}

/// Whom a push names as its receiver. Server PR #67 (2026-11-27) adds `recipientUserId` to chat
/// pushes: one that was already on its way when the account on this device changed must not be shown
/// to the next account. Comment and match pushes, and older servers, carry no such key.
enum PushRecipient: Equatable, Sendable {
    /// No `recipientUserId` in the payload, so there is nothing to compare.
    case unaddressed
    case user(Int64)
    /// The key is there but is not a positive number; never shown, because the receiver is unknown.
    case unreadable

    static let key = "recipientUserId"

    init(userInfo: [AnyHashable: Any]) {
        guard let raw = userInfo[Self.key] else { self = .unaddressed; return }
        let text = (raw as? String) ?? (raw as? NSNumber)?.stringValue
        if let id = text.flatMap({ Int64($0.trimmingCharacters(in: .whitespaces)) }), id > 0 { self = .user(id) }
        else { self = .unreadable }
    }

    /// Nothing is shown while logged out (Android does the same), and an addressed push only to the
    /// user it names. `currentUserID` is nil when the token carries no `user_id`; the push is then
    /// shown, since "unknown" is not "someone else" and hiding it would drop the user's own messages.
    func allows(loggedIn: Bool, currentUserID: Int64?) -> Bool {
        guard loggedIn else { return false }
        switch self {
        case .unaddressed: return true
        case .unreadable: return false
        case .user(let id): return currentUserID.map { $0 == id } ?? true
        }
    }

    /// Left in Notification Center for an account that is no longer the one signed in here.
    func isMisdirected(loggedIn: Bool, currentUserID: Int64?) -> Bool {
        self != .unaddressed && !allows(loggedIn: loggedIn, currentUserID: currentUserID)
    }
}

extension Notification.Name {
    /// Posted after a report or block succeeds so lists drop the hidden author's posts.
    static let findersModerationChanged = Notification.Name("kr.ac.konkuk.finders.moderationChanged")
}
