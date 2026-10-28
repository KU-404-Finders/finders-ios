import Foundation

/// Exercises the real isolated local Docker server; never accepts a remote address.
@main
struct IntegrationSmoke {
    @MainActor
    static func main() async throws {
        let baseURL = "http://localhost:18081"
        let store = SmokeTokenStore()
        let api = APIClient(baseURL: baseURL, tokenStore: store)
        let user = try await api.login(email: "ios.demo@konkuk.ac.kr", password: "Finders2026")
        guard user.email == "ios.demo@konkuk.ac.kr" else { throw SmokeFailure(message: "Unexpected demo account") }
        let found = try await api.items(type: .found)
        let lost = try await api.items(type: .lost)
        guard !found.isEmpty, !lost.isEmpty else { throw SmokeFailure(message: "Seed fixtures missing") }
        let detail = try await api.item(type: .found, id: found[0].id)
        guard detail.userId != nil else { throw SmokeFailure(message: "Detail author missing") }
        _ = try await api.myItems(type: .lost)
        _ = try await api.matches(type: .found, id: found[0].id)
        print("PASS: native API login, profile, feeds, detail, my posts and matching")

        var created: [(ItemType, Int64)] = []
        do {
            for type in ItemType.allCases {
                var draft = ItemDraft()
                draft.title = "iOS 자동 검증 \(UUID().uuidString.prefix(8))"
                draft.kind = "전자기기"
                draft.content = "Swift 네이티브 API 계약 검증용 게시글입니다. 검증 후 자동 삭제합니다."
                draft.buildingName = "공학관"; draft.floor = 2
                draft.indoorSpots = [IndoorSpot(buildingName: "공학관", floor: 2)]
                let image = type == .found ? try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])) : nil
                let item = try await api.saveItem(type: type, draft: draft, imageData: image)
                created.append((type, item.id))
                guard item.type == type, item.userId == user.id else { throw SmokeFailure(message: "Created item contract mismatch") }
                draft.title += " 수정"
                let updated = try await api.saveItem(type: type, draft: draft, imageData: nil, editingID: item.id)
                guard updated.title == draft.title else { throw SmokeFailure(message: "Update not persisted") }
                let comment = try await api.addComment(type: type, id: item.id, content: "iOS 댓글 검증입니다.")
                _ = try await api.updateComment(type: type, id: item.id, commentID: comment.id, content: "수정된 iOS 댓글 검증입니다.")
                let comments = try await api.comments(type: type, id: item.id)
                guard comments.contains(where: { $0.id == comment.id && $0.content.hasPrefix("수정된") }) else {
                    throw SmokeFailure(message: "Comment update missing")
                }
                try await api.deleteComment(type: type, id: item.id, commentID: comment.id)
                let returned = try await api.markReturned(type: type, id: item.id)
                guard returned.isReturned else { throw SmokeFailure(message: "Returned status not persisted") }
                print("PASS: \(type.rawValue) native multipart create/update, comment CRUD, returned status")
            }
            for (type, id) in created { try await api.deleteItem(type: type, id: id) }
            created = []
        } catch {
            for (type, id) in created { try? await api.deleteItem(type: type, id: id) }
            throw error
        }

        let room = try await api.createRoom(recipientId: 2)
        let chat = ChatClient(api: api)
        defer { chat.disconnect() }
        await chat.connect(roomID: room.id)
        for _ in 0..<60 {
            if chat.isConnected { break }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        guard chat.isConnected else { throw SmokeFailure(message: chat.errorMessage ?? "STOMP connection did not finish") }
        let content = "[iOS 개발 검증] Swift 실시간 채팅 연결과 서버 저장을 확인했어요."
        try await chat.send(content)
        let persisted = try await api.messages(roomId: room.id)
        guard persisted.last?.content == content else { throw SmokeFailure(message: "Server did not persist native STOMP message") }
        if let last = persisted.last { try await api.markRead(roomId: room.id, lastReadMessageID: last.id) }
        _ = try await api.readState(roomId: room.id)
        print("PASS: native URLSession WebSocket STOMP connect, subscription, persisted send echo and read state")
        print("PASS: local Docker integration; temporary posts/comments removed")
    }
}

private struct SmokeFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
private final class SmokeTokenStore: TokenStore {
    private var values: [String: AuthTokens] = [:]
    func load(for server: String) throws -> AuthTokens? { values[server] }
    func save(_ tokens: AuthTokens, for server: String) throws { values[server] = tokens }
    func remove(for server: String) throws { values.removeValue(forKey: server) }
}
