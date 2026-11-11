import Foundation

enum ItemType: String, Codable, CaseIterable, Identifiable, Hashable {
    case lost, found
    var id: String { rawValue }
    var title: String { noun }
    var noun: String { self == .lost ? "분실물" : "습득물" }
    var path: String { self == .lost ? "lost-items" : "found-items" }
}

enum ItemStatus: String, Codable, CaseIterable {
    case searching = "SEARCHING"
    case returned = "RETURNED"
    var title: String { self == .searching ? "미해결" : "해결됨" }
}

enum LocationType: String, Codable, CaseIterable, Identifiable {
    case indoor = "INDOOR", outdoor = "OUTDOOR"
    var id: String { rawValue }
    var title: String { self == .indoor ? "내부" : "외부" }
}

struct IndoorSpot: Codable, Hashable {
    var buildingName: String
    var floor: Int
    var sortOrder: Int? = nil
    var label: String { "\(buildingName) \(floor < 0 ? "B\(-floor)" : "\(floor)")층" }
}

struct OutdoorPoint: Codable, Hashable {
    var latitude: Double
    var longitude: Double
    var sortOrder: Int? = nil
}

/// Both list and detail payloads use the same server field names. The endpoint supplies `type`.
struct FinderItem: Decodable, Identifiable, Hashable {
    var id: Int64
    var type: ItemType = .lost
    var title: String
    var kind: String
    var content: String = ""
    var imageUrl: String? = nil
    var itemStatus: ItemStatus = .searching
    var createdAt: String
    var updatedAt: String? = nil
    var userId: Int64? = nil
    var userName: String? = nil
    var locationType: LocationType? = nil
    var buildingName: String? = nil
    var floor: Int? = nil
    var latitude: Double? = nil
    var longitude: Double? = nil
    var associatedBuildingNames: [String] = []
    var indoorSpots: [IndoorSpot] = []
    var outdoorPoints: [OutdoorPoint] = []

    var stableID: String { "\(type.rawValue)-\(id)" }
    var isReturned: Bool { itemStatus == .returned }
    var locationLabel: String {
        if let buildingName, !buildingName.isEmpty {
            if let floor { return IndoorSpot(buildingName: buildingName, floor: floor).label }
            return buildingName
        }
        if !indoorSpots.isEmpty { return indoorSpots.map(\.label).joined(separator: ", ") }
        if !associatedBuildingNames.isEmpty { return associatedBuildingNames.joined(separator: ", ") }
        if latitude != nil || !outdoorPoints.isEmpty { return "외부 위치" }
        return "위치 정보 확인 필요"
    }
    var symbolName: String { ItemCategory.symbol(for: kind) }
    var dateLabel: String { ServerDate.relative(createdAt) }

    enum CodingKeys: String, CodingKey {
        case id, title, kind, content, imageUrl, itemStatus, createdAt, updatedAt, userId, userName
        case locationType, buildingName, floor, latitude, longitude, associatedBuildingNames, indoorSpots, outdoorPoints
    }

    init(id: Int64, type: ItemType, title: String, kind: String, content: String = "", imageUrl: String? = nil,
         itemStatus: ItemStatus = .searching, createdAt: String, userId: Int64? = nil, userName: String? = nil,
         buildingName: String? = nil, floor: Int? = nil, latitude: Double? = nil, longitude: Double? = nil,
         associatedBuildingNames: [String] = [], indoorSpots: [IndoorSpot] = [], outdoorPoints: [OutdoorPoint] = []) {
        self.id = id; self.type = type; self.title = title; self.kind = kind; self.content = content
        self.imageUrl = imageUrl; self.itemStatus = itemStatus; self.createdAt = createdAt
        self.userId = userId; self.userName = userName; self.buildingName = buildingName; self.floor = floor
        self.latitude = latitude; self.longitude = longitude; self.associatedBuildingNames = associatedBuildingNames
        self.indoorSpots = indoorSpots; self.outdoorPoints = outdoorPoints
        self.locationType = buildingName != nil || !indoorSpots.isEmpty ? .indoor : (latitude != nil ? .outdoor : nil)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int64.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        kind = try c.decode(String.self, forKey: .kind)
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        imageUrl = try c.decodeIfPresent(String.self, forKey: .imageUrl)
        itemStatus = try c.decode(ItemStatus.self, forKey: .itemStatus)
        createdAt = try c.decode(String.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
        userId = try c.decodeIfPresent(Int64.self, forKey: .userId)
        userName = try c.decodeIfPresent(String.self, forKey: .userName)
        locationType = try c.decodeIfPresent(LocationType.self, forKey: .locationType)
        buildingName = try c.decodeIfPresent(String.self, forKey: .buildingName)
        floor = try c.decodeIfPresent(Int.self, forKey: .floor)
        latitude = try c.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try c.decodeIfPresent(Double.self, forKey: .longitude)
        associatedBuildingNames = try c.decodeIfPresent([String].self, forKey: .associatedBuildingNames) ?? []
        indoorSpots = try c.decodeIfPresent([IndoorSpot].self, forKey: .indoorSpots) ?? []
        outdoorPoints = try c.decodeIfPresent([OutdoorPoint].self, forKey: .outdoorPoints) ?? []
    }

    func matches(query: String, category: String? = nil) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return (category == nil || category == "전체" || ItemCategory.canonical(kind) == ItemCategory.canonical(category!)) &&
            (query.isEmpty || "\(title) \(kind) \(content) \(locationLabel)".localizedCaseInsensitiveContains(query))
    }
}

