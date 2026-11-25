import SwiftUI

// Visible copy/layout: Android PostDetailScreen.kt, PostCards.kt, and AppBars.kt.
@MainActor
struct ItemDetailView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    let initialItem: FinderItem
    @State private var item: FinderItem
    @State private var comments: [ItemComment] = []
    @State private var comment = ""
    @State private var editingComment: ItemComment?
    @State private var commentEditText = ""
    @State private var matches: MatchResult?
    @State private var matchError: String?
    @State private var matchesLoading = false
    @State private var matchGeneration = UUID()
    @State private var loading = false
    @State private var commentsLoading = false
    @State private var busy = false
    @State private var error: String?
    @State private var showEdit = false
    @State private var showDelete = false
    @State private var showReturn = false
    @State private var chatRoom: ChatRoom?
    @State private var enlargedPhoto: URL?
    // Android PostDetailScreen dialogs backed by the server report/block API (server PR #52):
    // the completion dialog appears only after the request succeeds.
    @State private var moderationDialog: ModerationDialog?
    @State private var selectedReportReason: ReportReason?
    @State private var moderationError: String?
    @AppStorage("showMatchScores") private var showMatchScores = false
    private enum ModerationDialog { case report, block, reportDone, blockDone }

    init(initialItem: FinderItem) {
        self.initialItem = initialItem
        _item = State(initialValue: initialItem)
    }
    private var isMine: Bool { !session.isDemo && item.userId != nil && item.userId == session.user?.id }
    private var indoorPlaces: [IndoorSpot] {
        if item.type == .lost { return item.indoorSpots }
        guard let name = item.buildingName, let floor = item.floor else { return [] }
        return [IndoorSpot(buildingName: name, floor: floor)]
    }
    private var mapPins: [CampusPin] {
        if let lat = item.latitude, let lon = item.longitude { return [CampusPin(id: "1", latitude: lat, longitude: lon)] }
        return item.outdoorPoints.enumerated().map { CampusPin(id: String($0.offset + 1), latitude: $0.element.latitude, longitude: $0.element.longitude) }
    }
    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if loading { loadingRow("게시글을 불러오는 중입니다.").padding(.bottom, 14) }
                        if let error { Text(error).finderFont(12).foregroundStyle(DetailColor.error).padding(.bottom, 14) }
                        HStack(spacing: 8) {
                            DetailTypeBadge(type: item.type)
                            DetailStatusBadge(returned: item.isReturned)
                            Spacer()
                            if isMine && !item.isReturned {
                                Button("수정하기") { showEdit = true }.finderFont(13, .bold).foregroundStyle(DetailColor.green).disabled(busy)
                            }
                        }
                        Text(item.title).finderFont(20, .bold).foregroundStyle(.black).padding(.top, 10)
                        Text("\(item.userName?.isEmpty == false ? item.userName! : "익명") · \(String(item.createdAt.prefix(10)))")
                            .finderFont(12).foregroundStyle(.gray).padding(.top, 6)
                        detailImage.padding(.top, 18)
                        Text(item.content).finderFont(14).foregroundStyle(Color(white: 51 / 255)).lineSpacing(6)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12).textSelection(.enabled)
                        locationSection.padding(.top, 18)
                        if matchesLoading {
                            loadingRow("관련 게시물을 찾는 중입니다.").padding(.top, 18)
                        } else if let result = matches, !result.matches.isEmpty {
                            matchSection(result.matches).padding(.top, 18)
                        } else if let matchError {
                            Text(matchError).finderFont(12).foregroundStyle(DetailColor.error).padding(.top, 18)
                        }
                        if isMine { ownerActions.padding(.top, 20) }
                        commentSection.padding(.top, 28)
                        Spacer().frame(height: 20)
                    }.padding(.horizontal, 20).padding(.vertical, 16)
                }.scrollDismissesKeyboard(.interactively)
                    .finderRefreshable { await load(); await loadMatches() }
                commentInput
            }.allowsHitTesting(!showDelete && !showReturn && moderationDialog == nil)
            if showDelete || showReturn {
                Color.black.opacity(0.32).ignoresSafeArea().onTapGesture { showDelete = false; showReturn = false }
                confirmationCard
            }
            if let moderationDialog {
                Color.black.opacity(0.32).ignoresSafeArea().onTapGesture { self.moderationDialog = nil }
                moderationCard(moderationDialog)
            }
        }.background(.white).toolbar(.hidden, for: .navigationBar).toolbar(.hidden, for: .tabBar)
            .task { await load() }
            .task(id: "\(item.stableID)-\(item.updatedAt ?? "")") { await loadMatches() }
            .fullScreenCover(isPresented: $showEdit, onDismiss: { Task { await load(); await loadMatches() } }) {
                ComposeView(type: item.type, editingItem: item).environmentObject(session)
            }
            .navigationDestination(item: $chatRoom) { room in ChatRoomView(room: room, openedFromPost: true) }
            // Tapping the photo enlarges it over the whole screen; tapping again shrinks it back.
            .overlay {
                if let enlargedPhoto {
                    PhotoViewer(url: enlargedPhoto) { withAnimation(.easeOut(duration: 0.2)) { self.enlargedPhoto = nil } }
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
    }
    private var header: some View {
        FinderNavBar(title: item.type == .lost ? "분실물 상세" : "습득물 상세", onBack: { dismiss() }) {
            let chatDisabled = session.isDemo || isMine || item.userId == nil || busy
            FinderIconButton(systemName: "bubble.left.fill", label: "작성자와 채팅", size: 18,
                             tint: chatDisabled ? Color(white: 0.75) : DetailColor.green,
                             fill: chatDisabled ? Color(white: 0.95) : DetailColor.lightGreen) { Task { await startChat() } }
                .disabled(chatDisabled)
            if !isMine && !session.isDemo {
                // Android BackTitleBar overflow menu: shown only for posts by other users.
                Menu {
                    Button("게시글 신고") { selectedReportReason = nil; moderationError = nil; moderationDialog = .report }
                    Button("사용자 차단", role: .destructive) { moderationError = nil; moderationDialog = .block }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color(white: 51 / 255))
                        .frame(width: 44, height: 44).contentShape(Circle())
                }.accessibilityLabel("더보기")
            }
        }
    }
    @ViewBuilder private func moderationCard(_ kind: ModerationDialog) -> some View {
        switch kind {
        case .report:
            AndroidAlertCard(title: "게시글 신고") {
                VStack(alignment: .leading, spacing: 0) {
                    Text("신고 사유를 선택해주세요.").finderFont(14).foregroundStyle(Color(white: 102 / 255)).padding(.top, 14)
                    Spacer().frame(height: 16)
                    ForEach(ReportReason.allCases) { reason in
                        Button { selectedReportReason = reason; moderationError = nil } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle().fill(selectedReportReason == reason ? DetailColor.green : Color(white: 225 / 255))
                                    if selectedReportReason == reason { Text("✓").finderFont(12, .bold).foregroundStyle(.white) }
                                }.frame(width: 20, height: 20)
                                Text(reason.label).finderFont(14).foregroundStyle(Color(white: 51 / 255))
                                Spacer(minLength: 0)
                            }.padding(.vertical, 11).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(selectedReportReason == reason ? .isSelected : [])
                    }
                    if let moderationError {
                        Text(moderationError).finderFont(12).foregroundStyle(DetailColor.error).lineSpacing(4).padding(.top, 8)
                    }
                }
            } actions: {
                HStack(spacing: 8) {
                    Spacer()
                    Button("취소") { moderationDialog = nil }.foregroundStyle(DetailColor.gray).padding(.horizontal, 12).frame(height: 40).disabled(busy)
                    Button(busy ? "신고 중..." : "신고하기") { Task { await submitReport() } }
                        .fontWeight(.bold).foregroundStyle(selectedReportReason == nil ? DetailColor.gray : DetailColor.green)
                        .padding(.horizontal, 12).frame(height: 40).disabled(selectedReportReason == nil || busy)
                }.finderFont(14).buttonStyle(.plain)
            }
        case .block:
            AndroidAlertCard(title: "사용자를 차단하시겠습니까?", titleSize: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(item.userName?.isEmpty == false ? item.userName! : "익명") 님을 차단합니다.").finderFont(14).foregroundStyle(Color(white: 68 / 255))
                    Text("차단한 사용자의 게시글은 목록에서 사라지고 서로 채팅할 수 없게 됩니다.").finderFont(13).foregroundStyle(DetailColor.gray).lineSpacing(6)
                    if let moderationError {
                        Text(moderationError).finderFont(12).foregroundStyle(DetailColor.error).lineSpacing(4).padding(.top, 4)
                    }
                }.padding(.top, 14)
            } actions: {
                HStack(spacing: 8) {
                    Spacer()
                    Button("취소") { moderationDialog = nil }.foregroundStyle(DetailColor.gray).padding(.horizontal, 12).frame(height: 40).disabled(busy)
                    Button(busy ? "차단 중..." : "차단하기") { Task { await blockAuthor() } }.fontWeight(.bold).foregroundStyle(DetailColor.error)
                        .padding(.horizontal, 12).frame(height: 40).disabled(busy)
                }.finderFont(14).buttonStyle(.plain)
            }
        case .reportDone, .blockDone:
            AndroidAlertCard(title: kind == .reportDone ? "신고 완료" : "차단 완료",
                             message: kind == .reportDone ? "신고가 정상적으로 접수되었습니다." : "사용자가 차단되었습니다.", titleSize: 18) {
                HStack {
                    Spacer()
                    Button("확인") {
                        moderationDialog = nil
                        // The blocked author's posts are now hidden by the server (404 on this detail).
                        if kind == .blockDone { NotificationCenter.default.post(name: .findersModerationChanged, object: nil); dismiss() }
                    }.foregroundStyle(DetailColor.green).padding(.horizontal, 12).frame(height: 40)
                }.finderFont(14).buttonStyle(.plain)
            }
        }
    }
    private var detailImage: some View {
        let url = session.client.imageURL(item.imageUrl)
        return ZStack {
            DetailColor.field
            if let url {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFit() }
                    else { Text("사진을 불러오는 중입니다.").finderFont(16).foregroundStyle(DetailColor.gray) }
                }
            } else { Text("사진 영역").finderFont(16).foregroundStyle(DetailColor.gray) }
        }.frame(height: 230).clipShape(RoundedRectangle(cornerRadius: 10)).contentShape(RoundedRectangle(cornerRadius: 10))
            .onTapGesture {
                guard let url else { return }
                withAnimation(.easeOut(duration: 0.22)) { enlargedPhoto = url }
            }
            .accessibilityLabel("게시글 사진").accessibilityHint(url == nil ? "" : "누르면 크게 봅니다")
            .accessibilityAddTraits(url == nil ? [] : .isButton)
    }
    private var locationSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("위치 정보").finderFont(14, .bold).foregroundStyle(.black).padding(.bottom, 10)
            if !mapPins.isEmpty || !indoorPlaces.isEmpty {
                CampusMapView(selectedBuilding: .constant(nil), pins: mapPins, connectPins: item.type == .lost,
                    highlightedBuildings: Set(indoorPlaces.map(\.buildingName)), showPinNumbers: item.type == .lost)
                    .frame(height: 250).clipShape(RoundedRectangle(cornerRadius: 8))
                if !indoorPlaces.isEmpty { Spacer().frame(height: 10) }
            }
            ForEach(Array(indoorPlaces.enumerated()), id: \.offset) { index, spot in
                Text("📍 \(locationText(spot))").finderFont(12).foregroundStyle(Color(white: 102 / 255))
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(DetailColor.field, in: RoundedRectangle(cornerRadius: 8))
                    .padding(.top, index == 0 ? 0 : 8)
            }
            if mapPins.isEmpty && indoorPlaces.isEmpty {
                Text("등록된 위치가 없습니다.").finderFont(13).foregroundStyle(.gray)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
            .background(.white, in: RoundedRectangle(cornerRadius: 10))
            .shadow(color: .black.opacity(0.12), radius: 1, x: 0, y: 1)
    }
    private func matchSection(_ candidates: [ItemMatch]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("이 게시물인가요?").finderFont(18, .bold).foregroundStyle(.black)
            Text("위치가 비슷한 게시물을 확인해보세요.").finderFont(12).foregroundStyle(DetailColor.gray).padding(.top, 4)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(candidates.prefix(10)) { match in
                        NavigationLink { ItemDetailView(initialItem: match.item) } label: { matchCard(match) }.buttonStyle(.plain)
                    }
                }.padding(.bottom, 2)
            }.padding(.top, 12)
        }
    }
    private func matchCard(_ match: ItemMatch) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) { DetailTypeBadge(type: match.item.type); DetailStatusBadge(returned: match.item.isReturned) }
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    (match.item.imageUrl == nil ? DetailColor.field : Color(white: 231 / 255))
                    if let url = session.client.imageURL(match.item.imageUrl) {
                        AsyncImage(url: url) { phase in
                            if let image = phase.image { image.resizable().scaledToFill() }
                            else { Text("IMG").finderFont(11, .bold).foregroundStyle(DetailColor.gray) }
                        }
                    }
                }.frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 8)).accessibilityLabel("추천 게시글 사진")
                VStack(alignment: .leading, spacing: 5) {
                    Text(match.item.title).finderFont(14, .bold).foregroundStyle(.black).lineSpacing(4).lineLimit(2)
                    Text(match.item.kind).finderFont(12).foregroundStyle(DetailColor.gray).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.top, 10)
            Text(match.item.associatedBuildingNames.isEmpty ? "위치 정보 확인 필요" : match.item.associatedBuildingNames.prefix(2).joined(separator: ", "))
                .finderFont(12).foregroundStyle(Color(white: 85 / 255)).lineLimit(1).padding(.top, 8)
            Text(String(match.item.createdAt.prefix(10))).finderFont(11).foregroundStyle(DetailColor.gray).padding(.top, 4)
            if showMatchScores {
                Text("위치: \(score(match.locationScore))\n텍스트: \(score(match.textScore))\n이미지: \(score(match.imageScore))\n종합: \(score(match.totalScore))")
                    .finderFont(12, .medium).foregroundStyle(DetailColor.green).lineSpacing(7)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 8)
                    .background(DetailColor.lightGreen, in: RoundedRectangle(cornerRadius: 8)).padding(.top, 10)
            }
        }.padding(12).frame(width: 220).background(.white, in: RoundedRectangle(cornerRadius: 10))
            .shadow(color: .black.opacity(0.12), radius: 1, x: 0, y: 1)
    }
    private var ownerActions: some View {
        VStack(spacing: 10) {
            Button { showReturn = true } label: {
                Text(item.isReturned ? "해결 완료됨" : "해결 완료로 변경").finderFont(14, .bold).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(item.isReturned ? Color(white: 216 / 255) : DetailColor.green, in: RoundedRectangle(cornerRadius: 8))
            }.disabled(item.isReturned || busy)
            Button { showDelete = true } label: {
                Text("게시글 삭제").finderFont(14, .bold).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 48)
                    .background(DetailColor.error, in: RoundedRectangle(cornerRadius: 8))
            }.disabled(busy)
        }.buttonStyle(.plain)
    }
    private var commentSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("댓글 \(comments.count)").finderFont(18, .bold).foregroundStyle(.black).padding(.bottom, 14)
            if commentsLoading { loadingRow("댓글을 불러오는 중입니다.") }
            else if comments.isEmpty {
                Text("아직 댓글이 없습니다.").finderFont(13).foregroundStyle(DetailColor.gray).padding(.vertical, 12)
            } else {
                VStack(alignment: .leading, spacing: 18) { ForEach(comments) { commentRow($0) } }
            }
        }
    }
    private func commentRow(_ value: ItemComment) -> some View {
        HStack(alignment: .top, spacing: 12) {
            FinderAvatar(systemName: "person.fill", diameter: 38, muted: value.authorUserId != item.userId)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(value.authorName).finderFont(15, .bold).foregroundStyle(.black)
                    if value.authorUserId == item.userId {
                        Text("작성자").finderFont(10, .bold).foregroundStyle(DetailColor.green)
                            .padding(.horizontal, 6).padding(.vertical, 2).background(DetailColor.lightGreen, in: Capsule())
                    }
                    Text(String(value.createdAt.prefix(10))).finderFont(12).foregroundStyle(DetailColor.gray).padding(.leading, 2)
                }
                if editingComment?.id == value.id {
                    TextField("", text: $commentEditText, axis: .vertical).finderFont(16).padding(12)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                        .background(DetailColor.field, in: RoundedRectangle(cornerRadius: 10)).padding(.top, 7)
                    HStack(spacing: 12) {
                        Button("저장") { Task { await updateComment(value) } }.finderFont(12, .bold).foregroundStyle(DetailColor.green)
                            .disabled(busy || commentEditText.trimmed.isEmpty)
                        Button("취소") { editingComment = nil; commentEditText = value.content }.finderFont(12).foregroundStyle(DetailColor.gray)
                    }.padding(.top, 6)
                } else {
                    Text(value.content).finderFont(13).foregroundStyle(Color(white: 68 / 255)).lineSpacing(6).padding(.top, 7)
                    if value.authorUserId == session.user?.id && !session.isDemo {
                        HStack(spacing: 12) {
                            Button("수정") { editingComment = value; commentEditText = value.content }
                            Button("삭제") { Task { await deleteComment(value) } }
                        }.finderFont(12).foregroundStyle(DetailColor.gray).padding(.top, 6).disabled(busy)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private var commentInput: some View {
        HStack(spacing: 10) {
            TextField("댓글을 입력해보세요", text: $comment, axis: .vertical).finderFont(15).lineLimit(1...4)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(DetailColor.field, in: RoundedRectangle(cornerRadius: 22))
            Button { Task { await addComment() } } label: {
                Image(systemName: "paperplane.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(comment.trimmed.isEmpty ? Color(hex: 0xC8D6CA) : DetailColor.green, in: Circle())
            }.buttonStyle(.plain).disabled(comment.trimmed.isEmpty || busy || session.isDemo).accessibilityLabel("댓글 등록")
        }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 10).background(.white)
            .overlay(alignment: .top) { Rectangle().fill(Color.black.opacity(0.06)).frame(height: 0.5) }
    }
    private var confirmationCard: some View {
        VStack(alignment: showDelete ? .center : .leading, spacing: 0) {
            Text(showDelete ? "글을 삭제하시겠습니까?" : "해결 완료로 변경할까요?")
                .finderFont(showDelete ? 20 : 24, .bold).foregroundStyle(Color(white: 34 / 255))
            Text(showDelete ? "삭제한 게시글은 다시 되돌릴 수 없습니다." : "해결 완료로 변경하면 미해결 상태로 되돌릴 수 없습니다.")
                .finderFont(showDelete ? 15 : 14).foregroundStyle(showDelete ? Color(white: 154 / 255) : Color(white: 85 / 255))
                .multilineTextAlignment(showDelete ? .center : .leading).padding(.top, 14)
            if showDelete { HStack(spacing: 12) {
                Button { showDelete = false; showReturn = false } label: {
                    Text("취소").finderFont(16, .bold).foregroundStyle(Color(white: 85 / 255)).frame(maxWidth: .infinity).frame(height: 52)
                        .background(Color(white: 241 / 255), in: RoundedRectangle(cornerRadius: 12))
                }
                Button {
                    let deleting = showDelete; showDelete = false; showReturn = false
                    Task { if deleting { await deleteItem() } else { await markReturned() } }
                } label: {
                    Text(showDelete ? "삭제" : "해결 완료").finderFont(16, .bold).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 52)
                        .background(showDelete ? DetailColor.error : DetailColor.green, in: RoundedRectangle(cornerRadius: 12))
                }
            }.buttonStyle(.plain).padding(.top, 26)
            } else {
                HStack(spacing: 8) {
                    Spacer()
                    Button("취소") { showReturn = false }.foregroundStyle(DetailColor.gray)
                        .padding(.horizontal, 12).frame(height: 48)
                    Button("해결 완료") { showReturn = false; Task { await markReturned() } }
                        .foregroundStyle(DetailColor.green).fontWeight(.bold).padding(.horizontal, 12).frame(height: 48)
                }.finderFont(14).buttonStyle(.plain).padding(.top, 16)
            }
        }.padding(.horizontal, 24).padding(.vertical, 26).frame(maxWidth: 360)
            .background(.white, in: RoundedRectangle(cornerRadius: showDelete ? 22 : 28)).padding(.horizontal, 24).accessibilityAddTraits(.isModal)
    }
    private func loadingRow(_ text: String) -> some View {
        HStack(spacing: 10) {
            ProgressView().tint(DetailColor.green).controlSize(.small).frame(width: 18, height: 18)
            Text(text).finderFont(13).foregroundStyle(DetailColor.gray)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func locationText(_ spot: IndoorSpot) -> String {
        spot.buildingName == "일감호" ? spot.buildingName : "\(spot.buildingName) \(spot.floor < 0 ? "B\(-spot.floor)" : "\(spot.floor)")층"
    }
    private func score(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.minimumFractionDigits = 2; formatter.maximumFractionDigits = 2; formatter.roundingMode = .halfUp
        return formatter.string(from: NSNumber(value: value)) ?? "—"
    }

    @MainActor private func load() async {
        guard !session.isDemo else { return }
        loading = true; commentsLoading = true; error = nil
        defer { loading = false; commentsLoading = false }
        do {
            item = try await session.client.item(type: item.type, id: item.id)
            loading = false
            comments = try await session.client.comments(type: item.type, id: item.id)
        } catch is CancellationError {} catch { self.error = detailRequestError(error) }
    }
    @MainActor private func loadMatches() async {
        guard !session.isDemo else { return }
        let generation = UUID(); matchGeneration = generation
        matchesLoading = true; matchError = nil
        defer { if generation == matchGeneration { matchesLoading = false } }
        do {
            let result = try await session.client.waitForMatches(type: item.type, id: item.id)
            try Task.checkCancellation()
            if generation == matchGeneration {
                matches = result
                if result.status == .failed { matchError = "매칭 계산에 실패했습니다. 잠시 후 다시 시도해 주세요." }
                if result.status == .calculating { matchError = "매칭 계산이 지연되고 있습니다. 잠시 후 다시 시도해 주세요." }
            }
        } catch { if !Task.isCancelled && generation == matchGeneration { matchError = detailRequestError(error) } }
    }
    @MainActor private func startChat() async {
        guard !session.isDemo, !isMine, let id = item.userId else { return }
        busy = true; error = nil; defer { busy = false }
        // Post-scoped room (server PR #49): the same pair gets a separate room per post.
        do { chatRoom = try await session.client.createRoom(recipientId: id, postType: item.type == .lost ? "LOST" : "FOUND", postId: item.id) }
        catch { self.error = detailRequestError(error) }
    }
    @MainActor private func deleteItem() async {
        busy = true; defer { busy = false }
        do { try await session.client.deleteItem(type: item.type, id: item.id); dismiss() }
        catch { self.error = detailRequestError(error) }
    }
    /// POST /api/v1/reports; the same post reported twice returns the first receipt.
    @MainActor private func submitReport() async {
        guard let reason = selectedReportReason, !busy, !session.isDemo else { return }
        busy = true; moderationError = nil; defer { busy = false }
        do { _ = try await session.client.report(type: item.type, id: item.id, reason: reason); moderationDialog = .reportDone }
        catch is CancellationError {} catch { moderationError = detailRequestError(error) }
    }
    /// POST /api/v1/users/{userId}/block with the post's author id, never the post id.
    @MainActor private func blockAuthor() async {
        guard !busy, !session.isDemo else { return }
        guard let userID = item.userId else { moderationError = "작성자 정보를 확인할 수 없습니다."; return }
        busy = true; moderationError = nil; defer { busy = false }
        do {
            _ = try await session.client.block(userID: userID)
            // The block list only returns ids; keep the name for 마이페이지 → 차단한 사용자.
            if let me = session.user?.id { BlockedUserNames(accountID: me).remember(item.userName, for: userID) }
            moderationDialog = .blockDone
        }
        catch is CancellationError {} catch { moderationError = detailRequestError(error) }
    }
    @MainActor private func markReturned() async {
        busy = true; defer { busy = false }
        do { item = try await session.client.markReturned(type: item.type, id: item.id) }
        catch { self.error = detailRequestError(error) }
    }
    @MainActor private func addComment() async {
        guard !comment.trimmed.isEmpty, !session.isDemo, !busy else { return }
        busy = true; defer { busy = false }
        do { let value = try await session.client.addComment(type: item.type, id: item.id, content: comment.trimmed); comments.append(value); comment = "" }
        catch { self.error = detailRequestError(error) }
    }
    @MainActor private func updateComment(_ target: ItemComment) async {
        busy = true; defer { busy = false }
        do {
            let updated = try await session.client.updateComment(type: item.type, id: item.id, commentID: target.id, content: commentEditText.trimmed)
            if let index = comments.firstIndex(where: { $0.id == target.id }) { comments[index] = updated }
            editingComment = nil
        } catch { self.error = detailRequestError(error) }
    }
    @MainActor private func deleteComment(_ target: ItemComment) async {
        busy = true; defer { busy = false }
        do { try await session.client.deleteComment(type: item.type, id: item.id, commentID: target.id); comments.removeAll { $0.id == target.id } }
        catch { self.error = detailRequestError(error) }
    }
}

private struct DetailTypeBadge: View {
    let type: ItemType
    var body: some View {
        Text(type == .found ? "습득" : "분실").finderFont(11, .bold)
            .foregroundStyle(type == .found ? FinderTheme.blue : Color(red: 1, green: 93 / 255, blue: 122 / 255))
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(type == .found ? FinderTheme.sky : Color(red: 1, green: 236 / 255, blue: 239 / 255), in: RoundedRectangle(cornerRadius: 5))
    }
}
private struct DetailStatusBadge: View {
    let returned: Bool
    var body: some View {
        Text(returned ? "해결됨" : "미해결").finderFont(11, .bold)
            .foregroundStyle(returned ? Color(white: 119 / 255) : DetailColor.green)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(returned ? Color(white: 237 / 255) : DetailColor.lightGreen, in: RoundedRectangle(cornerRadius: 5))
    }
}
private enum DetailColor {
    static let green = Color(red: 27 / 255, green: 100 / 255, blue: 37 / 255)
    static let lightGreen = Color(red: 228 / 255, green: 246 / 255, blue: 229 / 255)
    static let field = Color(white: 244 / 255)
    static let gray = Color(white: 138 / 255)
    static let error = Color(red: 211 / 255, green: 47 / 255, blue: 47 / 255)
}
private func detailRequestError(_ error: Error) -> String {
    if let apiError = error as? APIError {
        switch apiError {
        case .server(let message, let status), .invalidFields(let message, _, let status):
            return status >= 500 ? "서버 오류가 발생했습니다. (HTTP \(status))" : "\(message) (HTTP \(status))"
        case .rateLimited(let message, _): return message
        case .loginRequired: return "로그인이 필요합니다."
        case .connection: return "서버와 연결할 수 없습니다. 잠시 후 다시 시도해주세요."
        default: return "요청을 처리할 수 없습니다."
        }
    }
    return "서버와 연결할 수 없습니다. 잠시 후 다시 시도해주세요."
}
