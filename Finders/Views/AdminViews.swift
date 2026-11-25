import SwiftUI
import Combine

// Mirrors Android AdminDashboardScreen.kt, AdminReportListScreen.kt and AdminReportDetailScreen.kt,
// backed by server PR #59's `/api/v1/admin/**` (docs/admin/README.md). Android still shows an empty
// list; the user and post screens here follow the same card layout for the extra endpoints.

private enum AdminColor {
    static let deepGreen = Color(hex: 0x1B6425)
    static let screenGray = Color(hex: 0xF5F5F5)
    static let textGray = Color(hex: 0x888888)
    static let ink = Color(hex: 0x222222)
    static let red = Color(hex: 0xD32F2F)
    static let line = Color(hex: 0xE4E4E4)
}

private struct AdminCard<Content: View>: View {
    var radius: CGFloat = 12
    @ViewBuilder var content: () -> Content
    var body: some View {
        content().padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: radius))
            .shadow(color: .black.opacity(0.08), radius: 1, y: 1).contentShape(RoundedRectangle(cornerRadius: radius))
    }
}

private struct AdminStatusText: View {
    let processed: Bool
    var label: String? = nil
    var body: some View {
        Text(label ?? (processed ? "처리 완료" : "미처리")).finderFont(12, .bold)
            .foregroundStyle(processed ? AdminColor.deepGreen : AdminColor.red)
    }
}

private struct AdminMessage: View {
    let text: String
    var retry: (() -> Void)? = nil
    var body: some View {
        VStack(spacing: 10) {
            Text(text).finderFont(13).foregroundStyle(AdminColor.textGray).multilineTextAlignment(.center)
            if let retry { Button("다시 시도") { retry() }.finderFont(13, .bold).foregroundStyle(AdminColor.deepGreen) }
        }.frame(maxWidth: .infinity).padding(.vertical, 28)
    }
}

// MARK: - Dashboard

struct AdminDashboardView: View {
    @EnvironmentObject private var session: AppSession
    @State private var dashboard: AdminDashboard?
    @State private var error: String?
    @State private var destination: Destination?
    private enum Destination: Hashable { case reports, users, posts, audits }

    var body: some View {
        VStack(spacing: 0) {
            AndroidBackBar(title: "관리자 페이지")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("관리 메뉴").finderFont(20, .bold).foregroundStyle(AdminColor.ink)
                    Text("서비스 운영 및 신고 내역을 관리할 수 있습니다.").finderFont(13).foregroundStyle(AdminColor.textGray)
                    if let error { Text(error).finderFont(12).foregroundStyle(AdminColor.red) }
                    Spacer().frame(height: 4)
                    Button { destination = .reports } label: {
                        menuCard(title: "신고 관리", description: "접수된 게시글 및 사용자 신고를 확인합니다.",
                                 countText: dashboard.map { "미처리 \($0.pendingReportCount)건" })
                    }
                    Button { destination = .users } label: {
                        menuCard(title: "사용자 관리", description: "사용자 정보와 이용 제한 상태를 확인합니다.",
                                 countText: dashboard.map { "회원 \($0.userCount)명" })
                    }
                    Button { destination = .posts } label: {
                        menuCard(title: "게시글 관리", description: "등록된 분실물·습득물 게시글을 관리합니다.",
                                 countText: dashboard.map { "분실 \($0.lostPostCount) · 습득 \($0.foundPostCount)" })
                    }
                    Button { destination = .audits } label: {
                        menuCard(title: "관리자 작업 이력", description: "관리자 처리 및 삭제 작업의 이력을 확인합니다.")
                    }
                }.buttonStyle(.plain).padding(20)
            }.finderRefreshable { await load() }
        }.background(AdminColor.screenGray).toolbar(.hidden, for: .navigationBar).toolbar(.hidden, for: .tabBar)
            .task { await load() }
            .onChange(of: destination) { _, value in if value == nil { Task { await load() } } }
            .navigationDestination(item: $destination) { destination in
                switch destination {
                case .reports: AdminReportListView()
                case .users: AdminUserListView()
                case .posts: AdminPostListView()
                case .audits: AdminAuditLogView()
                }
            }
    }

    @MainActor private func load() async {
        do { dashboard = try await session.client.adminDashboard(); error = nil }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    private func menuCard(title: String, description: String, countText: String? = nil) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).finderFont(17, .bold).foregroundStyle(AdminColor.ink)
                Text(description).finderFont(13).foregroundStyle(AdminColor.textGray).lineSpacing(5)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let countText {
                Text(countText).finderFont(12, .bold).foregroundStyle(AdminColor.deepGreen).multilineTextAlignment(.trailing)
            } else {
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(hex: 0xC4C4C4))
            }
        }.padding(18).frame(maxWidth: .infinity).background(.white, in: RoundedRectangle(cornerRadius: 14))
            .shadow(color: .black.opacity(0.08), radius: 1, y: 1).contentShape(RoundedRectangle(cornerRadius: 14))
    }
}

