import Foundation
import Combine

/// Unread chat total for the tab badge, summed from the first page of `GET /chat/rooms`
/// (`unreadMessageCount`, server PR #56). The server has no separate total endpoint.
@MainActor
final class ChatUnreadStore: ObservableObject {
    static let shared = ChatUnreadStore()

    @Published private(set) var total = 0
    private var refreshTask: Task<Void, Never>?

    /// Called by the chat list whenever it has a fresh page 0.
    func apply(rooms: [ChatRoom]) {
        total = rooms.reduce(0) { $0 + $1.unreadTotal }
    }

    func clear() {
        refreshTask?.cancel()
        total = 0
    }

    /// Refreshes from the server; overlapping calls collapse into the latest one.
    func refresh(using api: APIClient) {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            guard let rooms = try? await api.rooms(page: 0), !Task.isCancelled else { return }
            self?.apply(rooms: rooms)
        }
    }
}