enum ItemCategory {
    static let all = ["전자기기", "지갑/카드", "의류/패션잡화", "가방/파우치", "책/문구/서류", "텀블러/컵", "우산", "열쇠/키링", "기타"]
    static func canonical(_ kind: String) -> String {
        let aliases: [(String, [String])] = [
            ("전자기기", ["전자", "이어폰", "헤드폰", "에어팟", "마우스", "노트북", "휴대폰", "충전", "태블릿"]),
            ("지갑/카드", ["지갑", "카드", "학생증", "신분증"]),
            ("의류/패션잡화", ["의류", "잡화", "옷", "모자", "장갑", "목도리", "신발"]),
            ("가방/파우치", ["가방", "파우치", "에코백", "백팩"]),
            ("책/문구/서류", ["책", "도서", "문구", "서류", "필통", "노트", "펜"]),
            ("텀블러/컵", ["텀블러", "컵", "물병"]), ("우산", ["우산"]), ("열쇠/키링", ["열쇠", "키링"])
        ]
        return aliases.first(where: { entry in entry.1.contains(where: kind.localizedCaseInsensitiveContains) })?.0 ?? kind
    }
    /// Board filter: free-text kinds are matched through `canonical`; "기타" collects every kind that
    /// maps to none of the named categories.
    static func matches(kind: String, category: String) -> Bool {
        let resolved = canonical(kind)
        if category == "기타" { return !all.dropLast().contains(resolved) }
        return resolved == category
    }
    static func symbol(for kind: String) -> String {
        if kind.contains("이어") || kind.contains("에어팟") { return "airpodspro" }
        if kind.contains("전자") || kind.contains("휴대") || kind.contains("기기") { return "headphones" }
        if kind.contains("지갑") { return "wallet.bifold.fill" }
        if kind.contains("카드") || kind.contains("학생증") { return "creditcard.fill" }
        if kind.contains("가방") { return "bag.fill" }
        if kind.contains("의류") || kind.contains("옷") { return "tshirt.fill" }
        if kind.contains("우산") { return "umbrella.fill" }
        if kind.contains("책") || kind.contains("도서") { return "book.closed.fill" }
        if kind.contains("열쇠") { return "key.fill" }
        if kind.contains("텀블러") || kind.contains("컵") { return "cup.and.saucer.fill" }
        return "shippingbox.fill"
    }
}

struct ItemDraft {
    var title = ""
    var kind = "전자기기"
    var content = ""
    var locationType: LocationType = .indoor
    var buildingName = "상허기념도서관"
    var floor = 1
    var latitude = 37.5435
    var longitude = 127.0750
    var indoorSpots: [IndoorSpot] = []
    var outdoorPoints: [OutdoorPoint] = []

    init() {}
    init(item: FinderItem) {
        title = item.title; kind = item.kind; content = item.content
        locationType = item.locationType ?? (item.indoorSpots.isEmpty ? .outdoor : .indoor)
        buildingName = item.buildingName ?? item.indoorSpots.first?.buildingName ?? "상허기념도서관"
        floor = item.floor ?? item.indoorSpots.first?.floor ?? 1
        latitude = item.latitude ?? item.outdoorPoints.first?.latitude ?? 37.5435
        longitude = item.longitude ?? item.outdoorPoints.first?.longitude ?? 127.0750
        indoorSpots = item.indoorSpots; outdoorPoints = item.outdoorPoints
    }

    func validated(type: ItemType, hasImage: Bool, isEditing: Bool) throws {
        guard (2...100).contains(title.trimmingCharacters(in: .whitespacesAndNewlines).count) else {
            throw APIError.validation("제목은 2자 이상 100자 이하여야 합니다.")
        }
        guard !kind.isEmpty, kind.count <= 50 else { throw APIError.validation("분류는 1자 이상 50자 이하여야 합니다.") }
        guard (5...2000).contains(content.trimmingCharacters(in: .whitespacesAndNewlines).count) else {
            throw APIError.validation("상세 내용은 5자 이상 2000자 이하여야 합니다.")
        }
        guard type != .found || hasImage || isEditing else { throw APIError.validation("습득물 사진은 필수입니다.") }
        if type == .lost {
            guard !indoorSpots.isEmpty || !outdoorPoints.isEmpty else {
                throw APIError.validation("위치 정보가 올바르지 않습니다.")
            }
            guard indoorSpots.allSatisfy({ !$0.buildingName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.floor != 0 }) else {
                throw APIError.validation("위치 정보가 올바르지 않습니다.")
            }
            guard outdoorPoints.allSatisfy({ (-90...90).contains($0.latitude) && (-180...180).contains($0.longitude) }) else {
                throw APIError.validation("위치 정보가 올바르지 않습니다.")
            }
        } else if locationType == .indoor {
            guard !buildingName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, floor != 0 else {
                throw APIError.validation("위치 정보가 올바르지 않습니다.")
            }
        } else if !(-90...90).contains(latitude) || !(-180...180).contains(longitude) {
            throw APIError.validation("습득 위치를 선택해주세요.")
        }
        guard indoorSpots.count <= 3, outdoorPoints.count <= 10 else {
            throw APIError.validation("위치 정보가 올바르지 않습니다.")
        }
    }
}