// MARK: - Reports

struct AdminReportListView: View {
    @EnvironmentObject private var session: AppSession
    @State private var reports: [AdminReport] = []
    @State private var status: AdminReportStatus? = .received
    @State private var page = 0
    @State private var hasNext = false
    @State private var loading = false
    @State private var error: String?
    @State private var selectedID: Int64?

    var body: some View {
        VStack(spacing: 0) {
            AndroidBackBar(title: "신고 관리")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("접수된 신고").finderFont(20, .bold).foregroundStyle(AdminColor.ink)
                        Text("신고 내용을 확인하고 처리할 수 있습니다.").finderFont(13).foregroundStyle(AdminColor.textGray)
                    }
                    filterChips
                    if let error, reports.isEmpty { AdminMessage(text: error) { Task { await load(reset: true) } } }
                    else if !loading && reports.isEmpty { AdminMessage(text: "표시할 신고가 없습니다.") }
                    ForEach(reports) { report in
                        Button { selectedID = report.id } label: { reportCard(report) }.buttonStyle(.plain)
                    }
                    if hasNext { Color.clear.frame(height: 1).onAppear { Task { await load(reset: false) } } }
                    if loading { ProgressView().tint(AdminColor.deepGreen).frame(maxWidth: .infinity).padding(.vertical, 12) }
                }.padding(.horizontal, 20).padding(.vertical, 18)
            }.finderRefreshable { await load(reset: true) }
        }.background(AdminColor.screenGray).toolbar(.hidden, for: .navigationBar).toolbar(.hidden, for: .tabBar)
            .task { await load(reset: true) }
            .onChange(of: status) { _, _ in Task { await load(reset: true) } }
            .navigationDestination(item: $selectedID) { id in
                AdminReportDetailView(reportID: id) { updated in
                    if let index = reports.firstIndex(where: { $0.id == updated.id }) { reports[index] = updated }
                }
            }
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("전체", selected: status == nil) { status = nil }
                ForEach(AdminReportStatus.allCases) { value in chip(value.label, selected: status == value) { status = value } }
            }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).finderFont(12, .bold).foregroundStyle(selected ? .white : AdminColor.ink)
                .padding(.horizontal, 14).frame(height: 32)
                .background(selected ? AdminColor.deepGreen : .white, in: Capsule())
                .overlay(Capsule().stroke(selected ? .clear : AdminColor.line, lineWidth: 1))
        }.buttonStyle(.plain)
    }

    @MainActor private func load(reset: Bool) async {
        guard reset || (!loading && hasNext) else { return }
        loading = true; defer { loading = false }
        let nextPage = reset ? 0 : page + 1
        do {
            let result = try await session.client.adminReports(status: status, page: nextPage)
            if reset { reports = result.items } else {
                let existing = Set(reports.map(\.id))
                reports.append(contentsOf: result.items.filter { !existing.contains($0.id) })
            }
            page = nextPage; hasNext = result.hasNext; error = nil
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    private func reportCard(_ report: AdminReport) -> some View {
        AdminCard {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(report.postTitleLabel).finderFont(16, .bold).foregroundStyle(AdminColor.ink).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    AdminStatusText(processed: report.processed)
                }
                Text("신고 사유: \(report.reasonLabel)").finderFont(13).foregroundStyle(Color(hex: 0x444444)).padding(.top, 10)
                Text("신고자: \(report.reporterLabel)").finderFont(12).foregroundStyle(AdminColor.textGray).padding(.top, 6)
                Text("피신고자: \(report.reportedUserLabel)").finderFont(12).foregroundStyle(AdminColor.textGray)
                Text(AdminDate.display(report.createdAt)).finderFont(11).foregroundStyle(AdminColor.textGray).padding(.top, 8)
            }
        }
    }
}

