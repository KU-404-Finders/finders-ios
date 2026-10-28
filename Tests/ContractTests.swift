import Foundation

/// Run on macOS without a simulator: Tests/run-contract-tests.sh
@main
struct ContractTests {
    @MainActor
    static func main() async throws {
        try modelContracts()
        try requestContracts()
        try frameContracts()
        try campusMapContracts()
        try await transportContracts()
        print("PASS: model decoding, location JSON, multipart, STOMP fragmentation, campus map boundaries, API errors, refresh, and chat history contracts")
    }

    static func expect(_ condition: @autoclosure () -> Bool, _ description: String) throws {
        guard condition() else { throw TestFailure(description: description) }
    }

    static func modelContracts() throws {
        let summary = Data(#"{"id":42,"title":"지갑을 찾습니다","kind":"지갑","imageUrl":null,"itemStatus":"SEARCHING","createdAt":"2026-10-08T10:00:00"}"#.utf8)
        let item = try JSONDecoder().decode(FinderItem.self, from: summary)
        try expect(item.id == 42 && item.indoorSpots.isEmpty && item.content.isEmpty, "List summaries must decode without detail-only fields")
        try expect(item.matches(query: "지갑"), "Client search must support Korean")
        try expect(ItemCategory.canonical("이어폰") == "전자기기" && ItemCategory.canonical("텀블러") == "텀블러/컵", "Existing arbitrary server kinds remain filterable")
        let detail = Data(#"{"id":1,"title":"우산 습득","kind":"우산","content":"검은 우산입니다","userId":3,"userName":"김건국","imageUrl":"/uploads/photo.jpg","itemStatus":"RETURNED","locationType":"INDOOR","buildingName":"공학관","floor":-1,"associatedBuildingNames":["공학관"],"createdAt":"2026-10-08T10:00:00.123456"}"#.utf8)
        let found = try JSONDecoder().decode(FinderItem.self, from: detail)
        try expect(found.isReturned && found.locationLabel == "공학관 B1층", "Returned status and basement labels")
        let local = ServerDate.parse("2026-10-08T10:00:00.123456")
        let utc = ServerDate.parse("2026-10-08T01:00:00Z")
        try expect(local == utc && local != nil, "LocalDateTime is interpreted in Korea, Instant in UTC")
        // Chat rooms: pre-PR#49 rows carry only four fields; post-scoped rows add previews (server docs/chat-stomp.md).
        let legacyRoom = try JSONDecoder().decode(ChatRoom.self, from: Data(#"{"id":1,"creatorId":1,"recipientId":2,"createdAt":"2026-10-24T08:00:00Z"}"#.utf8))
        try expect(legacyRoom.displayTitle == "채팅방 #1" && legacyRoom.previewText == "아직 메시지가 없습니다." && legacyRoom.activityAt == "2026-10-24T08:00:00Z",
                   "Legacy rooms keep Android's fallback title, preview, and createdAt time")
        let postRoom = try JSONDecoder().decode(ChatRoom.self, from: Data(#"{"id":2,"creatorId":1,"recipientId":2,"createdAt":"2026-10-24T08:00:00Z","postType":"FOUND","postId":10,"postTitle":"도서관에서 지갑을 주웠습니다","roomName":"도서관에서 지갑을 주웠습니다","lastMessageId":7,"lastMessage":"지갑 색상이 어떻게 되나요?","lastMessageAt":"2026-10-24T08:10:00Z","lastMessageSenderId":1}"#.utf8))
        try expect(postRoom.displayTitle == "도서관에서 지갑을 주웠습니다" && postRoom.previewText == "지갑 색상이 어떻게 되나요?" && postRoom.activityAt == "2026-10-24T08:10:00Z" && postRoom.postId == 10,
                   "Post-scoped rooms show the post title, last message, and last message time")
        let message = try JSONDecoder().decode(ChatMessage.self, from: Data(#"{"id":1,"roomId":1,"senderId":1,"content":"안녕하세요","createdAt":"2026-10-24T08:00:00Z","unreadCount":1,"postType":"FOUND","postId":10}"#.utf8))
        try expect(message.unreadCount == 1 && message.postId == 10, "Messages carry unreadCount and post identifiers")
    }

    @MainActor
    static func requestContracts() throws {
        var draft = ItemDraft()
        draft.title = "  지갑 습득  "; draft.content = "검은 지갑입니다"; draft.kind = "지갑"
        draft.buildingName = "공학관"; draft.floor = -1
        draft.indoorSpots = [IndoorSpot(buildingName: "공학관", floor: -1)]
        let foundJSON = try ItemRequestEncoder.encode(type: .found, draft: draft)
        let found = try JSONSerialization.jsonObject(with: foundJSON) as! [String: Any]
        let location = found["location"] as! [String: Any]
        try expect(found["title"] as? String == "지갑 습득", "Titles must be trimmed")
        try expect(location["type"] as? String == "INDOOR" && location["floor"] as? Int == -1, "Server expects location.type and numeric floor")
        let lost = try JSONSerialization.jsonObject(with: ItemRequestEncoder.encode(type: .lost, draft: draft)) as! [String: Any]
        try expect((lost["indoorSpots"] as? [[String: Any]])?.count == 1, "Lost item has indoorSpots array")
        try expect((lost["outdoorPoints"] as? [[String: Any]])?.isEmpty == true, "Unused outdoorPoints must be an empty array")
        draft.indoorSpots = []
        let removed = try JSONSerialization.jsonObject(with: ItemRequestEncoder.encode(type: .lost, draft: draft)) as! [String: Any]
        try expect((removed["indoorSpots"] as? [[String: Any]])?.isEmpty == true, "Removing selected locations must not resurrect an implicit location")
        do { try draft.validated(type: .lost, hasImage: false, isEditing: false); throw TestFailure(description: "Empty lost location accepted") }
        catch is APIError {}
        draft.locationType = .outdoor
        let outdoors = try JSONSerialization.jsonObject(with: ItemRequestEncoder.encode(type: .found, draft: draft)) as! [String: Any]
        let outdoorLocation = outdoors["location"] as! [String: Any]
        try expect(outdoorLocation["type"] as? String == "OUTDOOR" && outdoorLocation["buildingName"] == nil, "Outdoor requests must omit indoor fields")
        let image = Data([0xFF, 0xD8, 0xFF, 0x00])
        let body = try MultipartBody(requestJSON: foundJSON, image: image, boundary: "test-boundary")
        try expect(body.contentType == "multipart/form-data; boundary=test-boundary", "Multipart boundary header")
        try expect(body.data.range(of: Data("name=\"request\"\r\nContent-Type: application/json".utf8)) != nil, "JSON part name must be request")
        try expect(body.data.range(of: Data("name=\"image\"; filename=\"photo.jpg\"".utf8)) != nil, "Image part name must be image")
        let ending = Data("--test-boundary--\r\n".utf8)
        try expect(body.data.suffix(ending.count) == ending, "Multipart closing CRLF")
        do { _ = try MultipartBody(requestJSON: foundJSON, image: Data([1, 2, 3])); throw TestFailure(description: "Invalid image was accepted") }
        catch is APIError {}
        let normalized = try APIClient.normalizeURL(" http://localhost:18081/ ")
        try expect(normalized == "http://localhost:18081", "URL normalization")
        for address in ["ftp://localhost", "http://user:secret@localhost", "http://localhost?token=secret"] {
            do { _ = try APIClient.normalizeURL(address); throw TestFailure(description: "Unsafe URL shape accepted") }
            catch is APIError {}
        }
    }

    static func frameContracts() throws {
        let body = Data(#"{"content":"안녕하세요 👋"}"#.utf8)
        let encoded = STOMPFrame.encode(command: "MESSAGE", headers: ["destination": "/topic/chat/rooms/1", "special": "a:b\nc\\d"], body: body)
        var parser = STOMPParser()
        let bytes = Data(encoded.utf8)
        var frames: [STOMPFrame] = []
        for byte in bytes { frames += try parser.append(Data([byte])) }
        try expect(frames.count == 1 && frames[0].body == body, "Korean UTF-8 frames must survive byte fragmentation")
        try expect(frames[0].headers["special"] == "a:b\nc\\d", "STOMP header escapes")
        let combined = Data("\n\r\nCONNECTED\r\nversion:1.2\r\n\r\n\0\nMESSAGE\ndestination:/topic/test\n\n{}\0".utf8)
        let batch = try parser.append(combined)
        try expect(batch.count == 2 && batch[0].command == "CONNECTED", "Heartbeat/CRLF/coalesced frames")
        let nullBody = Data([65, 0, 66])
        var embedded = Data("MESSAGE\ncontent-length:3\n\n".utf8)
        embedded.append(nullBody); embedded.append(0)
        let parsed = try parser.append(embedded)
        try expect(parsed.first?.body == nullBody, "content-length governs embedded null body bytes")
    }

    static func campusMapContracts() throws {
        guard CommandLine.arguments.count > 1,
              let bundle = Bundle(path: CommandLine.arguments[1]) else {
            throw TestFailure(description: "Campus fixture bundle is required; run Tests/run-contract-tests.sh")
        }
        let store = CampusStore(bundle: bundle)
        try expect(store.loadingError == nil, "Production campus resources must load")
        let geometry = store.mapGeometry
        let locations = [
            ("산학협동관 왼쪽", CampusCoordinate(latitude: 37.5398, longitude: 127.0728)),
            ("예술문화관 아래 건대입구 방향", CampusCoordinate(latitude: 37.5418, longitude: 127.0729)),
            ("대운동장 오른쪽", CampusCoordinate(latitude: 37.54435, longitude: 127.0793)),
            ("신공학관 오른쪽", CampusCoordinate(latitude: 37.5406, longitude: 127.0801)),
            ("서버에서 거부된 남쪽 캠퍼스", CampusCoordinate(latitude: 37.5390, longitude: 127.0770)),
            ("서버에서 거부된 서쪽 캠퍼스", CampusCoordinate(latitude: 37.5405, longitude: 127.0724)),
        ]
        for (name, point) in locations {
            try expect(!store.containsOrNearBoundary(point), "Fixture must reproduce the old rejection: \(name)")
            try expect(geometry.contains(point), "Visible campus area must be selectable: \(name)")
        }

        let outline = geometry.outerBoundary
        try expect(outline.count >= 3, "Campus must have a valid visible outline")
        let center = CampusCoordinate(
            latitude: outline.map(\.latitude).reduce(0, +) / Double(outline.count),
            longitude: outline.map(\.longitude).reduce(0, +) / Double(outline.count)
        )
        func interpolate(_ start: CampusCoordinate, _ end: CampusCoordinate, _ fraction: Double) -> CampusCoordinate {
            CampusCoordinate(latitude: start.latitude + (end.latitude - start.latitude) * fraction,
                             longitude: start.longitude + (end.longitude - start.longitude) * fraction)
        }
        for index in outline.indices {
            let start = outline[index], end = outline[(index + 1) % outline.count]
            for edgeStep in 0...20 {
                let edgePoint = interpolate(start, end, Double(edgeStep) / 20)
                for radialStep in 0...10 {
                    let point = interpolate(center, edgePoint, Double(radialStep) / 10)
                    try expect(geometry.contains(point), "Campus interior/edge point must be selectable: \(point)")
                }
            }
            let midpoint = interpolate(start, end, 0.5)
            let dx = end.longitude - start.longitude, dy = end.latitude - start.latitude
            let length = hypot(dx, dy)
            // The counter-clockwise outline's right-hand normal points outside.
            let outside = CampusCoordinate(latitude: midpoint.latitude - dx / length * 0.0001,
                                           longitude: midpoint.longitude + dy / length * 0.0001)
            try expect(!geometry.contains(outside), "Outside campus coordinates must remain unselectable")

            let latScale = 111_320.0, lngScale = latScale * cos(midpoint.latitude * .pi / 180)
            let edgeX = dx * lngScale, edgeY = dy * latScale
            let meters = hypot(edgeX, edgeY)
            func outsideAtDistance(_ distance: Double) -> CampusCoordinate {
                CampusCoordinate(latitude: midpoint.latitude - edgeX / meters * distance / latScale,
                                 longitude: midpoint.longitude + edgeY / meters * distance / lngScale)
            }
            try expect(geometry.contains(outsideAtDistance(0.4)), "Perimeter taps must share Android's 0.8 m tolerance")
            try expect(!geometry.contains(outsideAtDistance(1.2)), "Perimeter tolerance must not expand beyond 0.8 m")
        }
        for point in geometry.points {
            try expect(geometry.contains(point), "All bundled campus, building, and road coordinates must remain selectable")
        }
        let empty = CampusMapGeometry(boundary: [], buildings: [], paths: [])
        try expect(!empty.contains(center), "Missing campus geometry must not accept taps")
    }

    @MainActor
    static func transportContracts() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let store = MemoryTokenStore()
        let base = "http://contract-test.invalid:18081"
        try store.save(AuthTokens(accessToken: "old", refreshToken: "refresh"), for: base)
        let api = APIClient(baseURL: base, session: session, tokenStore: store)
        let counter = RequestCounter()
        let unauthorized = RequestCounter()
        let profileRequests = RequestCounter()
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            if path == "/api/v1/auth/reissue" {
                counter.increment()
                return (200, #"{"success":true,"message":"갱신","data":{"accessToken":"new","refreshToken":"new-refresh"}}"#)
            }
            if path == "/api/v1/users/me" {
                profileRequests.increment()
                if request.value(forHTTPHeaderField: "Authorization") != "Bearer new" {
                    unauthorized.increment()
                    return (401, #"{"success":false,"message":"만료"}"#)
                }
                return (200, #"{"success":true,"message":"내 정보","data":{"id":1,"email":"me@konkuk.ac.kr","name":"김건국","foundItemCount":2,"lostItemCount":3}}"#)
            }
            if path == "/api/v1/found-items/4/matches" {
                return (503, #"{"success":true,"message":"매칭 계산 실패","data":{"status":"FAILED","matches":[]}}"#)
            }
            if path == "/api/v1/lost-items/4/matches" {
                return (202, #"{"success":true,"message":"계산중","data":{"status":"CALCULATING","matches":[]}}"#)
            }
            if path == "/api/v1/found-items" {
                return (200, #"{"success":true,"message":"목록","data":[{"id":4,"title":"검은 지갑","kind":"지갑","itemStatus":"SEARCHING","locationType":"INDOOR","associatedBuildingNames":["공학관"],"createdAt":"2026-10-08T10:00:00"}]}"#)
            }
            if path == "/api/v1/chat/rooms/7/messages" {
                return (200, #"{"success":true,"message":"대화","data":[{"id":2,"roomId":7,"senderId":2,"content":"나중 메시지","createdAt":"2026-10-08T01:01:00Z","unreadCount":1},{"id":1,"roomId":7,"senderId":1,"content":"이전 메시지","createdAt":"2026-10-08T01:00:00Z","unreadCount":0}]}"#)
            }
            return (400, #"{"success":false,"message":"입력 오류","errors":{"title":"제목을 입력해 주세요."}}"#)
        }
        async let first = api.me()
        async let second = api.me()
        let profiles = try await [first, second]
        try expect(profiles.allSatisfy { $0.name == "김건국" }, "Concurrent requests retry with refreshed credentials")
        try expect(counter.value == 1, "Refresh must be single-flight")
        let rejectedBefore = unauthorized.value
        let expiredPayload = Data(#"{"exp":1}"#.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
        try store.save(AuthTokens(accessToken: "header.\(expiredPayload).signature", refreshToken: "refresh"), for: base)
        let expiredAPI = APIClient(baseURL: base, session: session, tokenStore: store)
        _ = try await expiredAPI.me()
        try expect(counter.value == 2 && unauthorized.value == rejectedBefore, "Expired JWT must refresh before REST because current Spring returns 403")
        let failed = try await api.matches(type: .found, id: 4)
        try expect(failed.status == .failed, "Match 503 is a modeled FAILED result, not a generic HTTP failure")
        let calculating = try await api.matches(type: .lost, id: 4)
        try expect(calculating.status == .calculating, "Match 202 remains calculating")
        let items = try await api.items(type: .found)
        try expect(items.first?.type == .found, "Endpoint must stamp found item type")
        let history = try await api.messages(roomId: 7)
        try expect(history.map(\.id) == [1, 2], "Descending server history must become chronological")
        do { _ = try await api.item(type: .lost, id: 999); throw TestFailure(description: "HTTP error accepted") }
        catch let error as APIError { try expect(error.localizedDescription == "제목을 입력해 주세요.", "Validation fields must reach users") }
        try expect(api.imageURL("/uploads/test.jpg")?.absoluteString == base + "/uploads/test.jpg", "Relative image URLs use selected server")
        let appSession = AppSession(client: api)
        let profilesBeforeRestore = profileRequests.value
        async let restoreA: Void = appSession.restore()
        async let restoreB: Void = appSession.restore()
        _ = await (restoreA, restoreB)
        await appSession.restore()
        try expect(profileRequests.value == profilesBeforeRestore + 1 && appSession.isAuthenticated, "Startup restoration runs once, including overlapping view tasks")
        appSession.enterDemo()
        await appSession.restore()
        try expect(appSession.isDemo && !appSession.isAuthenticated && appSession.user?.id == -1, "Explicit demo must never restore real credentials")
        session.invalidateAndCancel()
    }
}

private struct TestFailure: Error { let description: String }
private final class MemoryTokenStore: TokenStore {
    private var values: [String: AuthTokens] = [:]
    func load(for server: String) throws -> AuthTokens? { values[server] }
    func save(_ tokens: AuthTokens, for server: String) throws { values[server] = tokens }
    func remove(for server: String) throws { values.removeValue(forKey: server) }
}
private final class RequestCounter {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.lock(); defer { lock.unlock() }; count += 1 }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}
private final class StubURLProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, String))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let result = Self.handler!(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: result.0, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(result.1.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
