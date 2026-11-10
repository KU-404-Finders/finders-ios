import Foundation

// Server PR #59 (2026-11-09, docs/admin/README.md): ADMIN accounts use `/api/v1/admin/**`.
// Records mirror `AdminDtos`; enum-valued fields stay strings so a server addition never breaks decoding.

/// `AdminDtos.PageResult`: `items` plus `hasNext`, unlike the Spring `Page` used elsewhere.
struct AdminPage<T: Decodable>: Decodable {
    let items: [T]
    let page: Int
    let size: Int
    let hasNext: Bool
}

/// `GET /api/v1/admin/dashboard`.
struct AdminDashboard: Decodable, Equatable {
    let pendingReportCount: Int64
    let userCount: Int64
    let lostPostCount: Int64
    let foundPostCount: Int64
}

/// `ReportStatus` on the server; `rawValue` is the `status` query value.
enum AdminReportStatus: String, CaseIterable, Identifiable {
    case received = "RECEIVED", dismissed = "DISMISSED", actionTaken = "ACTION_TAKEN"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .received: return "미처리"
        case .dismissed: return "반려"
        case .actionTaken: return "조치 완료"
        }
    }
}

/// `AdminReportAction`; labels match the server enum and the Android buttons.
enum AdminReportAction: String, CaseIterable, Identifiable {
    case dismissReport = "DISMISS_REPORT", deletePost = "DELETE_POST", suspendUser = "SUSPEND_USER"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .dismissReport: return "신고 반려"
        case .deletePost: return "게시글 삭제"
        case .suspendUser: return "사용자 이용 제한"
        }
    }
    static func label(for rawValue: String?) -> String? {
        guard let rawValue else { return nil }
        return AdminReportAction(rawValue: rawValue)?.label ?? rawValue
    }
}

/// `AdminDtos.ReportView`.
struct AdminReport: Decodable, Identifiable, Hashable {
    let id: Int64
    let reporterId: Int64?
    let reporterName: String?
    let reportedUserId: Int64?
    let reportedUserName: String?
    let postType: String?
    let postId: Int64?
    let postTitle: String?
    let reason: String?
    let reasonCode: String?
    let detail: String?
    let status: String?
    let isProcessed: Bool?
    let processedAction: String?
    let action: String?
    let processedBy: Int64?
    let processedAt: String?
    let processingNote: String?
    let createdAt: String?

    var processed: Bool { isProcessed ?? (status != nil && status != AdminReportStatus.received.rawValue) }
    /// Server label when present, otherwise the shared `ReportReason` label, otherwise the raw code.
    var reasonLabel: String {
        if let reason, !reason.isEmpty { return reason }
        if let reasonCode { return ReportReason(rawValue: reasonCode)?.label ?? reasonCode }
        return "사유 없음"
    }
    var postTitleLabel: String { postTitle.nonBlank ?? "삭제되었거나 제목 없는 게시글" }
    var postKindLabel: String? {
        switch postType?.uppercased() { case "LOST": return "분실물"; case "FOUND": return "습득물"; default: return nil }
    }
    var completedActionLabel: String? {
        guard processed else { return nil }
        return AdminReportAction.label(for: action ?? processedAction) ?? "처리 완료"
    }
    var reporterLabel: String { reporterName.nonBlank ?? "탈퇴한 사용자" }
    var reportedUserLabel: String { reportedUserName.nonBlank ?? "탈퇴한 사용자" }
}

/// `AdminDtos.UserView`; `createdAt` is a LocalDateTime, `suspendedAt` an Instant.
struct AdminUser: Decodable, Identifiable, Hashable {
    let id: Int64
    let email: String?
    let name: String?
    let role: String?
    let suspended: Bool
    let suspensionReason: String?
    let suspendedAt: String?
    let createdAt: String?

    var isAdmin: Bool { role?.uppercased() == "ADMIN" }
    var nameLabel: String { name.nonBlank ?? "이름 없음" }
}

/// `AdminDtos.PostView` for the post-management list.
struct AdminPost: Decodable, Identifiable, Hashable {
    let postType: String
    let id: Int64
    let title: String?
    let content: String?
    let userId: Int64?
    let userName: String?
    let imageUrl: String?
    let itemStatus: String?
    let createdAt: String?

    var itemType: ItemType? { ItemType(rawValue: postType.lowercased()) }
    var titleLabel: String { title.nonBlank ?? "제목 없음" }
}

/// `AdminDtos.AuditView` (`GET /api/v1/admin/audit-logs`). The server writes `action` as
/// DISMISS_REPORT / DELETE_POST / SUSPEND_USER / RESTORE_USER and `targetType` as REPORT / USER / POST.
struct AdminAudit: Decodable, Identifiable, Hashable {
    let id: Int64
    let adminId: Int64?
    let action: String
    let targetType: String?
    let targetId: Int64?
    let postType: String?
    let note: String?
    let createdAt: String?

    var actionLabel: String {
        switch action {
        case "RESTORE_USER": return "이용 제한 해제"
        default: return AdminReportAction(rawValue: action)?.label ?? action
        }
    }
    var targetLabel: String {
        let kind: String
        switch targetType?.uppercased() {
        case "REPORT": kind = "신고"
        case "USER": kind = "회원"
        case "POST":
            switch postType?.uppercased() { case "LOST": kind = "분실물 게시글"; case "FOUND": kind = "습득물 게시글"; default: kind = "게시글" }
        default: kind = targetType ?? "대상"
        }
        return targetId.map { "\(kind) #\($0)" } ?? kind
    }
}

enum AdminDate {
    /// "2026.09.22 18:30" like the Android admin cards; falls back to the raw prefix.
    static func display(_ value: String?) -> String {
        guard let value else { return "-" }
        guard let date = ServerDate.parse(value) else { return String(value.prefix(16)) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.timeZone = TimeZone(identifier: "Asia/Seoul")
        formatter.dateFormat = "yyyy.MM.dd HH:mm"
        return formatter.string(from: date)
    }
}

extension Optional where Wrapped == String {
    /// The trimmed string, or nil when missing or whitespace only (servers send null, "" and " " alike).
    var nonBlank: String? {
        guard let value = self?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }
}