struct AdminReportDetailView: View {
    let reportID: Int64
    var onUpdate: (AdminReport) -> Void = { _ in }
    @EnvironmentObject private var session: AppSession
    @State private var report: AdminReport?
    @State private var error: String?
    @State private var selectedAction: AdminReportAction?
    @State private var note = ""
    @State private var processing = false
    @State private var actionError: String?

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                AndroidBackBar(title: "신고 상세")
                if let report {
                    ScrollView { content(report).padding(20) }
                } else if let error {
                    AdminMessage(text: error) { Task { await load() } }
                    Spacer()
                } else {
                    ProgressView().tint(AdminColor.deepGreen).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }.allowsHitTesting(selectedAction == nil)
            if let action = selectedAction { actionDialog(action) }
        }.background(AdminColor.screenGray).toolbar(.hidden, for: .navigationBar).toolbar(.hidden, for: .tabBar)
            .task { await load() }
    }

    @MainActor private func load() async {
        do { report = try await session.client.adminReport(id: reportID); error = nil }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    private func content(_ report: AdminReport) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("신고 #\(report.id)").finderFont(20, .bold).foregroundStyle(AdminColor.ink)
                Spacer()
                AdminStatusText(processed: report.processed).finderFont(13, .bold)
            }
            detailCard(title: "신고된 게시글") {
                detailRow("게시글", [report.postKindLabel, report.postTitleLabel].compactMap { $0 }.joined(separator: " · "))
                if let postId = report.postId { detailRow("게시글 ID", String(postId)) }
            }.padding(.top, 16)
            detailCard(title: "신고 정보") {
                detailRow("신고자", report.reporterLabel)
                detailRow("피신고자", report.reportedUserLabel)
                detailRow("신고 사유", report.reasonLabel)
                if let detail = report.detail, !detail.trimmed.isEmpty { detailRow("상세 내용", detail) }
                detailRow("신고 일시", AdminDate.display(report.createdAt))
            }.padding(.top, 12)
            if let completed = report.completedActionLabel {
                detailCard(title: "처리 결과") {
                    Text(completed).finderFont(14, .bold).foregroundStyle(AdminColor.deepGreen)
                    if let note = report.processingNote, !note.trimmed.isEmpty { detailRow("메모", note) }
                    if report.processedAt != nil { detailRow("처리 일시", AdminDate.display(report.processedAt)) }
                }.padding(.top, 12)
            }
            if let actionError { Text(actionError).finderFont(12).foregroundStyle(AdminColor.red).padding(.top, 12) }
            Text("관리자 처리").finderFont(17, .bold).foregroundStyle(AdminColor.ink).padding(.top, 24)
            VStack(spacing: 10) {
                actionButton(.dismissReport, color: Color(hex: 0x666666), enabled: !report.processed)
                actionButton(.deletePost, color: AdminColor.red, enabled: !report.processed)
                actionButton(.suspendUser, color: AdminColor.deepGreen, enabled: !report.processed)
            }.padding(.top, 12)
        }
    }

    private func actionButton(_ action: AdminReportAction, color: Color, enabled: Bool) -> some View {
        Button { note = ""; selectedAction = action } label: {
            Text(action.label).finderFont(14, .bold).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 50)
                .background(enabled ? color : color.opacity(0.38), in: RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain).disabled(!enabled || processing)
    }

    private func detailCard<Content: View>(title: String, @ViewBuilder content: @escaping () -> Content) -> some View {
        AdminCard {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).finderFont(16, .bold).foregroundStyle(AdminColor.ink).padding(.bottom, 12)
                content()
            }
        }
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(label).finderFont(13).foregroundStyle(AdminColor.textGray).frame(width: 90, alignment: .leading)
            Text(value).finderFont(13).foregroundStyle(Color(hex: 0x333333)).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.vertical, 5)
    }

    private func actionDialog(_ action: AdminReportAction) -> some View {
        ZStack {
            Color.black.opacity(0.32).ignoresSafeArea().onTapGesture { if !processing { selectedAction = nil } }
            AndroidAlertCard(title: "\(action.label) 처리", message: "이 신고를 '\(action.label)' 상태로 처리하시겠습니까?") {
                TextField("처리 메모 (선택, 1000자 이하)", text: $note, axis: .vertical).finderFont(13).lineLimit(1...4)
                    .padding(10).background(AdminColor.screenGray, in: RoundedRectangle(cornerRadius: 8)).padding(.top, 14)
            } actions: {
                HStack(spacing: 8) {
                    Spacer()
                    Button("취소") { selectedAction = nil }.foregroundStyle(AdminColor.textGray).padding(.horizontal, 12).frame(height: 40)
                        .disabled(processing)
                    Button(processing ? "처리 중…" : "처리") { Task { await process(action) } }
                        .foregroundStyle(action == .deletePost ? AdminColor.red : AdminColor.deepGreen).fontWeight(.bold)
                        .padding(.horizontal, 12).frame(height: 40).disabled(processing)
                }.finderFont(14).buttonStyle(.plain)
            }
        }
    }

    @MainActor private func process(_ action: AdminReportAction) async {
        processing = true; defer { processing = false }
        do {
            let updated = try await session.client.adminProcessReport(id: reportID, action: action, note: note)
            report = updated; actionError = nil; selectedAction = nil
            onUpdate(updated)
        } catch is CancellationError {} catch {
            actionError = error.localizedDescription; selectedAction = nil
        }
    }
}

