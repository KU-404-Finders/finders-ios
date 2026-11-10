import Foundation
import Combine
import UserNotifications

/// Unread chat total for the tab badge, summed from the first page of `GET /chat/rooms`
/// (`unreadMessageCount`, server PR #56). The server has no separate total endpoint.
/// The same total is mirrored to the app icon badge; while the app is closed the server's
/// APNs `aps.badge` keeps the icon current, and the next refresh here reconciles it.
@MainActor
final class ChatUnreadStore: ObservableObject {
    static let shared = ChatUnreadStore()

    @Published private(set) var total = 0 {
        didSet { if total != oldValue { syncIconBadge() } }
    }
    /// Incremented when a chat notification arrives while the app is running, so open screens reload.
    @Published private(set) var arrivals = 0
    /// Chat rooms with unread inbox notifications (server PR #61), shown on the bell in the top bars.
    @Published private(set) var inboxUnread = 0
    private weak var api: APIClient?
    private var refreshTask: Task<Void, Never>?
    private var inboxTask: Task<Void, Never>?
    /// False once the server said it has no inbox, so later refreshes do not keep asking it.
    private var inboxSupported = true

    /// Called by the chat list whenever it has a fresh page 0.
    func apply(rooms: [ChatRoom]) {
        total = rooms.reduce(0) { $0 + $1.unreadTotal }
        refreshInbox()
    }

    /// Re-reads the bell count; also called by the inbox after it marks rows read.
    func refreshInbox() {
        guard let api, inboxSupported else { return }
        inboxTask?.cancel()
        inboxTask = Task { [weak self] in
            do {
                let count = try await api.unreadNotificationCount()
                guard !Task.isCancelled else { return }
                self?.inboxUnread = count
            } catch let error as APIError where error.isUnsupported {
                self?.inboxSupported = false; self?.inboxUnread = 0
            } catch {}
        }
    }

    /// Logged out: no client to refresh with, nothing unread to show.
    func clear() {
        refreshTask?.cancel(); inboxTask?.cancel()
        api = nil
        total = 0; inboxUnread = 0; inboxSupported = true
    }

    /// Refreshes from the server; overlapping calls collapse into the latest one.
    func refresh(using api: APIClient) {
        self.api = api
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            guard let rooms = try? await api.rooms(page: 0), !Task.isCancelled else { return }
            self?.apply(rooms: rooms)
        }
    }

    /// A push arrived while the app was running (banner shown or data message displayed):
    /// re-read the unread counts instead of waiting for the next foreground return.
    func notificationArrived() {
        guard let api else { return }
        arrivals &+= 1
        refresh(using: api)
    }

    private func syncIconBadge() {
        let count = total
        Task { try? await UNUserNotificationCenter.current().setBadgeCount(count) }
    }
}
