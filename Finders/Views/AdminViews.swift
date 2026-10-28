import SwiftUI
import Combine

// Mirrors Android AdminDashboardScreen.kt, AdminReportListScreen.kt and AdminReportDetailScreen.kt.
// Android keeps `sampleAdminReports` in MainNavGraph memory with no server API; this store does the same.
struct AdminReport: Identifiable, Equatable {
    let id: String
    let reporterName: String
    let reportedUserName: String
    let postTitle: String
    let reason: String
    let createdAt: String
    var isProcessed: Bool
    var processedAction: String? = nil
}

@MainActor
final class AdminReportStore: ObservableObject {
    static let shared = AdminReportStore()
    @Published var reports: [AdminReport] = AdminReportStore.sampleReports
    var pendingCount: Int { reports.filter { !$0.isProcessed }.count }

    func process(id: String, action: String) {
        guard let index = reports.firstIndex(where: { $0.id == id }), !reports[index].isProcessed else { return }
        reports[index].isProcessed = true
        reports[index].processedAction = action
    }

    // Same sample rows as Android `sampleAdminReports`.
    static let sampleReports: [AdminReport] = [
        AdminReport(id: "1", reporterName: "김건국", reportedUserName: "습득자01", postTitle: "에어팟 습득했습니다",
                    reason: "허위 정보", createdAt: "2026.09.22 18:30", isProcessed: false),
        AdminReport(id: "2", reporterName: "이건국", reportedUserName: "사용자02", postTitle: "검정 우산 주웠습니다",
                    reason: "분실물/습득물과 관련 없는 게시글", createdAt: "2026.09.21 14:20", isProcessed: false),
        AdminReport(id: "3", reporterName: "박건국", reportedUserName: "사용자03", postTitle: "학생증 습득",
                    reason: "스팸 또는 광고성 게시글", createdAt: "2026.09.20 10:15", isProcessed: true),
    ]
}

private enum AdminColor {
    static let deepGreen = Color(hex: 0x1B6425)
    static let screenGray = Color(hex: 0xF5F5F5)
    static let textGray = Color(hex: 0x888888)
    static let ink = Color(hex: 0x222222)
    static let red = Color(hex: 0xD32F2F)
}

struct AdminDashboardView: View {
    @ObservedObject private var store = AdminReportStore.shared
    @State private var showReports = false

    var body: some View {
        VStack(spacing: 0) {
            AndroidBackBar(title: "관리자 페이지")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("관리 메뉴").finderFont(20, .bold).foregroundStyle(AdminColor.ink)
                    Text("서비스 운영 및 신고 내역을 관리할 수 있습니다.").finderFont(13).foregroundStyle(AdminColor.textGray)
                    Spacer().frame(height: 4)
                    Button { showReports = true } label: {
                        menuCard(title: "신고 관리", description: "접수된 게시글 및 사용자 신고를 확인합니다.",
                                 countText: "미처리 \(store.pendingCount)건")
                    }
                    // Android: onUserManagementClick / onPostManagementClick default to no-op.
                    Button {} label: { menuCard(title: "사용자 관리", description: "사용자 정보와 이용 제한 상태를 확인합니다.") }
                    Button {} label: { menuCard(title: "게시글 관리", description: "등록된 분실물·습득물 게시글을 관리합니다.") }
                }.buttonStyle(.plain).padding(20)
            }
        }.background(AdminColor.screenGray).toolbar(.hidden, for: .navigationBar).toolbar(.hidden, for: .tabBar)
            .navigationDestination(isPresented: $showReports) { AdminReportListView() }
    }

    private func menuCard(title: String, description: String, countText: String? = nil) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).finderFont(17, .bold).foregroundStyle(AdminColor.ink)
                Text(description).finderFont(13).foregroundStyle(AdminColor.textGray).lineSpacing(5)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let countText {
                Text(countText).finderFont(12, .bold).foregroundStyle(AdminColor.deepGreen)
            } else {
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(hex: 0xC4C4C4))
            }
        }.padding(18).frame(maxWidth: .infinity).background(.white, in: RoundedRectangle(cornerRadius: 14))
            .shadow(color: .black.opacity(0.08), radius: 1, y: 1).contentShape(RoundedRectangle(cornerRadius: 14))
    }
}

struct AdminReportListView: View {
    @ObservedObject private var store = AdminReportStore.shared
    @State private var selected: AdminReport?

    var body: some View {
        VStack(spacing: 0) {
            AndroidBackBar(title: "신고 관리")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("접수된 신고").finderFont(20, .bold).foregroundStyle(AdminColor.ink)
                        Text("신고 내용을 확인하고 처리할 수 있습니다.").finderFont(13).foregroundStyle(AdminColor.textGray)
                    }
                    ForEach(store.reports) { report in
                        Button { selected = report } label: { reportCard(report) }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 20).padding(.vertical, 18)
            }
        }.background(AdminColor.screenGray).toolbar(.hidden, for: .navigationBar).toolbar(.hidden, for: .tabBar)
            .navigationDestination(item: $selected) { report in AdminReportDetailView(reportID: report.id) }
    }

    private func reportCard(_ report: AdminReport) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(report.postTitle).finderFont(16, .bold).foregroundStyle(AdminColor.ink).frame(maxWidth: .infinity, alignment: .leading)
                Text(report.isProcessed ? "처리 완료" : "미처리").finderFont(12, .bold)
                    .foregroundStyle(report.isProcessed ? AdminColor.deepGreen : AdminColor.red)
            }
            Text("신고 사유: \(report.reason)").finderFont(13).foregroundStyle(Color(hex: 0x444444)).padding(.top, 10)
            Text("신고자: \(report.reporterName)").finderFont(12).foregroundStyle(AdminColor.textGray).padding(.top, 6)
            Text("피신고자: \(report.reportedUserName)").finderFont(12).foregroundStyle(AdminColor.textGray)
            Text(report.createdAt).finderFont(11).foregroundStyle(AdminColor.textGray).padding(.top, 8)
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 12))
            .shadow(color: .black.opacity(0.08), radius: 1, y: 1).contentShape(RoundedRectangle(cornerRadius: 12))
    }
}