// MARK: - Users

struct AdminUserListView: View {
    @EnvironmentObject private var session: AppSession
    @State private var users: [AdminUser] = []
    @State private var keyword = ""
    @State private var page = 0
    @State private var hasNext = false
    @State private var loading = false
    @State private var error: String?
    @State private var selected: AdminUser?

    var body: some View {
        VStack(spacing: 0) {
            AndroidBackBar(title: "사용자 관리")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("회원 목록").finderFont(20, .bold).foregroundStyle(AdminColor.ink)
                        Text("이름·이메일로 검색하고 이용 제한 상태를 바꿀 수 있습니다.").finderFont(13).foregroundStyle(AdminColor.textGray)
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(AdminColor.textGray)
                        TextField("이름 또는 이메일", text: $keyword).finderFont(14).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .submitLabel(.search).onSubmit { Task { await load(reset: true) } }
                        if !keyword.isEmpty {
                            Button { keyword = ""; Task { await load(reset: true) } } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(Color(hex: 0xC4C4C4))
                            }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal, 14).frame(height: 44).background(.white, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(AdminColor.line, lineWidth: 1))
                    if let error, users.isEmpty { AdminMessage(text: error) { Task { await load(reset: true) } } }
                    else if !loading && users.isEmpty { AdminMessage(text: "표시할 회원이 없습니다.") }
                    ForEach(users) { user in
                        Button { selected = user } label: { userCard(user) }.buttonStyle(.plain)
                    }
                    if hasNext { Color.clear.frame(height: 1).onAppear { Task { await load(reset: false) } } }
                    if loading { ProgressView().tint(AdminColor.deepGreen).frame(maxWidth: .infinity).padding(.vertical, 12) }
                }.padding(.horizontal, 20).padding(.vertical, 18)
            }.finderRefreshable { await load(reset: true) }
        }.background(AdminColor.screenGray).toolbar(.hidden, for: .navigationBar).toolbar(.hidden, for: .tabBar)
            .task { await load(reset: true) }
            .navigationDestination(item: $selected) { user in
                AdminUserDetailView(user: user) { updated in
                    if let index = users.firstIndex(where: { $0.id == updated.id }) { users[index] = updated }
                }
            }
    }

    @MainActor private func load(reset: Bool) async {
        guard reset || (!loading && hasNext) else { return }
        loading = true; defer { loading = false }
        let nextPage = reset ? 0 : page + 1
        do {
            let result = try await session.client.adminUsers(keyword: keyword, page: nextPage)
            if reset { users = result.items } else {
                let existing = Set(users.map(\.id))
                users.append(contentsOf: result.items.filter { !existing.contains($0.id) })
            }
            page = nextPage; hasNext = result.hasNext; error = nil
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    private func userCard(_ user: AdminUser) -> some View {
        AdminCard {
            HStack(spacing: 12) {
                FinderAvatar(systemName: user.isAdmin ? "shield.fill" : "person.fill", diameter: 40, muted: !user.isAdmin)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(user.nameLabel).finderFont(15, .bold).foregroundStyle(AdminColor.ink)
                        if user.isAdmin { Text("관리자").finderFont(10, .bold).foregroundStyle(AdminColor.deepGreen) }
                    }
                    Text(user.email ?? "-").finderFont(12).foregroundStyle(AdminColor.textGray).lineLimit(1)
                    Text("가입 \(AdminDate.display(user.createdAt))").finderFont(11).foregroundStyle(AdminColor.textGray)
                }.frame(maxWidth: .infinity, alignment: .leading)
                AdminStatusText(processed: !user.suspended, label: user.suspended ? "이용 제한" : "정상")
            }
        }
    }
}