struct UserProfile: Codable, Identifiable, Hashable {
    let id: Int64
    let email: String
    let name: String
    let foundItemCount: Int
    let lostItemCount: Int
    /// Server PR #59 (2026-11-09) adds `role` ("USER"/"ADMIN"), `admin` and `suspended` to /users/me;
    /// older servers omit them, so all three are optional.
    var role: String? = nil
    var admin: Bool? = nil
    var suspended: Bool? = nil
    var isAdmin: Bool { admin == true || role?.uppercased() == "ADMIN" }
    var isSuspended: Bool { suspended == true }
}

struct ItemComment: Codable, Identifiable, Hashable {
    let id: Int64
    let authorUserId: Int64
    let authorName: String
    let content: String
    let createdAt: String
}

enum MatchStatus: String, Codable { case calculating = "CALCULATING", completed = "COMPLETED", failed = "FAILED" }
struct ItemMatch: Identifiable, Hashable {
    let item: FinderItem
    let locationScore: Double
    let textScore: Double?
    let imageScore: Double?
    let totalScore: Double?
    let weightsCase: String?
    var id: String { item.stableID }
    var scoreLabel: String { totalScore.map { "유사도 \(Int(($0 * 100).rounded()))" } ?? "위치 기반 추천" }
}
struct MatchResult { let status: MatchStatus; let matches: [ItemMatch] }

struct ChatRoom: Codable, Identifiable, Hashable {
    let id: Int64
    let creatorId: Int64
    let recipientId: Int64
    let createdAt: String
    // Post-scoped rooms and list previews (server PR #49); nil for rooms created before the change.
    var postType: String? = nil
    var postId: Int64? = nil
    var postTitle: String? = nil
    var roomName: String? = nil
    var lastMessageId: Int64? = nil
    var lastMessage: String? = nil
    var lastMessageAt: String? = nil
    var lastMessageSenderId: Int64? = nil
    // Server PR #56: the other participant's current name and the caller's own unread total.
    var otherUserName: String? = nil
    var unreadMessageCount: Int? = nil
    func partnerID(currentUserID: Int64) -> Int64 { currentUserID == creatorId ? recipientId : creatorId }
    /// The partner's name when the server sends one ("탈퇴한 사용자" for deleted accounts).
    var partnerName: String? {
        let name = otherUserName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? nil : name
    }
    /// Post title first (Android ChatListScreen); rooms without one show the partner's name instead of `채팅방 #ID`.
    var displayTitle: String {
        if let postTitle, !postTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return postTitle }
        if let partnerName { return partnerName }
        return "채팅방 #\(id)"
    }
    /// Messages from the partner the current user has not read yet; 0 for servers without the field.
    var unreadTotal: Int { max(0, unreadMessageCount ?? 0) }
    /// The other member of the room; nil when the caller is not one of the two members.
    func partnerID(for me: Int64?) -> Int64? {
        guard let me else { return nil }
        if me == creatorId { return recipientId }
        if me == recipientId { return creatorId }
        return nil
    }
    /// The post the room was opened from; nil for rooms that predate post-scoped chats.
    var post: (type: ItemType, id: Int64)? {
        guard let postId, postId > 0, let type = ItemType(rawValue: (postType ?? "").lowercased()) else { return nil }
        return (type, postId)
    }
    /// Android: `room.lastMessage?.takeIf { it.isNotBlank() } ?: "아직 메시지가 없습니다."`.
    var previewText: String {
        if let lastMessage, !lastMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return lastMessage }
        return "아직 메시지가 없습니다."
    }
    /// Android sorts by `lastMessageAt ?: createdAt`; the server already returns that order.
    var activityAt: String { lastMessageAt ?? createdAt }
}

struct ChatMessage: Codable, Identifiable, Hashable {
    let id: Int64
    let roomId: Int64
    let senderId: Int64
    let content: String
    let createdAt: String
    var unreadCount: Int? = nil
    var postType: String? = nil
    var postId: Int64? = nil
}

struct ChatReadState: Codable {
    let roomId: Int64
    let creatorId: Int64
    let recipientId: Int64
    let creatorLastReadMessageId: Int64?
    let recipientLastReadMessageId: Int64?
}
struct ChatReadReceipt: Codable { let roomId: Int64; let readerId: Int64; let lastReadMessageId: Int64 }

enum ServerDate {
    /// Item timestamps are Korea-local LocalDateTime; chat timestamps are UTC Instant.
    static func parse(_ string: String) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: string) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: string) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Seoul")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter.date(from: String(string.prefix(19)))
    }
    static func relative(_ string: String) -> String {
        guard let date = parse(string) else { return String(string.prefix(10)) }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