extension AdminReport: Hashable {
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct AdminReportDetailView: View {
    let reportID: String
    @ObservedObject private var store = AdminReportStore.shared
    @State private var selectedAction: String?

    private var report: AdminReport? { store.reports.first { $0.id == reportID } }
    private var completedAction: String? {
        guard let report else { return nil }
        return report.processedAction ?? (report.isProcessed ? "처리 완료" : nil)
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                AndroidBackBar(title: "신고 상세")
                if let report {
                    ScrollView { content(report).padding(20) }
                } else {
                    Text("신고 정보를 찾을 수 없습니다.").finderFont(14).foregroundStyle(AdminColor.textGray)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(20)
                    Spacer()
                }
            }.allowsHitTesting(selectedAction == nil)
            if let action = selectedAction { actionDialog(action) }
        }.background(AdminColor.screenGray).toolbar(.hidden, for: .navigationBar).toolbar(.hidden, for: .tabBar)
    }

    private func content(_ report: AdminReport) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("신고 #\(report.id)").finderFont(20, .bold).foregroundStyle(AdminColor.ink)
                Spacer()
                Text(completedAction != nil ? "처리 완료" : "미처리").finderFont(13, .bold)
                    .foregroundStyle(completedAction != nil ? AdminColor.deepGreen : AdminColor.red)
            }
            detailCard(title: "신고된 게시글") { detailRow("게시글", report.postTitle) }.padding(.top, 16)
            detailCard(title: "신고 정보") {
                detailRow("신고자", report.reporterName)
                detailRow("피신고자", report.reportedUserName)
                detailRow("신고 사유", report.reason)
                detailRow("신고 일시", report.createdAt)
            }.padding(.top, 12)
            if let completedAction {
                detailCard(title: "처리 결과") {
                    Text(completedAction).finderFont(14, .bold).foregroundStyle(AdminColor.deepGreen)
                }.padding(.top, 12)
            }
            Text("관리자 처리").finderFont(17, .bold).foregroundStyle(AdminColor.ink).padding(.top, 24)
            VStack(spacing: 10) {
                actionButton("신고 반려", color: Color(hex: 0x666666))
                actionButton("게시글 삭제", color: AdminColor.red)
                actionButton("사용자 이용 제한", color: AdminColor.deepGreen)
            }.padding(.top, 12)
        }
    }

    private func actionButton(_ title: String, color: Color) -> some View {
        Button { selectedAction = title } label: {
            Text(title).finderFont(14, .bold).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 50)
                .background(completedAction == nil ? color : color.opacity(0.38), in: RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain).disabled(completedAction != nil)
    }

    private func detailCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).finderFont(16, .bold).foregroundStyle(AdminColor.ink).padding(.bottom, 12)
            content()
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 12)).shadow(color: .black.opacity(0.08), radius: 1, y: 1)
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(label).finderFont(13).foregroundStyle(AdminColor.textGray).frame(width: 90, alignment: .leading)
            Text(value).finderFont(13).foregroundStyle(Color(hex: 0x333333)).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.vertical, 5)
    }

    private func actionDialog(_ action: String) -> some View {
        ZStack {
            Color.black.opacity(0.32).ignoresSafeArea().onTapGesture { selectedAction = nil }
            AndroidAlertCard(title: "\(action) 처리", message: "이 신고를 '\(action)' 상태로 처리하시겠습니까?") {
                HStack(spacing: 8) {
                    Spacer()
                    Button("취소") { selectedAction = nil }.foregroundStyle(AdminColor.textGray).padding(.horizontal, 12).frame(height: 40)
                    Button("처리") { store.process(id: reportID, action: action); selectedAction = nil }
                        .foregroundStyle(action == "게시글 삭제" ? AdminColor.red : AdminColor.deepGreen).fontWeight(.bold)
                        .padding(.horizontal, 12).frame(height: 40)
                }.finderFont(14).buttonStyle(.plain)
            }
        }
    }
}

// Material AlertDialog look shared by the admin and report/block dialogs.
struct AndroidAlertCard<Content: View, Actions: View>: View {
    let title: String
    var message: String? = nil
    var titleSize: CGFloat = 20
    @ViewBuilder var content: () -> Content
    @ViewBuilder var actions: () -> Actions

    init(title: String, message: String? = nil, titleSize: CGFloat = 20,
         @ViewBuilder content: @escaping () -> Content = { EmptyView() },
         @ViewBuilder actions: @escaping () -> Actions) {
        self.title = title; self.message = message; self.titleSize = titleSize
        self.content = content; self.actions = actions
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).finderFont(titleSize, .bold).foregroundStyle(.black)
            if let message {
                Text(message).finderFont(14).foregroundStyle(Color(hex: 0x555555)).lineSpacing(5).padding(.top, 14)
            }
            content()
            actions().padding(.top, 16)
        }.padding(.horizontal, 24).padding(.vertical, 24).frame(maxWidth: 360)
            .background(.white, in: RoundedRectangle(cornerRadius: 28)).padding(.horizontal, 24)
            .accessibilityAddTraits(.isModal)
    }
}