struct AdminUserDetailView: View {
    @State var user: AdminUser
    var onUpdate: (AdminUser) -> Void = { _ in }
    @EnvironmentObject private var session: AppSession
    @State private var confirming = false
    @State private var reason = ""
    @State private var working = false
    @State private var error: String?

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                AndroidBackBar(title: "회원 상세")
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        AdminCard {
                            VStack(alignment: .leading, spacing: 0) {
                                HStack {
                                    Text(user.nameLabel).finderFont(20, .bold).foregroundStyle(AdminColor.ink)
                                    Spacer()
                                    AdminStatusText(processed: !user.suspended, label: user.suspended ? "이용 제한" : "정상").finderFont(13, .bold)
                                }
                                row("이메일", user.email ?? "-").padding(.top, 12)
                                row("권한", user.isAdmin ? "관리자" : "일반 회원")
                                row("가입일", AdminDate.display(user.createdAt))
                                row("회원 ID", String(user.id))
                            }
                        }
                        if user.suspended {
                            AdminCard {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text("이용 제한 정보").finderFont(16, .bold).foregroundStyle(AdminColor.ink).padding(.bottom, 12)
                                    row("사유", user.suspensionReason?.trimmed.isEmpty == false ? user.suspensionReason! : "기록 없음")
                                    row("제한 일시", AdminDate.display(user.suspendedAt))
                                }
                            }
                        }
                        if let error { Text(error).finderFont(12).foregroundStyle(AdminColor.red) }
                        if user.isAdmin {
                            Text("관리자 계정은 이용 제한할 수 없습니다.").finderFont(12).foregroundStyle(AdminColor.textGray)
                        } else {
                            Button { reason = ""; confirming = true } label: {
                                Text(user.suspended ? "이용 제한 해제" : "이용 제한").finderFont(14, .bold).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity).frame(height: 50)
                                    .background(user.suspended ? AdminColor.deepGreen : AdminColor.red, in: RoundedRectangle(cornerRadius: 10))
                            }.buttonStyle(.plain).disabled(working).padding(.top, 12)
                        }
                    }.padding(20)
                }
            }.allowsHitTesting(!confirming)
            if confirming { dialog }
        }.background(AdminColor.screenGray).toolbar(.hidden, for: .navigationBar).toolbar(.hidden, for: .tabBar)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(label).finderFont(13).foregroundStyle(AdminColor.textGray).frame(width: 90, alignment: .leading)
            Text(value).finderFont(13).foregroundStyle(Color(hex: 0x333333)).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.vertical, 5)
    }

    private var dialog: some View {
        let suspend = !user.suspended
        return ZStack {
            Color.black.opacity(0.32).ignoresSafeArea().onTapGesture { if !working { confirming = false } }
            AndroidAlertCard(title: suspend ? "이용 제한" : "이용 제한 해제",
                             message: suspend ? "이 회원의 글쓰기·채팅을 막습니다. 계속하시겠습니까?" : "이 회원의 이용 제한을 해제하시겠습니까?") {
                TextField("사유 (선택, 1000자 이하)", text: $reason, axis: .vertical).finderFont(13).lineLimit(1...4)
                    .padding(10).background(AdminColor.screenGray, in: RoundedRectangle(cornerRadius: 8)).padding(.top, 14)
            } actions: {
                HStack(spacing: 8) {
                    Spacer()
                    Button("취소") { confirming = false }.foregroundStyle(AdminColor.textGray).padding(.horizontal, 12).frame(height: 40).disabled(working)
                    Button(working ? "처리 중…" : "확인") { Task { await apply(suspend) } }
                        .foregroundStyle(suspend ? AdminColor.red : AdminColor.deepGreen).fontWeight(.bold)
                        .padding(.horizontal, 12).frame(height: 40).disabled(working)
                }.finderFont(14).buttonStyle(.plain)
            }
        }
    }

    @MainActor private func apply(_ suspended: Bool) async {
        working = true; defer { working = false }
        do {
            user = try await session.client.adminSetSuspension(userID: user.id, suspended: suspended, reason: reason)
            error = nil; confirming = false; onUpdate(user)
        } catch is CancellationError {} catch { self.error = error.localizedDescription; confirming = false }
    }
}

