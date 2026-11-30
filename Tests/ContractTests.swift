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
        try leaveReminderContracts()
        try pushRecipientContracts()
        try await transportContracts()
        try await withdrawalContracts()
        print("PASS: model decoding, location JSON, multipart, STOMP fragmentation, campus map boundaries, API errors, refresh, withdrawal, and chat history contracts")
    }

    static func expect(_ condition: @autoclosure () -> Bool, _ description: String) throws {
        guard condition() else { throw TestFailure(description: description) }
    }

    /// 분실물 예방 알림: reminder text, stay length and the circle that stands for a building.
    static func leaveReminderContracts() throws {
        let items = [LeaveReminderItem(name: "우산", condition: .rain), LeaveReminderItem(name: "지갑", condition: .always),
                     LeaveReminderItem(name: "이어폰", condition: .never)]
        let rainy = LeaveReminderMessage.make(building: "공학관", items: items, rain: LeaveReminderRain(atEntry: true, atExit: false))
        try expect(rainy.subtitle == "들어올 때 비가 왔어요" && rainy.body == "공학관에서 나오셨어요. 우산, 지갑 챙기셨나요?", "Rain adds rain-only items and the rainy-day line")
        let dry = LeaveReminderMessage.make(building: "공학관", items: items, rain: LeaveReminderRain(atEntry: false, atExit: false))
        try expect(dry.subtitle == nil && dry.body == "공학관에서 나오셨어요. 지갑 챙기셨나요?", "Dry weather leaves rain-only items out")
        let unknown = LeaveReminderMessage.make(building: nil, items: items, rain: LeaveReminderRain())
        try expect(unknown.subtitle == nil && unknown.body == "지갑 챙기셨나요?", "Unknown weather is not treated as rain")
        // 2026-11-30: rain at either end of the stay counts.
        let leaving = LeaveReminderMessage.make(building: "공학관", items: items, rain: LeaveReminderRain(atEntry: false, atExit: true))
        try expect(leaving.subtitle == "지금 비가 오고 있어요" && leaving.body == "공학관에서 나오셨어요. 우산, 지갑 챙기셨나요?",
                   "Rain that starts during the stay also brings up rain-only items")
        let exitOnly = LeaveReminderMessage.make(building: "공학관", items: items, rain: LeaveReminderRain(atEntry: nil, atExit: true))
        try expect(exitOnly.body == "공학관에서 나오셨어요. 우산, 지갑 챙기셨나요?", "A failed reading on the way in does not hide rain on the way out")
        try expect(LeaveReminderRain(atEntry: true, atExit: nil).seen == true && LeaveReminderRain(atEntry: nil, atExit: false).seen == false
                   && LeaveReminderRain(atEntry: false, atExit: nil).seen == false && LeaveReminderRain().seen == nil,
                   "One dry reading is enough to say it did not rain; no reading says nothing")
        let none = LeaveReminderMessage.make(building: "새천년관", items: [items[2]], rain: LeaveReminderRain(atEntry: true))
        try expect(none.body == "새천년관에서 나오셨어요. 두고 온 물건이 없는지 확인해 보세요.", "No item to mention still reminds in general terms")

        let suite = "finders.leaveReminder.tests"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let visits = LeaveReminderVisits(defaults: defaults)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        try expect(visits.entered(20, at: start), "The first report starts a stay")
        try expect(!visits.entered(20, at: start.addingTimeInterval(600)), "A repeated \"inside\" report keeps the first time")
        visits.recordRainAtEntry(20, raining: true)
        try expect(visits.left(20, at: start.addingTimeInterval(16 * 60), dwell: 15 * 60) == LeaveReminderStay(rainedAtEntry: true),
                   "A stay past the threshold reminds with the weather at entry")
        try expect(visits.left(20, at: start.addingTimeInterval(17 * 60), dwell: 15 * 60) == nil, "One stay reminds once")
        visits.entered(20, at: start)
        try expect(visits.left(20, at: start.addingTimeInterval(3600), dwell: 60) == LeaveReminderStay(rainedAtEntry: nil),
                   "Rain from an earlier stay does not carry over; unread weather stays unknown")
        visits.recordRainAtEntry(20, raining: true)   // arrives after the stay ended
        visits.entered(20, at: start)
        try expect(visits.left(20, at: start.addingTimeInterval(3600), dwell: 60)?.rainedAtEntry == nil, "Weather that arrives after leaving is dropped")
        visits.entered(9, at: start)
        visits.recordRainAtEntry(9, raining: false)
        try expect(visits.left(9, at: start.addingTimeInterval(5 * 60), dwell: 15 * 60) == nil, "A short stay does not remind")
        visits.entered(9, at: start)
        try expect(visits.left(9, at: start.addingTimeInterval(30 * 3600), dwell: 15 * 60) == nil, "A stay over a day is a missed exit")
        visits.entered(9, at: start); visits.entered(20, at: start)
        visits.recordRainAtEntry(20, raining: false)
        visits.keepOnly([20])
        try expect(visits.left(9, at: start.addingTimeInterval(3600), dwell: 60) == nil
                   && visits.left(20, at: start.addingTimeInterval(3600), dwell: 60) == LeaveReminderStay(rainedAtEntry: false),
                   "Deselected buildings lose their stay")

        var settings = LeaveReminderSettings.load(from: defaults)
        try expect(!settings.enabled && settings.dwellMinutes == 15 && settings.items.map(\.name) == ["우산"] && settings.items[0].condition == .rain, "Defaults: off, 15 minutes, only the umbrella on rainy arrivals")
        try expect(settings.acceptedItemName("  노트북  ") == "노트북" && settings.acceptedItemName("우산") == nil && settings.acceptedItemName("   ") == nil,
                   "Item names are trimmed; duplicates and blanks are refused")
        settings.enabled = true; settings.buildingIDs = Array(1...30); settings.dwellMinutes = 30
        settings.save(to: defaults)
        let reloaded = LeaveReminderSettings.load(from: defaults)
        try expect(reloaded.enabled && reloaded.dwellMinutes == 30 && reloaded.buildingIDs.count == LeaveReminderSettings.maxBuildings,
                   "Settings persist and never exceed the iOS region limit")
        try expect(LeaveReminderSettings.dwellLabel(15) == "15분 이상" && LeaveReminderSettings.dwellLabel(60) == "1시간 이상", "Stay labels")

        let square = [CampusCoordinate(latitude: 37.5410, longitude: 127.0780), CampusCoordinate(latitude: 37.5410, longitude: 127.0790),
                      CampusCoordinate(latitude: 37.5420, longitude: 127.0790), CampusCoordinate(latitude: 37.5420, longitude: 127.0780)]
        let building = CampusBuilding(id: 20, name: "공학관", levels: 7, undergroundLevels: 0, rings: [square])
        let region = LeaveReminderRegion(building: building)
        try expect(region != nil && abs(region!.latitude - 37.5415) < 1e-9 && abs(region!.longitude - 127.0785) < 1e-9, "The region is centred on the outline")
        try expect(abs(region!.radius - 110.6) < 1.5, "The radius reaches the farthest corner plus a 40 m margin: \(region!.radius)")
        let hut = [CampusCoordinate(latitude: 37.54100, longitude: 127.07800), CampusCoordinate(latitude: 37.54100, longitude: 127.07805),
                   CampusCoordinate(latitude: 37.54105, longitude: 127.07805), CampusCoordinate(latitude: 37.54105, longitude: 127.07800)]
        try expect(LeaveReminderRegion(building: CampusBuilding(id: 2, name: "작은 건물", levels: 1, undergroundLevels: 0, rings: [hut]))?.radius == 50,
                   "A tiny building is watched with the 50 m floor")
        try expect(LeaveReminderRegion.buildingID(identifier: region!.identifier) == 20 && LeaveReminderRegion.buildingID(identifier: "other.20") == nil,
                   "Region identifiers map back to buildings")
        try expect(LeaveReminderRegion(building: CampusBuilding(id: 1, name: "빈 건물", levels: 1, undergroundLevels: 0, rings: [])) == nil, "No outline, no region")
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
        try expect(postRoom.partnerName == nil && postRoom.unreadTotal == 0, "Rooms from older servers have no partner name or unread total")
        // Server PR #56: otherUserName and unreadMessageCount; rooms without a post title fall back to the partner's name.
        let namedRoom = try JSONDecoder().decode(ChatRoom.self, from: Data(#"{"id":3,"creatorId":1,"recipientId":2,"createdAt":"2026-10-24T08:00:00Z","roomName":"이전 채팅","otherUserName":" 고현규 ","unreadMessageCount":2}"#.utf8))
        try expect(namedRoom.displayTitle == "고현규" && namedRoom.partnerName == "고현규" && namedRoom.unreadTotal == 2,
                   "Legacy rooms use the partner's name as the title and expose the unread total")
        let deletedPartner = try JSONDecoder().decode(ChatRoom.self, from: Data(#"{"id":4,"creatorId":1,"recipientId":2,"createdAt":"2026-10-24T08:00:00Z","postTitle":"쿠 인형","otherUserName":"탈퇴한 사용자","unreadMessageCount":0}"#.utf8))
        try expect(deletedPartner.displayTitle == "쿠 인형" && deletedPartner.partnerName == "탈퇴한 사용자", "Post titles win over the partner name")
        let message = try JSONDecoder().decode(ChatMessage.self, from: Data(#"{"id":1,"roomId":1,"senderId":1,"content":"안녕하세요","createdAt":"2026-10-24T08:00:00Z","unreadCount":1,"postType":"FOUND","postId":10}"#.utf8))
        try expect(message.unreadCount == 1 && message.postId == 10, "Messages carry unreadCount and post identifiers")
        // Profile: the server's UserMeResponse has no role; Android gates the admin menu on role == "ADMIN".
        let profile = try JSONDecoder().decode(UserProfile.self, from: Data(#"{"id":1,"email":"me@konkuk.ac.kr","name":"김건국","foundItemCount":2,"lostItemCount":3}"#.utf8))
        let admin = try JSONDecoder().decode(UserProfile.self, from: Data(#"{"id":1,"email":"me@konkuk.ac.kr","name":"김건국","foundItemCount":2,"lostItemCount":3,"role":"ADMIN"}"#.utf8))
        try expect(!profile.isAdmin && admin.isAdmin, "Admin entry depends on an explicit ADMIN role")
        // Server PR #59: /users/me adds role, admin and suspended; either flag opens the admin menu.
        let flagged = try JSONDecoder().decode(UserProfile.self, from: Data(#"{"id":1,"email":"me@konkuk.ac.kr","name":"김건국","foundItemCount":0,"lostItemCount":0,"role":"ADMIN","admin":true,"suspended":false}"#.utf8))
        try expect(flagged.isAdmin && !flagged.isSuspended, "PR #59 profile flags decode")
        try adminContracts()
        try moderationContracts()
        try notificationContracts()
        try inboxContracts()
        try inboxDeletionContracts()
        try categoryFilterContracts()
        try chatRoomActionContracts()
        try passwordResetContracts()
    }

    /// Server PR #59 docs/admin/README.md: AdminDtos records; enum-valued fields stay strings.
    static func adminContracts() throws {
        let page = try JSONDecoder().decode(AdminPage<AdminReport>.self, from: Data(#"{"items":[{"id":5,"reporterId":1,"reporterName":"김건국","reportedUserId":2,"reportedUserName":"이수민","postType":"FOUND","postId":4,"postTitle":"검은 지갑","reason":"허위 정보","reasonCode":"FALSE_INFORMATION","detail":null,"status":"RECEIVED","isProcessed":false,"processedAction":null,"action":null,"processedBy":null,"processedAt":null,"processingNote":null,"createdAt":"2026-11-09T01:00:00Z"},{"id":6,"reporterId":1,"reporterName":null,"reportedUserId":null,"reportedUserName":null,"postType":"LOST","postId":9,"postTitle":null,"reason":null,"reasonCode":"NEW_CODE","status":"ACTION_TAKEN","isProcessed":true,"processedAction":"DELETE_POST","action":"DELETE_POST","processedBy":3,"processedAt":"2026-11-09T02:00:00Z","processingNote":"광고","createdAt":"2026-11-08T15:00:00"}],"page":0,"size":20,"hasNext":true}"#.utf8))
        try expect(page.hasNext && page.items.count == 2, "PageResult uses items + hasNext")
        let open = page.items[0], done = page.items[1]
        try expect(!open.processed && open.reasonLabel == "허위 정보" && open.postKindLabel == "습득물" && open.completedActionLabel == nil, "Open report fields")
        try expect(done.processed && done.completedActionLabel == "게시글 삭제" && done.reasonLabel == "NEW_CODE" && done.reporterLabel == "탈퇴한 사용자"
                   && done.postTitleLabel == "삭제되었거나 제목 없는 게시글", "Processed report falls back for missing names and unknown codes")
        try expect(AdminDate.display("2026-11-09T01:00:00Z") == "2026.11.09 10:00" && AdminDate.display("2026-11-08T15:00:00") == "2026.11.08 15:00",
                   "Instant is shown in Korea time; LocalDateTime as sent")
        try expect(AdminReportAction.allCases.map(\.rawValue) == ["DISMISS_REPORT", "DELETE_POST", "SUSPEND_USER"]
                   && AdminReportStatus.allCases.map(\.rawValue) == ["RECEIVED", "DISMISSED", "ACTION_TAKEN"], "Admin enums match the server")
        let audits = try JSONDecoder().decode(AdminPage<AdminAudit>.self, from: Data(#"{"items":[{"id":3,"adminId":6,"action":"RESTORE_USER","targetType":"USER","targetId":2,"postType":null,"note":null,"createdAt":"2026-11-09T05:18:30Z"},{"id":2,"adminId":6,"action":"DELETE_POST","targetType":"POST","targetId":9,"postType":"LOST","note":"광고","createdAt":"2026-11-09T05:18:00Z"},{"id":1,"adminId":6,"action":"FUTURE_ACTION","targetType":"REPORT","targetId":1,"createdAt":"2026-11-09T05:16:00Z"}],"page":0,"size":20,"hasNext":false}"#.utf8)).items
        try expect(audits.map(\.actionLabel) == ["이용 제한 해제", "게시글 삭제", "FUTURE_ACTION"]
                   && audits.map(\.targetLabel) == ["회원 #2", "분실물 게시글 #9", "신고 #1"], "Audit rows get Korean labels; unknown actions fall back to the raw code")
        // Blocked-user names are remembered per account on the device because the block list only has ids.
        let suite = "finders.contract.blocked.\(UUID().uuidString)"
        let blockedDefaults = UserDefaults(suiteName: suite)!
        defer { blockedDefaults.removePersistentDomain(forName: suite) }
        let mine = BlockedUserNames(accountID: 3, defaults: blockedDefaults), other = BlockedUserNames(accountID: 4, defaults: blockedDefaults)
        mine.remember(" 이수민 ", for: 2); mine.remember("  ", for: 5)
        try expect(mine.displayName(for: 2) == "이수민" && mine.displayName(for: 5) == "사용자 #5" && other.name(for: 2) == nil, "Names are trimmed, blank names ignored, accounts kept apart")
        mine.forget(2)
        try expect(mine.name(for: 2) == nil, "Unblocking forgets the remembered name")
        let dashboard = try JSONDecoder().decode(AdminDashboard.self, from: Data(#"{"pendingReportCount":3,"userCount":10,"lostPostCount":4,"foundPostCount":8}"#.utf8))
        try expect(dashboard.pendingReportCount == 3 && dashboard.foundPostCount == 8, "Dashboard decoding")
        let user = try JSONDecoder().decode(AdminUser.self, from: Data(#"{"id":2,"email":"a@konkuk.ac.kr","name":"이수민","role":"USER","suspended":true,"suspensionReason":"광고","suspendedAt":"2026-11-09T01:00:00Z","createdAt":"2026-10-08T14:10:56"}"#.utf8))
        try expect(user.suspended && !user.isAdmin && user.nameLabel == "이수민", "User view decoding")
        let post = try JSONDecoder().decode(AdminPost.self, from: Data(#"{"postType":"LOST","id":3,"title":"텀블러","content":"x","userId":2,"userName":"이수민","imageUrl":null,"itemStatus":"RETURNED","createdAt":"2026-10-08T14:10:56"}"#.utf8))
        try expect(post.itemType == .lost && post.titleLabel == "텀블러", "Post view decoding")
    }

    /// Server docs/report-block.md: five reasons in the Android dialog order, receipts as the server sends them.
    static func moderationContracts() throws {
        let serverCodes = ["SPAM_ADVERTISEMENT", "INAPPROPRIATE_CONTENT", "FALSE_INFORMATION", "UNRELATED_CONTENT", "OTHER"]
        try expect(ReportReason.allCases.map(\.rawValue) == serverCodes, "Report reason codes must match the server enum in order")
        try expect(ReportReason.allCases.map(\.label) == ["스팸 또는 광고성 게시글", "부적절한 내용", "허위 정보", "분실물/습득물과 관련 없는 게시글", "기타"],
                   "Report reason labels must match the dialog copy")
        let receipt = try JSONDecoder().decode(ReportReceipt.self, from: Data(#"{"id":1,"postType":"FOUND","postId":1,"postTitle":"채팅 테스트용 검은 지갑","reportedUserId":2,"reason":"SPAM_ADVERTISEMENT","reasonLabel":"스팸 또는 광고성 게시글","detail":null,"status":"RECEIVED","createdAt":"2026-10-27T08:00:00Z"}"#.utf8))
        try expect(receipt.reportedUserId == 2 && receipt.status == "RECEIVED", "Report receipt decoding")
        let future = try JSONDecoder().decode(ReportReceipt.self, from: Data(#"{"id":2,"postType":"LOST","postId":3,"reason":"NEW_CODE","createdAt":"2026-10-27T08:00:00Z"}"#.utf8))
        try expect(future.reason == "NEW_CODE", "An added server reason must not break decoding")
        let block = try JSONDecoder().decode(BlockReceipt.self, from: Data(#"{"blockedUserId":2,"createdAt":"2026-10-27T08:00:00Z"}"#.utf8))
        try expect(block.id == 2, "Block receipt decoding")
    }

    /// Server PR #67: a chat push names its receiver in `recipientUserId`; it is shown only to that
    /// account, and the signed-in account is read from the token's `user_id` claim.
    @MainActor
    static func pushRecipientContracts() throws {
        let chat: [AnyHashable: Any] = ["type": "CHAT", "recipientUserId": "42", "roomId": "123", "messageId": "456",
                                         "aps": ["alert": ["title": "새 채팅 메시지", "body": "안녕하세요"]]]
        try expect(PushRecipient(userInfo: chat) == .user(42), "The server sends the receiver as a string")
        try expect(PushRecipient(userInfo: ["recipientUserId": NSNumber(value: 42)]) == .user(42), "A numeric receiver is accepted")
        try expect(PushRecipient(userInfo: ["type": "COMMENT", "postId": "7"]) == .unaddressed, "Pushes without the key are not judged")
        try expect(PushRecipient(userInfo: ["recipientUserId": "abc"]) == .unreadable && PushRecipient(userInfo: ["recipientUserId": "0"]) == .unreadable,
                   "A receiver that is not a positive number is unreadable")
        let own = PushRecipient.user(42)
        try expect(own.allows(loggedIn: true, currentUserID: 42), "The named account sees its own push")
        try expect(!own.allows(loggedIn: true, currentUserID: 7), "Another account on the same device does not")
        try expect(!own.allows(loggedIn: false, currentUserID: nil) && !PushRecipient.unaddressed.allows(loggedIn: false, currentUserID: nil),
                   "Nothing is shown while logged out")
        try expect(PushRecipient.unaddressed.allows(loggedIn: true, currentUserID: 7), "Comment and match pushes are shown as before")
        try expect(!PushRecipient.unreadable.allows(loggedIn: true, currentUserID: 7), "An unreadable receiver is never shown")
        try expect(own.allows(loggedIn: true, currentUserID: nil), "A token without user_id cannot tell accounts apart, so the push is kept")
        try expect(own.isMisdirected(loggedIn: true, currentUserID: 7) && own.isMisdirected(loggedIn: false, currentUserID: nil)
                   && !own.isMisdirected(loggedIn: true, currentUserID: 42) && !PushRecipient.unaddressed.isMisdirected(loggedIn: false, currentUserID: nil),
                   "Only notifications naming another account are cleared; unaddressed ones stay")

        func token(_ payload: String) -> String {
            let body = Data(payload.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            return "header.\(body).signature"
        }
        let store = MemoryTokenStore()
        let base = "http://contract-test.invalid:18081"
        try expect(APIClient(baseURL: base, tokenStore: store).currentUserID == nil, "Logged out: no user ID")
        try store.save(AuthTokens(accessToken: token(#"{"sub":"a@konkuk.ac.kr","user_id":42,"exp":4102444800}"#), refreshToken: "refresh"), for: base)
        let api = APIClient(baseURL: base, tokenStore: store)
        try expect(api.currentUserID == 42, "The signed-in user ID comes from the access token's user_id claim")
        let registrar = PushDeviceRegistrar(defaults: UserDefaults(suiteName: "finders.contract.pushRecipient")!)
        registrar.attach(api: api)
        try expect(registrar.allows(.user(42)) && !registrar.allows(.user(7)) && registrar.allows(.unaddressed),
                   "The registrar compares the push with the account signed in on this device")
        try store.save(AuthTokens(accessToken: token(#"{"sub":"b@konkuk.ac.kr","user_id":7}"#), refreshToken: "refresh"), for: base)
        let next = APIClient(baseURL: base, tokenStore: store)
        registrar.attach(api: next)
        try expect(!registrar.allows(.user(42)) && registrar.allows(.user(7)), "After the account changes, the earlier account's push is refused")
        try store.save(AuthTokens(accessToken: "opaque", refreshToken: token(#"{"user_id":"9"}"#)), for: base)
        try expect(APIClient(baseURL: base, tokenStore: store).currentUserID == 9, "A string claim and the refresh token are fallbacks")
        try store.save(AuthTokens(accessToken: token(#"{"sub":"old@konkuk.ac.kr"}"#), refreshToken: "refresh"), for: base)
        try expect(APIClient(baseURL: base, tokenStore: store).currentUserID == nil, "A token without the claim gives no ID")
    }

    /// Android NotificationTarget.kt parsing and FindersNotificationHelper tags.
    static func notificationContracts() throws {
        try expect(NotificationTarget(type: "CHAT", roomId: "123", postId: nil, postType: nil) == .chat(roomID: 123), "CHAT uses roomId")
        try expect(NotificationTarget(type: "chat", roomId: "0", postId: nil, postType: nil) == nil, "Non-positive room ids are ignored")
        try expect(NotificationTarget(type: "COMMENT", roomId: nil, postId: "7", postType: "found") == .post(postID: 7, postType: .found), "COMMENT opens the post")
        try expect(NotificationTarget(type: "MATCH", roomId: nil, postId: "7", postType: "LOST") == .post(postID: 7, postType: .lost), "MATCH opens the post")
        try expect(NotificationTarget(type: "POST", roomId: nil, postId: "7", postType: "ALL") == nil, "Unknown post types are ignored")
        try expect(NotificationTarget(type: "SYSTEM", roomId: "1", postId: "1", postType: "LOST") == nil, "Unknown types are ignored")
        let remote: [AnyHashable: Any] = ["type": "CHAT", "roomId": "9", "aps": ["content-available": 1]]
        try expect(NotificationTarget(userInfo: remote) == .chat(roomID: 9), "Remote payload strings are parsed")
        let numeric: [AnyHashable: Any] = ["type": "POST", "postId": NSNumber(value: 4), "postType": "FOUND"]
        try expect(NotificationTarget(userInfo: numeric) == .post(postID: 4, postType: .found), "Numeric payload values are accepted")
        let post = NotificationTarget.post(postID: 7, postType: .found)
        try expect(post.tag(kind: "COMMENT") == "COMMENT_FOUND_7" && post.tag(kind: "MATCH") == "MATCH_FOUND_7" && post.tag(kind: nil) == "POST_FOUND_7",
                   "Comment, match and post notifications keep separate slots per post")
        try expect(NotificationTarget.chat(roomID: 3).tag(kind: "CHAT") == "CHAT_3", "Chat notifications replace per room")
        try expect(NotificationTarget(userInfo: post.userInfo) == post && post.userInfo["postType"] == "FOUND", "Local notification payload round-trips")
    }

    /// Server PR #61 docs/notification-inbox.md: inbox rows, paging cursor, settings and the PATCH body.
    static func inboxContracts() throws {
        let page = try JSONDecoder().decode(InboxPage.self, from: Data(#"{"items":[{"id":"bb2cd3b6-a030-442a-bc09-90be0202b1db","type":"CHAT","roomId":6,"messageId":35,"title":"김건우 · 공학관 로지텍 마우스 찾습니다","body":"혹시 비슷한 물건을 보셨나요?","sequence":4,"createdAt":"2026-11-10T12:21:07.538945Z","readAt":null,"unreadMessages":3},{"id":"74969c13-acf5-4428-b862-31adee91fc08","type":"CHAT","roomId":5,"messageId":34,"title":" ","body":null,"sequence":3,"createdAt":"2026-11-10T12:21:06Z","readAt":"2026-11-10T12:23:00.1Z","unreadMessages":0},{"id":"00000000-0000-0000-0000-000000000001","type":"COMMENT","roomId":null,"messageId":null,"sequence":1}],"snapshotSequence":4,"nextBeforeSequence":1}"#.utf8))
        let unread = page.items[0], read = page.items[1], future = page.items[2]
        try expect(page.snapshotSequence == 4 && page.nextBeforeSequence == 1 && page.items.count == 3, "Inbox page keeps the snapshot and the next cursor")
        try expect(unread.isUnread && unread.unreadLabel == "새 메시지 3개" && unread.target == .chat(roomID: 6) && unread.symbolName == "bubble.left.fill",
                   "An unread chat row stands for the room and opens it")
        try expect(!read.isUnread && read.unreadLabel == nil && read.titleLabel == "새 알림" && read.bodyLabel.isEmpty, "Read rows have no count; blank titles fall back")
        try expect(future.target == nil && future.isUnread && future.symbolName == "text.bubble.fill", "A later notification kind decodes without a chat target")
        // Server PR #63: comment rows carry the post instead of a chat room, one row per comment.
        let comment = try JSONDecoder().decode(InboxNotification.self, from: Data(#"{"id":"0b6a1c1e-52a4-4b7e-9d3a-6a0f6f1d2c11","type":"COMMENT","roomId":null,"messageId":null,"title":"이수민 · 검은색 카드지갑","body":"혹시 학생회관에서 보셨나요?","sequence":12,"createdAt":"2026-11-18T13:00:00.123456Z","readAt":null,"unreadMessages":1,"postType":"LOST","postId":100,"commentId":30}"#.utf8))
        try expect(comment.target == .post(postID: 100, postType: .lost) && comment.isUnread && comment.unreadLabel == nil && comment.symbolName == "text.bubble.fill"
                   && comment.commentId == 30, "A comment row opens its post and shows no message count")
        let foundComment = try JSONDecoder().decode(InboxNotification.self, from: Data(#"{"id":"c","type":"COMMENT","sequence":13,"postType":"FOUND","postId":7,"commentId":1}"#.utf8))
        try expect(foundComment.target == .post(postID: 7, postType: .found), "Found-post comments open the found post")
        let brokenComment = try JSONDecoder().decode(InboxNotification.self, from: Data(#"{"id":"d","type":"COMMENT","sequence":14,"postType":"OTHER","postId":7}"#.utf8))
        try expect(brokenComment.target == nil && unread.postId == nil && unread.commentId == nil, "An unknown post kind has no target; chat rows carry no post")
        try expect(ServerDate.parse("2026-11-10T12:21:07.538945Z") != nil
                   && abs(ServerDate.parse("2026-11-10T12:21:07.538945Z")!.timeIntervalSince(ServerDate.parse("2026-11-10T12:21:07Z")!)) < 1,
                   "Microsecond Instants parse as UTC")
        let last = try JSONDecoder().decode(InboxPage.self, from: Data(#"{"items":[],"snapshotSequence":0,"nextBeforeSequence":null}"#.utf8))
        try expect(last.items.isEmpty && last.nextBeforeSequence == nil, "A null cursor is the last page")
        let settings = try JSONDecoder().decode(NotificationSettings.self, from: Data(#"{"chatEnabled":true,"commentEnabled":true,"similarItemEnabled":true,"similarityThreshold":0.50,"quietHours":{"enabled":false,"start":"23:00:00","end":"08:00:00","timeZone":"Asia/Seoul"}}"#.utf8))
        try expect(settings.thresholdPercent == 50 && QuietTime.minutes(settings.quietHours.start) == 1380 && QuietTime.minutes("08:00") == 480
                   && QuietTime.minutes("24:00") == nil && QuietTime.minutes("abc") == nil && QuietTime.string(minutes: 1410) == "23:30:00",
                   "Settings decode; quiet times accept HH:mm and HH:mm:ss")
        try expect(settings.patch(to: settings, timeZone: "Asia/Seoul") == nil, "No change sends nothing")
        var edited = settings
        edited.chatEnabled = false; edited.similarityThreshold = 0.55
        let toggled = try expectValue(settings.patch(to: edited, timeZone: "Asia/Seoul"), "A change produces a patch")
        let toggledJSON = String(decoding: try JSONEncoder().encode(toggled), as: UTF8.self)
        try expect(toggled.quietHours == nil && toggled.commentEnabled == nil && toggledJSON.contains(#""chatEnabled":false"#)
                   && toggledJSON.contains(#""similarityThreshold":0.55"#) && !toggledJSON.contains("quietHours") && !toggledJSON.contains("commentEnabled"),
                   "The patch carries only changed fields and a two-decimal threshold: \(toggledJSON)")
        edited = settings
        edited.quietHours.enabled = true; edited.quietHours.start = "22:30:00"
        let quiet = try expectValue(settings.patch(to: edited, timeZone: "America/New_York")?.quietHours, "Quiet-hours change produces a patch")
        try expect(quiet.enabled == true && quiet.start == "22:30:00" && quiet.end == "08:00:00" && quiet.timeZone == "America/New_York",
                   "A quiet-hours change sends both times and the device time zone")
        edited = settings
        edited.quietHours.enabled = true
        let enabledOnly = try expectValue(settings.patch(to: edited, timeZone: "Asia/Seoul")?.quietHours, "Enabling quiet hours produces a patch")
        try expect(enabledOnly.enabled == true && enabledOnly.start == nil && enabledOnly.end == nil, "Turning quiet hours on leaves the stored times alone")
    }

    /// Chat room header actions: who the other member is and which post the room belongs to.
    static func chatRoomActionContracts() throws {
        func room(_ json: String) throws -> ChatRoom { try JSONDecoder().decode(ChatRoom.self, from: Data(json.utf8)) }
        let found = try room(#"{"id":7,"creatorId":1,"recipientId":3,"createdAt":"2026-10-24T08:00:00Z","postType":"FOUND","postId":4,"postTitle":"검은 지갑","otherUserName":"이수민"}"#)
        try expect(found.partnerID(for: 1) == 3 && found.partnerID(for: 3) == 1 && found.partnerID(for: 9) == nil && found.partnerID(for: nil) == nil,
                   "The partner is the other member; outsiders and signed-out users have none")
        try expect(found.post?.type == .found && found.post?.id == 4, "A post-scoped room opens its post")
        let lost = try room(#"{"id":8,"creatorId":1,"recipientId":3,"createdAt":"2026-10-24T08:00:00Z","postType":"lost","postId":9}"#)
        try expect(lost.post?.type == .lost && lost.post?.id == 9, "Post type is matched without regard to case")
        let legacy = try room(#"{"id":9,"creatorId":1,"recipientId":3,"createdAt":"2026-10-24T08:00:00Z"}"#)
        let unknown = try room(#"{"id":10,"creatorId":1,"recipientId":3,"createdAt":"2026-10-24T08:00:00Z","postType":"NOTICE","postId":2}"#)
        try expect(legacy.post == nil && unknown.post == nil, "Rooms without a post, or with an unknown post type, have nowhere to go")
    }

    /// Lost-board filter: free-text kinds fall into the compose screen's categories.
    static func categoryFilterContracts() throws {
        try expect(ItemCategory.matches(kind: "마우스", category: "전자기기") && ItemCategory.matches(kind: "이어폰", category: "전자기기")
                   && ItemCategory.matches(kind: "텀블러", category: "텀블러/컵") && ItemCategory.matches(kind: "전자기기", category: "전자기기"),
                   "Free-text and canonical kinds match their category")
        try expect(!ItemCategory.matches(kind: "마우스", category: "우산") && !ItemCategory.matches(kind: "마우스", category: "기타"), "A kind belongs to one category only")
        try expect(ItemCategory.matches(kind: "인형", category: "기타") && ItemCategory.matches(kind: "기타", category: "기타"), "Unrecognised kinds are listed under 기타")
        try expect(ItemCategory.all.allSatisfy { category in ItemCategory.matches(kind: category, category: category) }, "Every category matches itself")
    }

    /// Inbox deletions live on the device because the server only marks notifications read.
    static func inboxDeletionContracts() throws {
        func row(_ sequence: Int64, room: Int64?, read: Bool) throws -> InboxNotification {
            var fields: [String: Any] = ["id": "row-\(sequence)", "type": "CHAT", "messageId": 1, "title": "t", "body": "b",
                                         "sequence": sequence, "createdAt": "2026-11-10T12:00:00Z", "unreadMessages": read ? 0 : 2]
            if let room { fields["roomId"] = room }
            if read { fields["readAt"] = "2026-11-10T12:01:00Z" }
            return try JSONDecoder().decode(InboxNotification.self, from: try JSONSerialization.data(withJSONObject: fields))
        }
        let suite = "finders.contract.inbox.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let mine = InboxDeletions(accountID: 6, defaults: defaults), other = InboxDeletions(accountID: 7, defaults: defaults)
        // Room 5: old read history (2, 3) and an unread group whose newest row is 9. Room 6: read row 8.
        let loaded = [try row(9, room: 5, read: false), try row(8, room: 6, read: true), try row(3, room: 5, read: true), try row(2, room: 5, read: true)]
        try expect(mine.visible(loaded).count == 4, "Nothing is hidden before a deletion")
        mine.delete(loaded[0], among: loaded)
        // After the server read, the group comes back as separate rows 9, 7 and 5 of room 5.
        let afterRead = [try row(9, room: 5, read: true), try row(8, room: 6, read: true), try row(7, room: 5, read: true),
                         try row(5, room: 5, read: true), try row(3, room: 5, read: true), try row(2, room: 5, read: true)]
        try expect(mine.visible(afterRead).map(\.sequence) == [8, 3, 2], "Deleting an unread group hides all of its rows, not the room's older history or other rooms")
        let newer = [try row(10, room: 5, read: false)]
        try expect(mine.visible(newer).count == 1, "A later notification in the same room still appears")
        mine.delete(afterRead[1], among: afterRead)
        try expect(mine.visible(afterRead).map(\.sequence) == [3, 2] && other.visible(afterRead).count == 6, "A read row is hidden alone; accounts are kept apart")
        mine.deleteAll(through: 9)
        try expect(mine.clearedThrough == 9 && mine.visible(afterRead).isEmpty && mine.visible(newer).count == 1,
                   "Delete-all hides everything up to the snapshot and nothing newer")
        mine.deleteAll(through: 4)
        try expect(mine.clearedThrough == 9, "The cleared range never shrinks")
        let reopened = InboxDeletions(accountID: 6, defaults: defaults)
        try expect(reopened.visible(afterRead).isEmpty, "Deletions persist across launches")
    }

    static func expectValue<T>(_ value: T?, _ description: String) throws -> T {
        guard let value else { throw TestFailure(description: description) }
        return value
    }

    /// Android PasswordResetViewModel input rules.
    static func passwordResetContracts() throws {
        try expect(PasswordResetRules.fullEmail(" student ") == "student@konkuk.ac.kr", "Prefix gets the school domain")
        try expect(PasswordResetRules.fullEmail("student@konkuk.ac.kr") == "student@konkuk.ac.kr", "A full address is kept")
        try expect(PasswordResetRules.isValidEmail("student") && !PasswordResetRules.isValidEmail(" ") && !PasswordResetRules.isValidEmail("a@b"), "Email prefix validation")
        try expect(PasswordResetRules.isValidCode("012345") && !PasswordResetRules.isValidCode("12345") && !PasswordResetRules.isValidCode("12345a"), "Six digit code")
        try expect(PasswordResetRules.isValidPassword("finders123") && !PasswordResetRules.isValidPassword("finders") && !PasswordResetRules.isValidPassword("123456")
                   && !PasswordResetRules.isValidPassword("한글pw123") && !PasswordResetRules.isValidPassword(String(repeating: "a", count: 72) + "1"),
                   "ASCII letters and digits, both present, 6-72 characters")
        let token = try JSONDecoder().decode(PasswordResetToken.self, from: Data(#"{"resetToken":"abc","expiresInSeconds":600}"#.utf8))
        try expect(token.resetToken == "abc" && token.expiresInSeconds == 600, "Verify response decoding")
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
    static func withdrawalContracts() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let store = MemoryTokenStore()
        let base = "http://withdrawal-contract.invalid"
        let api = APIClient(baseURL: base, session: session, tokenStore: store)
        let captured = CapturedRequests()
        let withdrawals = RequestCounter()
        let refreshes = RequestCounter()
        let profileReads = RequestCounter()
        let failure = RequestCounter()
        StubURLProtocol.responseHeaders = nil
        StubURLProtocol.handler = { request in
            captured.record(request)
            switch request.url!.path {
            case "/api/v1/auth/login":
                let body = (try? JSONSerialization.jsonObject(with: CapturedRequest(request).body)) as? [String: String]
                if body?["password"] == "wrong" {
                    return (400, #"{"success":false,"message":"비밀번호가 일치하지 않습니다."}"#)
                }
                if body?["password"] == "fresh" {
                    return (200, #"{"success":true,"message":"로그인 성공","data":{"accessToken":"fresh-access","refreshToken":"fresh-refresh","userId":25}}"#)
                }
                return (403, #"{"success":false,"message":"이용이 정지된 계정입니다.","data":{"userId":10,"admin":false,"suspended":true,"withdrawalToken":"withdraw-only"}}"#)
            case "/api/v1/auth/withdraw":
                withdrawals.increment()
                if failure.value > 0 { return (403, #"{"success":false,"message":"인증이 만료되었습니다."}"#) }
                return (200, #"{"success":true,"message":"사용자 탈퇴 및 데이터 삭제가 완료되었습니다."}"#)
            case "/api/v1/auth/reissue":
                refreshes.increment()
                return (403, #"{"success":false,"message":"이용이 제한된 계정입니다."}"#)
            case "/api/v1/users/me":
                profileReads.increment()
                return (200, #"{"success":true,"message":"조회","data":{"id":25,"email":"member@konkuk.ac.kr","name":"새 계정","foundItemCount":0,"lostItemCount":0}}"#)
            default: return (403, #"{"success":false,"message":"인증 필요"}"#)
            }
        }
        func suspendedLogin() async throws {
            do {
                _ = try await api.login(email: "member@konkuk.ac.kr", password: "correct")
                throw TestFailure(description: "Suspension must not become a successful login")
            } catch APIError.suspendedAccount {}
        }
        try await suspendedLogin()
        let suspendedCredentials = try store.load(for: base)
        try expect(!api.hasCredentials && suspendedCredentials == nil,
                   "Withdrawal credentials must not be persisted or mark the account as logged in")
        try expect(profileReads.value == 0, "Suspended login must not load profile or register a signed-in session")
        do { _ = try await api.me(); throw TestFailure(description: "Withdrawal token authorized a normal API") }
        catch APIError.loginRequired {}
        try await api.withdraw()
        try expect(captured.last?.method == "DELETE" && captured.last?.path == "/api/v1/auth/withdraw"
                   && captured.last?.authorization == "Bearer withdraw-only", "Dedicated token is sent only to DELETE withdrawal")
        try expect(refreshes.value == 0 && !api.hasCredentials, "Dedicated withdrawal must never try normal token refresh")
        do { try await api.withdraw(); throw TestFailure(description: "Completed token remained usable") }
        catch APIError.loginRequired {}
        try expect(withdrawals.value == 1, "Successful withdrawal discards its token")

        try await suspendedLogin()
        api.cancelWithdrawal()
        do { try await api.withdraw(); throw TestFailure(description: "Cancelled token remained usable") }
        catch APIError.loginRequired {}
        try await suspendedLogin()
        do { _ = try await api.login(email: "member@konkuk.ac.kr", password: "wrong"); throw TestFailure(description: "Wrong password accepted") }
        catch let error as APIError { try expect(error.statusCode == 400, "Wrong password is not a suspension challenge") }
        do { try await api.withdraw(); throw TestFailure(description: "Previous challenge survived a new login") }
        catch APIError.loginRequired {}

        try await suspendedLogin()
        failure.increment()
        do { try await api.withdraw(); throw TestFailure(description: "Expired withdrawal accepted") }
        catch let error as APIError { try expect(error.statusCode == 403, "Expiry must reach the login screen as an error") }
        do { try await api.withdraw(); throw TestFailure(description: "Failed token remained usable") }
        catch APIError.loginRequired {}
        try expect(refreshes.value == 0, "An expired dedicated token cannot be replaced by general credentials")

        try await suspendedLogin()
        try api.updateBaseURL("http://other-withdrawal-contract.invalid")
        do { try await api.withdraw(); throw TestFailure(description: "Token crossed server environments") }
        catch APIError.loginRequired {}
        try api.updateBaseURL(base)
        try await suspendedLogin()
        let fresh = try await api.login(email: "member@konkuk.ac.kr", password: "fresh")
        try expect(fresh.id == 25 && api.hasCredentials, "Same email may log in as a new account ID")
        let freshCredentials = try store.load(for: base)
        try expect(freshCredentials?.accessToken == "fresh-access", "Normal login still persists normal tokens")
        do { try await api.withdraw(); throw TestFailure(description: "Normal withdrawal failure was ignored") }
        catch let error as APIError { try expect(error.statusCode == 403 && api.hasCredentials, "Normal withdrawal failure keeps the signed-in session") }
        StubURLProtocol.handler = { request in
            captured.record(request)
            return (200, #"{"success":true,"message":"탈퇴 완료"}"#)
        }
        try await api.withdraw()
        let removedCredentials = try store.load(for: base)
        try expect(captured.last?.authorization == "Bearer fresh-access" && !api.hasCredentials && removedCredentials == nil,
                   "Ordinary withdrawal still uses the access token and clears Keychain only on success")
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
        let captured = CapturedRequests()
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            // A deployment without the notification mode: the missing route surfaces as this 500.
            if request.url!.host == "legacy-server.invalid" {
                return (500, #"{"success":false,"message":"요청 처리 중 서버 내부 오류가 발생했습니다. [예외타입: NoResourceFoundException] [원인타입: NoResourceFoundException] [원인메시지: No static resource api/v1/notifications.]"}"#)
            }
            if path == "/api/v1/notifications" {
                captured.record(request)
                return (200, #"{"success":true,"message":"알림 조회 성공","data":{"items":[{"id":"bb2cd3b6-a030-442a-bc09-90be0202b1db","type":"CHAT","roomId":6,"messageId":35,"title":"김건우 · 지갑","body":"안녕하세요","sequence":4,"createdAt":"2026-11-10T12:21:07.538945Z","readAt":null,"unreadMessages":1}],"snapshotSequence":4,"nextBeforeSequence":null}}"#)
            }
            if path == "/api/v1/notifications/unread-count" {
                captured.record(request)
                return (200, #"{"success":true,"message":"미읽음 알림 조회 성공","data":{"count":2}}"#)
            }
            if path == "/api/v1/notifications/bb2cd3b6-a030-442a-bc09-90be0202b1db/read" {
                captured.record(request)
                return (200, #"{"success":true,"message":"알림 읽음 처리 성공","data":null}"#)
            }
            if path == "/api/v1/notifications/74969c13-acf5-4428-b862-31adee91fc08/read" {
                return (404, #"{"success":false,"message":"알림을 찾을 수 없습니다."}"#)
            }
            if path == "/api/v1/notifications/read-all" {
                captured.record(request)
                return (200, #"{"success":true,"message":"알림 읽음 처리 성공","data":{"updated":3}}"#)
            }
            if path == "/api/v1/users/me/notification-settings" {
                captured.record(request)
                return (200, #"{"success":true,"message":"알림 설정","data":{"chatEnabled":false,"commentEnabled":true,"similarItemEnabled":true,"similarityThreshold":0.50,"quietHours":{"enabled":true,"start":"22:30:00","end":"08:00:00","timeZone":"Asia/Seoul"}}}"#)
            }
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
            if path == "/api/v1/chat/rooms/7" {
                captured.record(request)
                return (200, #"{"success":true,"message":"채팅방 상세","data":{"id":7,"creatorId":1,"recipientId":3,"createdAt":"2026-10-24T08:00:00Z","postType":"FOUND","postId":4,"postTitle":"검은 지갑","otherUserName":"이수민","unreadMessageCount":1}}"#)
            }
            if path == "/api/v1/chat/rooms/7/membership" {
                captured.record(request)
                return (200, #"{"success":true,"message":"채팅방 나가기 성공","data":null}"#)
            }
            if path == "/api/v1/chat/rooms/99" {
                return (403, #"{"success":false,"message":"채팅방 참여자가 아닙니다."}"#)
            }
            if path == "/api/v1/admin/reports" {
                captured.record(request)
                return (200, #"{"success":true,"message":"신고 목록","data":{"items":[{"id":5,"postType":"FOUND","postId":4,"status":"RECEIVED","isProcessed":false,"createdAt":"2026-11-09T01:00:00Z"}],"page":0,"size":20,"hasNext":false}}"#)
            }
            if path == "/api/v1/admin/reports/5" {
                captured.record(request)
                return (200, #"{"success":true,"message":"신고 처리 완료","data":{"id":5,"postType":"FOUND","postId":4,"status":"DISMISSED","isProcessed":true,"action":"DISMISS_REPORT","processingNote":"중복","createdAt":"2026-11-09T01:00:00Z"}}"#)
            }
            if path == "/api/v1/admin/users/2/suspension" {
                captured.record(request)
                return (200, #"{"success":true,"message":"회원 이용 제한 상태 변경","data":{"id":2,"email":"a@konkuk.ac.kr","name":"이수민","role":"USER","suspended":true,"createdAt":"2026-10-08T14:10:56"}}"#)
            }
            if path == "/api/v1/admin/posts/LOST/3" {
                captured.record(request)
                return (200, #"{"success":true,"message":"게시글 삭제 완료","data":null}"#)
            }
            if path == "/api/v1/admin/audit-logs" {
                captured.record(request)
                return (200, #"{"success":true,"message":"관리자 작업 이력","data":{"items":[{"id":1,"adminId":6,"action":"DISMISS_REPORT","targetType":"REPORT","targetId":1,"createdAt":"2026-11-09T05:16:00Z"}],"page":1,"size":20,"hasNext":true}}"#)
            }
            if path == "/api/v1/users/me/blocks" {
                captured.record(request)
                return (200, #"{"success":true,"message":"내 차단 목록","data":[{"blockedUserId":2,"createdAt":"2026-10-27T08:00:00Z"}]}"#)
            }
            if path == "/api/v1/users/2/block" && request.httpMethod == "DELETE" {
                captured.record(request)
                return (200, #"{"success":true,"message":"차단 해제","data":null}"#)
            }
            if path == "/api/v1/admin/dashboard" {
                captured.record(request)
                return (403, #"{"success":false,"message":"관리자 권한이 필요합니다."}"#)
            }
            if path == "/api/v1/chat/rooms" {
                let page = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "page" }?.value
                return page == "0"
                    ? (200, #"{"success":true,"message":"목록","data":[{"id":1,"creatorId":1,"recipientId":2,"createdAt":"2026-10-24T08:00:00Z"}]}"#)
                    : (200, #"{"success":true,"message":"목록","data":[{"id":7,"creatorId":1,"recipientId":3,"createdAt":"2026-10-24T08:00:00Z","postType":"FOUND","postId":4,"postTitle":"검은 지갑"}]}"#)
            }
            if path == "/api/v1/users/me/push-devices" {
                captured.record(request)
                return request.httpMethod == "PUT" ? (200, #"{"success":true,"message":"등록","data":null}"#) : (405, #"{"success":false,"message":"method"}"#)
            }
            if path == "/api/v1/users/me/push-devices/fid-ABC_123" && request.httpMethod == "DELETE" {
                captured.record(request)
                return (200, #"{"success":true,"message":"해제","data":null}"#)
            }
            if path == "/api/v1/reports" && request.httpMethod == "POST" {
                captured.record(request)
                return (200, #"{"success":true,"message":"신고가 정상적으로 접수되었습니다.","data":{"id":1,"postType":"FOUND","postId":4,"reportedUserId":2,"reason":"OTHER","createdAt":"2026-10-27T08:00:00Z"}}"#)
            }
            if path == "/api/v1/users/2/block" && request.httpMethod == "POST" {
                captured.record(request)
                return (200, #"{"success":true,"message":"차단","data":{"blockedUserId":2,"createdAt":"2026-10-27T08:00:00Z"}}"#)
            }
            if path == "/api/v1/auth/password-reset/request" {
                captured.record(request)
                return (429, #"{"success":false,"message":"요청이 너무 많습니다."}"#)
            }
            if path == "/api/v1/auth/password-reset/verify" {
                captured.record(request)
                return (200, #"{"success":true,"message":"확인","data":{"resetToken":"tok-1","expiresInSeconds":600}}"#)
            }
            if path == "/api/v1/auth/password-reset/confirm" {
                return (400, #"{"success":false,"message":"입력 오류","errors":{"newPassword":"영문과 숫자를 포함한 6~72자","newPasswordConfirm":"비밀번호가 일치하지 않습니다."}}"#)
            }
            return (400, #"{"success":false,"message":"입력 오류","errors":{"title":"제목을 입력해 주세요."}}"#)
        }
        StubURLProtocol.responseHeaders = { request in request.url!.path.hasSuffix("/password-reset/request") ? ["Retry-After": "30"] : [:] }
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
        catch let error as APIError {
            try expect(error.localizedDescription == "제목을 입력해 주세요." && error.fieldErrors["title"] != nil && error.statusCode == 400, "Validation fields must reach users")
        }
        try expect(api.imageURL("/uploads/test.jpg")?.absoluteString == base + "/uploads/test.jpg", "Relative image URLs use selected server")
        // Push devices (server docs/push-notifications.md): PUT with platform + installationId, DELETE by path.
        try await api.registerPushDevice(installationID: " fid-ABC_123 ")
        let registration = captured.last!
        let registrationBody = try JSONSerialization.jsonObject(with: registration.body) as! [String: String]
        try expect(registration.method == "PUT" && registrationBody == ["platform": "IOS", "installationId": "fid-ABC_123"] && registration.authorization == "Bearer new",
                   "Device registration must send the trimmed installation ID with the platform and the JWT")
        try await api.unregisterPushDevice(installationID: "fid-ABC_123")
        try expect(captured.last!.method == "DELETE" && captured.last!.path == "/api/v1/users/me/push-devices/fid-ABC_123", "Device removal targets the installation path")
        do { _ = try await api.registerPushDevice(installationID: " "); throw TestFailure(description: "Blank installation ID accepted") }
        catch is APIError {}
        // Single-room lookup (server PR #56) for push deep links; 403 (not a member / no such room) → nil.
        let roomSeven = try await api.findRoom(id: 7)
        try expect(captured.last!.method == "GET" && captured.last!.path == "/api/v1/chat/rooms/7" && captured.last!.authorization == "Bearer new",
                   "Room lookup uses the single-room endpoint with the JWT")
        let missingRoom = try await api.findRoom(id: 99)
        try expect(roomSeven?.postId == 4 && roomSeven?.partnerName == "이수민" && roomSeven?.unreadTotal == 1 && missingRoom == nil,
                   "Room detail decodes the partner name and unread total; forbidden rooms return nil")

        // Admin API (server PR #59): paging query, status filter, PATCH bodies, DELETE path, 403 for non-admins.
        let reports = try await api.adminReports(status: .received, page: 2, size: 500)
        let reportsQuery = URLComponents(string: "http://x" + captured.last!.path + "?" + (captured.last!.query ?? ""))?.queryItems ?? []
        try expect(captured.last!.path == "/api/v1/admin/reports" && reports.items.first?.id == 5 && !reports.hasNext
                   && reportsQuery.contains(where: { $0.name == "status" && $0.value == "RECEIVED" })
                   && reportsQuery.contains(where: { $0.name == "page" && $0.value == "2" })
                   && reportsQuery.contains(where: { $0.name == "size" && $0.value == "100" }), "Report list sends status/page and clamps size to 100")
        let processed = try await api.adminProcessReport(id: 5, action: .dismissReport, note: " 중복 ")
        let processBody = try JSONSerialization.jsonObject(with: captured.last!.body) as! [String: Any]
        try expect(captured.last!.method == "PATCH" && captured.last!.path == "/api/v1/admin/reports/5"
                   && processBody["action"] as? String == "DISMISS_REPORT" && processBody["note"] as? String == "중복"
                   && processed.completedActionLabel == "신고 반려", "Report processing PATCH body and response")
        let suspended = try await api.adminSetSuspension(userID: 2, suspended: true, reason: "")
        let suspensionBody = try JSONSerialization.jsonObject(with: captured.last!.body) as! [String: Any]
        try expect(captured.last!.method == "PATCH" && suspensionBody["suspended"] as? Bool == true && suspensionBody["note"] == nil
                   && suspensionBody["reason"] == nil && suspended.suspended, "Suspension PATCH omits a blank reason")
        try await api.adminDeletePost(type: .lost, id: 3, note: "광고")
        try expect(captured.last!.method == "DELETE" && captured.last!.path == "/api/v1/admin/posts/LOST/3" && captured.last!.query == "note=%EA%B4%91%EA%B3%A0",
                   "Admin post deletion targets /admin/posts/{TYPE}/{id} with an optional note")
        let auditPage = try await api.adminAuditLogs(page: 1)
        try expect(captured.last!.method == "GET" && captured.last!.path == "/api/v1/admin/audit-logs" && captured.last!.query == "page=1&size=20"
                   && auditPage.hasNext && auditPage.items.first?.actionLabel == "신고 반려", "Audit log paging")
        // Block list and unblock (마이페이지 → 차단한 사용자).
        let blocked = try await api.blockedUsers(page: 0)
        try expect(captured.last!.path == "/api/v1/users/me/blocks" && captured.last!.query == "page=0" && blocked.map(\.blockedUserId) == [2], "Block list request")
        try await api.unblock(userID: 2)
        try expect(captured.last!.method == "DELETE" && captured.last!.path == "/api/v1/users/2/block" && captured.last!.authorization == "Bearer new", "Unblock targets the user id")
        // Leaving a chat room hides it for the caller only (server docs/chat-stomp.md).
        try await api.leaveRoom(roomId: 7)
        try expect(captured.last!.method == "DELETE" && captured.last!.path == "/api/v1/chat/rooms/7/membership"
                   && captured.last!.authorization == "Bearer new" && captured.last!.body.isEmpty, "Leaving a room deletes the caller's membership")
        // Notification inbox and settings (server PR #61).
        let inbox = try await api.notifications()
        try expect(captured.last!.path == "/api/v1/notifications" && captured.last!.query == "limit=20" && inbox.items.first?.roomId == 6
                   && captured.last!.authorization == "Bearer new", "First inbox page sends no cursor")
        _ = try await api.notifications(limit: 500, snapshot: 4, before: 2)
        try expect(captured.last!.query == "limit=100&snapshotSequence=4&beforeSequence=2", "Next pages send the snapshot with the cursor; limit is capped")
        do { _ = try await api.notifications(snapshot: 4); throw TestFailure(description: "Half a cursor accepted") } catch is APIError {}
        let unreadRooms = try await api.unreadNotificationCount()
        try expect(unreadRooms == 2 && captured.last!.path == "/api/v1/notifications/unread-count", "Unread count request")
        try await api.markNotificationRead(id: "bb2cd3b6-a030-442a-bc09-90be0202b1db")
        try expect(captured.last!.method == "PATCH" && captured.last!.path.hasSuffix("/bb2cd3b6-a030-442a-bc09-90be0202b1db/read"), "Reading one notification")
        do { try await api.markNotificationRead(id: "../users/me"); throw TestFailure(description: "Non-UUID id accepted") } catch is APIError {}
        do { try await api.markNotificationRead(id: "74969c13-acf5-4428-b862-31adee91fc08"); throw TestFailure(description: "404 accepted") }
        catch let error as APIError { try expect(!error.isUnsupported && error.statusCode == 404 && error.localizedDescription == "알림을 찾을 수 없습니다.", "A missing notification is not an unsupported server") }
        let updated = try await api.markAllNotificationsRead(through: 4)
        let readAllBody = try JSONSerialization.jsonObject(with: captured.last!.body) as! [String: Any]
        try expect(updated == 3 && captured.last!.method == "PATCH" && readAllBody["throughSequence"] as? Int == 4 && readAllBody.count == 1, "Read-all sends the snapshot the user saw")
        let currentSettings = try await api.notificationSettings()
        try expect(captured.last!.method == "GET" && !currentSettings.chatEnabled && currentSettings.quietHours.enabled, "Settings request")
        var quietPatch = NotificationSettingsPatch(chatEnabled: false)
        quietPatch.quietHours = .init(enabled: true, start: "22:30:00", end: "08:00:00", timeZone: "Asia/Seoul")
        _ = try await api.updateNotificationSettings(quietPatch)
        let settingsBody = try JSONSerialization.jsonObject(with: captured.last!.body) as! [String: Any]
        try expect(captured.last!.method == "PATCH" && settingsBody["chatEnabled"] as? Bool == false && settingsBody.count == 2
                   && (settingsBody["quietHours"] as? [String: Any])?["start"] as? String == "22:30:00", "Settings PATCH omits untouched fields")
        let legacyBase = "http://legacy-server.invalid:18081"
        try store.save(AuthTokens(accessToken: "legacy", refreshToken: "legacy-refresh"), for: legacyBase)
        let legacyAPI = APIClient(baseURL: legacyBase, session: session, tokenStore: store)
        do { _ = try await legacyAPI.notifications(); throw TestFailure(description: "Missing route accepted") }
        catch let error as APIError { try expect(error.isUnsupported && error.localizedDescription.contains("지원하지 않습니다"), "A server without the inbox is reported as unsupported") }
        do { _ = try await legacyAPI.notificationSettings(); throw TestFailure(description: "Missing route accepted") }
        catch let error as APIError { try expect(error.isUnsupported, "Settings on a server without the feature") }
        do { _ = try await api.adminDashboard(); throw TestFailure(description: "403 accepted") }
        catch let error as APIError { try expect(error.statusCode == 403 && error.localizedDescription == "관리자 권한이 필요합니다.", "Non-admin 403 surfaces the server message") }        // Reports and blocks (server docs/report-block.md).
        let receipt = try await api.report(type: .found, id: 4, reason: .other, detail: "  ")
        let reportBody = try JSONSerialization.jsonObject(with: captured.last!.body) as! [String: Any]
        try expect(reportBody["postType"] as? String == "FOUND" && reportBody["postId"] as? Int == 4 && reportBody["reason"] as? String == "OTHER"
                   && reportBody["detail"] == nil && receipt.reason == "OTHER", "Reports send server enum values and omit blank detail")
        let block = try await api.block(userID: 2)
        try expect(block.blockedUserId == 2 && captured.last!.method == "POST", "Blocking posts to the author's user id")
        // Password reset: Retry-After on 429, token on verify, field errors on confirm.
        do { try await api.requestPasswordReset(email: "student@konkuk.ac.kr"); throw TestFailure(description: "429 accepted") }
        catch APIError.rateLimited(let message, let retryAfter) {
            try expect(message == "요청이 너무 많습니다." && retryAfter == 30 && captured.last!.authorization == nil, "Rate limits carry Retry-After and no JWT")
        }
        let resetToken = try await api.verifyPasswordReset(email: "student@konkuk.ac.kr", authCode: "012345")
        try expect(resetToken == "tok-1", "Verify returns the reset token")
        let verifyBody = try JSONSerialization.jsonObject(with: captured.last!.body) as! [String: String]
        try expect(verifyBody == ["email": "student@konkuk.ac.kr", "authCode": "012345"], "Verify sends email and authCode")
        do { try await api.confirmPasswordReset(resetToken: "tok-1", newPassword: "a", newPasswordConfirm: "b"); throw TestFailure(description: "400 accepted") }
        catch APIError.invalidFields(_, let fields, let status) {
            try expect(status == 400 && fields["newPasswordConfirm"] == "비밀번호가 일치하지 않습니다." && fields.count == 2, "Confirm field errors are keyed by field")
        }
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
/// URLSession hands URLProtocol a body stream rather than `httpBody`; collect it for assertions.
private struct CapturedRequest {
    let method: String
    let path: String
    let query: String?
    let authorization: String?
    let body: Data
    init(_ request: URLRequest) {
        method = request.httpMethod ?? ""
        path = request.url?.path ?? ""
        query = request.url?.query
        authorization = request.value(forHTTPHeaderField: "Authorization")
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096); defer { buffer.deallocate() }
            while stream.hasBytesAvailable {
                let read = stream.read(buffer, maxLength: 4096)
                guard read > 0 else { break }
                data.append(buffer, count: read)
            }
        }
        body = data
    }
}
private final class CapturedRequests {
    private let lock = NSLock()
    private var requests: [CapturedRequest] = []
    func record(_ request: URLRequest) { lock.lock(); defer { lock.unlock() }; requests.append(CapturedRequest(request)) }
    var last: CapturedRequest? { lock.lock(); defer { lock.unlock() }; return requests.last }
}
private final class StubURLProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, String))?
    static var responseHeaders: ((URLRequest) -> [String: String])?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let result = Self.handler!(request)
        var headers = ["Content-Type": "application/json"]
        Self.responseHeaders?(request).forEach { headers[$0.key] = $0.value }
        let response = HTTPURLResponse(url: request.url!, statusCode: result.0, httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(result.1.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
