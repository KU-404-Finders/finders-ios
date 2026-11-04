import Foundation

/// Server `ReportReason` codes and labels (server docs/report-block.md). The Android report dialog
/// shows the same five lines in this order.
enum ReportReason: String, Codable, CaseIterable, Identifiable {
    case spamAdvertisement = "SPAM_ADVERTISEMENT"
    case inappropriateContent = "INAPPROPRIATE_CONTENT"
    case falseInformation = "FALSE_INFORMATION"
    case unrelatedContent = "UNRELATED_CONTENT"
    case other = "OTHER"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .spamAdvertisement: return "스팸 또는 광고성 게시글"
        case .inappropriateContent: return "부적절한 내용"
        case .falseInformation: return "허위 정보"
        case .unrelatedContent: return "분실물/습득물과 관련 없는 게시글"
        case .other: return "기타"
        }
    }
}

/// `GET /api/v1/reports/reasons` row.
struct ReportReasonOption: Decodable, Hashable {
    let code: String
    let label: String
}

/// `POST /api/v1/reports` and `GET /api/v1/reports/me` row. `reason` stays a string so an added
/// server code never breaks decoding.
struct ReportReceipt: Decodable, Identifiable, Hashable {
    let id: Int64
    let postType: String
    let postId: Int64
    let postTitle: String?
    let reportedUserId: Int64?
    let reason: String
    let reasonLabel: String?
    let detail: String?
    let status: String?
    let createdAt: String
}

/// `POST /api/v1/users/{id}/block` and `GET /api/v1/users/me/blocks` row.
struct BlockReceipt: Decodable, Identifiable, Hashable {
    let blockedUserId: Int64
    let createdAt: String
    var id: Int64 { blockedUserId }
}