// MARK: - Posts

struct AdminPostListView: View {
    @EnvironmentObject private var session: AppSession
    @State private var type: ItemType = .found
    @State private var posts: [AdminPost] = []
    @State private var page = 0
    @State private var hasNext = false
    @State private var loading = false
    @State private var error: String?
    @State private var deleting: AdminPost?
    @State private var working = false

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                AndroidBackBar(title: "게시글 관리")
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("게시글 목록").finderFont(20, .bold).foregroundStyle(AdminColor.ink)
                            Text("해결된 글을 포함한 전체 게시글입니다. 삭제는 되돌릴 수 없습니다.").finderFont(13).foregroundStyle(AdminColor.textGray)
                        }
                        Picker("종류", selection: $type) {
                            ForEach(ItemType.allCases) { Text($0.noun).tag($0) }
                        }.pickerStyle(.segmented)
                        if let error, posts.isEmpty { AdminMessage(text: error) { Task { await load(reset: true) } } }
                        else if !loading && posts.isEmpty { AdminMessage(text: "표시할 게시글이 없습니다.") }
                        ForEach(posts) { post in postCard(post) }
                        if hasNext { Color.clear.frame(height: 1).onAppear { Task { await load(reset: false) } } }
                        if loading { ProgressView().tint(AdminColor.deepGreen).frame(maxWidth: .infinity).padding(.vertical, 12) }
                    }.padding(.horizontal, 20).padding(.vertical, 18)
                }.finderRefreshable { await load(reset: true) }
            }.allowsHitTesting(deleting == nil)
            if let post = deleting { deleteDialog(post) }
        }.background(AdminColor.screenGray).toolbar(.hidden, for: .navigationBar).toolbar(.hidden, for: .tabBar)
            .task { await load(reset: true) }
            .onChange(of: type) { _, _ in Task { await load(reset: true) } }
    }

    @MainActor private func load(reset: Bool) async {
        guard reset || (!loading && hasNext) else { return }
        loading = true; defer { loading = false }
        let nextPage = reset ? 0 : page + 1
        do {
            let result = try await session.client.adminPosts(type: type, page: nextPage)
            if reset { posts = result.items } else {
                let existing = Set(posts.map(\.id))
                posts.append(contentsOf: result.items.filter { !existing.contains($0.id) })
            }
            page = nextPage; hasNext = result.hasNext; error = nil
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    private func postCard(_ post: AdminPost) -> some View {
        AdminCard {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        PostTypeBadge(type: post.itemType ?? type)
                        PostStatusBadge(resolved: post.itemStatus?.uppercased() == ItemStatus.returned.rawValue)
                    }
                    Text(post.titleLabel).finderFont(15, .bold).foregroundStyle(AdminColor.ink).lineLimit(2)
                    Text("작성자 \(post.userName ?? "탈퇴한 사용자") · \(AdminDate.display(post.createdAt))").finderFont(11).foregroundStyle(AdminColor.textGray)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Button { deleting = post } label: {
                    Text("삭제").finderFont(12, .bold).foregroundStyle(AdminColor.red).padding(.horizontal, 12).frame(height: 32)
                        .overlay(Capsule().stroke(AdminColor.red.opacity(0.5), lineWidth: 1))
                }.buttonStyle(.plain)
            }
        }
    }

    private func deleteDialog(_ post: AdminPost) -> some View {
        ZStack {
            Color.black.opacity(0.32).ignoresSafeArea().onTapGesture { if !working { deleting = nil } }
            AndroidAlertCard(title: "게시글 삭제", message: "'\(post.titleLabel)' 글을 삭제합니다. 댓글·매칭도 함께 정리되며 되돌릴 수 없습니다.") {
                EmptyView()
            } actions: {
                HStack(spacing: 8) {
                    Spacer()
                    Button("취소") { deleting = nil }.foregroundStyle(AdminColor.textGray).padding(.horizontal, 12).frame(height: 40).disabled(working)
                    Button(working ? "삭제 중…" : "삭제") { Task { await delete(post) } }
                        .foregroundStyle(AdminColor.red).fontWeight(.bold).padding(.horizontal, 12).frame(height: 40).disabled(working)
                }.finderFont(14).buttonStyle(.plain)
            }
        }
    }

    @MainActor private func delete(_ post: AdminPost) async {
        working = true; defer { working = false }
        do {
            try await session.client.adminDeletePost(type: post.itemType ?? type, id: post.id)
            posts.removeAll { $0.id == post.id }; error = nil; deleting = nil
        } catch is CancellationError {} catch { self.error = error.localizedDescription; deleting = nil }
    }
}

// MARK: - Audit log

/// Android AdminAuditLogScreen: action, target, optional note and time, newest first.
struct AdminAuditLogView: View {
    @EnvironmentObject private var session: AppSession
    @State private var audits: [AdminAudit] = []
    @State private var page = 0
    @State private var hasNext = false
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            AndroidBackBar(title: "관리자 작업 이력")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("작업 이력").finderFont(20, .bold).foregroundStyle(AdminColor.ink)
                        Text("신고 처리, 이용 제한, 게시글 삭제 기록입니다.").finderFont(13).foregroundStyle(AdminColor.textGray)
                    }
                    if let error, audits.isEmpty { AdminMessage(text: error) { Task { await load(reset: true) } } }
                    else if !loading && audits.isEmpty { AdminMessage(text: "작업 이력이 없습니다.") }
                    ForEach(audits) { audit in auditCard(audit) }
                    if hasNext { Color.clear.frame(height: 1).onAppear { Task { await load(reset: false) } } }
                    if loading { ProgressView().tint(AdminColor.deepGreen).frame(maxWidth: .infinity).padding(.vertical, 12) }
                }.padding(.horizontal, 20).padding(.vertical, 18)
            }.finderRefreshable { await load(reset: true) }
        }.background(AdminColor.screenGray).toolbar(.hidden, for: .navigationBar).toolbar(.hidden, for: .tabBar)
            .task { await load(reset: true) }
    }

    @MainActor private func load(reset: Bool) async {
        guard reset || (!loading && hasNext) else { return }
        loading = true; defer { loading = false }
        let nextPage = reset ? 0 : page + 1
        do {
            let result = try await session.client.adminAuditLogs(page: nextPage)
            if reset { audits = result.items } else {
                let existing = Set(audits.map(\.id))
                audits.append(contentsOf: result.items.filter { !existing.contains($0.id) })
            }
            page = nextPage; hasNext = result.hasNext; error = nil
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    private func auditCard(_ audit: AdminAudit) -> some View {
        AdminCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(audit.actionLabel).finderFont(15, .bold)
                        .foregroundStyle(audit.action == "DELETE_POST" || audit.action == "SUSPEND_USER" ? AdminColor.red : AdminColor.ink)
                    Spacer()
                    Text(AdminDate.display(audit.createdAt)).finderFont(11).foregroundStyle(AdminColor.textGray)
                }
                Text([audit.targetLabel, audit.adminId.map { "관리자 #\($0)" }].compactMap { $0 }.joined(separator: " · "))
                    .finderFont(12).foregroundStyle(AdminColor.textGray)
                if let note = audit.note.nonBlank {
                    Text(note).finderFont(13).foregroundStyle(Color(hex: 0x444444)).lineSpacing(3)
                }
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
