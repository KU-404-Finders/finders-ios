import SwiftUI

// Chat list and room. Data flow follows Android ChatListScreen.kt / ChatRoomScreen.kt (server PR #49 contract);
// the visual design is iOS-native: avatars, grouped day separators, brand-colored outgoing bubbles.
private enum ChatColors {
    static let green = FinderTheme.green
    static let mint = Color(hex: 0xE4F6E5)
    static let field = Color(hex: 0xF2F4F2)
    static let line = Color.black.opacity(0.06)
    static let gray = Color(hex: 0x8A8A8A)
    static let text = Color(hex: 0x222222)
    static let error = Color(hex: 0xD32F2F)
    static let incoming = Color(hex: 0xF1F3F1)
    static let banner = Color(hex: 0xFFF4E0)
    static let bannerText = Color(hex: 0x8A5A00)
}

private func chatFont(_ size: CGFloat, _ weight: String = "Regular") -> Font {
    .custom("Pretendard-" + weight, size: size)
}

/// HH:mm in the device time zone for the server's UTC chat timestamps.
private func chatClock(_ value: String) -> String {
    guard let date = ServerDate.parse(value) else {
        return value.components(separatedBy: "T").dropFirst().first.map { String($0.prefix(5)) } ?? ""
    }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "ko_KR")
    formatter.dateFormat = "HH:mm"
    return formatter.string(from: date)
}

/// List time: today → HH:mm, this year → M월 d일, otherwise yyyy.MM.dd.
private func chatListTime(_ value: String) -> String {
    guard let date = ServerDate.parse(value) else { return chatClock(value) }
    let calendar = Calendar.current
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "ko_KR")
    if calendar.isDateInToday(date) { formatter.dateFormat = "HH:mm" }
    else if calendar.isDateInYesterday(date) { return "어제" }
    else if calendar.isDate(date, equalTo: Date(), toGranularity: .year) { formatter.dateFormat = "M월 d일" }
    else { formatter.dateFormat = "yyyy.MM.dd" }
    return formatter.string(from: date)
}

private func chatDayLabel(_ value: String) -> String {
    guard let date = ServerDate.parse(value) else { return String(value.prefix(10)) }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "ko_KR")
    formatter.dateFormat = Calendar.current.isDateInToday(date) ? "'오늘'" : "yyyy년 M월 d일 EEEE"
    return formatter.string(from: date)
}

private func chatDayKey(_ value: String) -> String {
    guard let date = ServerDate.parse(value) else { return String(value.prefix(10)) }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
}

private extension ChatRoom {
    var symbolName: String {
        switch postType { case "FOUND": return "checkmark.circle.fill"; case "LOST": return "magnifyingglass"; default: return "bubble.left.fill" }
    }
    var typeLabel: String? {
        switch postType { case "FOUND": return "습득물"; case "LOST": return "분실물"; default: return nil }
    }
    /// Found: blue check on sky blue. Lost: pink magnifier on pink. Legacy pair rooms keep the muted gray.
    var avatarFill: Color? {
        switch postType { case "FOUND": return FinderTheme.sky; case "LOST": return FinderTheme.pink; default: return nil }
    }
    var avatarSymbolColor: Color? {
        switch postType { case "FOUND": return FinderTheme.blue; case "LOST": return FinderTheme.danger; default: return nil }
    }
    var typeLabelColor: Color { postType == "FOUND" ? FinderTheme.blue : FinderTheme.danger }
    var typeLabelFill: Color { postType == "FOUND" ? FinderTheme.sky : FinderTheme.pink }
    var roomSubtitle: String {
        let kind: String
        switch postType { case "FOUND": kind = "습득물 게시글 채팅"; case "LOST": kind = "분실물 게시글 채팅"; default: kind = "1:1 채팅" }
        // The partner's name goes in the subtitle when the title is already the post title.
        if let partnerName, partnerName != displayTitle { return "\(partnerName) · \(kind)" }
        return kind
    }
}

/// Unread count capsule for the room list (Android-style badge; hidden at 0).
private struct UnreadBadge: View {
    let count: Int
    var body: some View {
        if count > 0 {
            Text(count > 99 ? "99+" : String(count)).font(chatFont(11, "Bold")).foregroundStyle(.white)
                .padding(.horizontal, 7).frame(minWidth: 22, minHeight: 22)
                .background(ChatColors.green, in: Capsule())
                .accessibilityLabel("안 읽은 메시지 \(count)개")
        }
    }
}

struct ChatListView: View {
    var onBack: (() -> Void)? = nil
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var unread = ChatUnreadStore.shared
    @State private var rooms: [ChatRoom] = []
    @State private var loading = true
    @State private var error: String?
    @State private var page = 0
    @State private var hasMore = true
    @State private var requestID = UUID()
    @State private var openRoom: ChatRoom?
    @State private var leaveTarget: ChatRoom?
    @State private var leaveError: String?

    var body: some View {
        VStack(spacing: 0) {
            FinderNavBar(title: "채팅", onBack: { if let onBack { onBack() } else { dismiss() } })
            if loading && rooms.isEmpty {
                ProgressView().tint(ChatColors.green).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                emptyState(symbol: "wifi.exclamationmark", title: "채팅 목록을 불러오지 못했습니다", message: error)
            } else if rooms.isEmpty {
                emptyState(symbol: "bubble.left.and.bubble.right", title: "아직 대화가 없습니다",
                           message: "게시글 상세의 채팅 버튼을 누르면 작성자와 대화를 시작할 수 있어요.")
            } else {
                // A List so that a row can be swiped to leave the room (server: DELETE .../membership).
                List {
                    ForEach(rooms) { room in
                        Button { openRoom = room } label: { roomRow(room) }.buttonStyle(.plain)
                            .listRowInsets(EdgeInsets()).listRowSeparatorTint(ChatColors.line)
                            .alignmentGuide(.listRowSeparatorLeading) { _ in 84 }
                            // Not a destructive-role button: the row must stay until the user confirms.
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button("나가기") { leaveTarget = room }.tint(Color(hex: 0xD32F2F))
                            }
                    }
                    if hasMore {
                        Color.clear.frame(height: 1).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
                            .onAppear { Task { await load(reset: false) } }
                    }
                }.listStyle(.plain).scrollContentBackground(.hidden).finderRefreshable { await load(reset: true) }
            }
        }.background(.white).toolbar(.hidden, for: .navigationBar).navigationBarBackButtonHidden()
            .navigationDestination(item: $openRoom) { ChatRoomView(room: $0) }
            // A centred alert: on iOS 26 a confirmation dialog is a popover that lands on the tab bar.
            .alert(ChatLeaveCopy.title, isPresented: Binding(get: { leaveTarget != nil }, set: { if !$0 { leaveTarget = nil } }),
                   presenting: leaveTarget) { room in
                Button("나가기", role: .destructive) { Task { await leave(room) } }
                Button("취소", role: .cancel) {}
            } message: { _ in Text(ChatLeaveCopy.message) }
            .alert(ChatLeaveCopy.failure, isPresented: Binding(get: { leaveError != nil }, set: { if !$0 { leaveError = nil } })) {
                Button("확인", role: .cancel) {}
            } message: { Text(leaveError ?? "") }
            .task { await load(reset: true) }
            // Coming back from a room: its messages are now read, so refresh titles, previews, and badges.
            .onAppear { if !rooms.isEmpty && !loading { Task { await load(reset: true) } } }
            // A chat push arrived while this list is open: show the new preview and count right away.
            .onChange(of: unread.arrivals) { _, _ in Task { await load(reset: true) } }
    }

    private func roomRow(_ room: ChatRoom) -> some View {
        HStack(alignment: .center, spacing: 14) {
            FinderAvatar(systemName: room.symbolName, diameter: 54, muted: room.postType == nil, fill: room.avatarFill, symbolColor: room.avatarSymbolColor)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(room.displayTitle).font(chatFont(15, "Bold")).foregroundStyle(ChatColors.text).lineLimit(1)
                    Spacer(minLength: 6)
                    Text(chatListTime(room.activityAt)).font(chatFont(11)).foregroundStyle(ChatColors.gray).fixedSize()
                }
                HStack(spacing: 6) {
                    if let label = room.typeLabel {
                        Text(label).font(chatFont(10, "Bold")).foregroundStyle(room.typeLabelColor)
                            .padding(.horizontal, 6).padding(.vertical, 3).background(room.typeLabelFill, in: Capsule())
                    }
                    if let partnerName = room.partnerName, partnerName != room.displayTitle {
                        Text(partnerName).font(chatFont(12, "SemiBold")).foregroundStyle(Color(hex: 0x6B6B6B)).lineLimit(1).layoutPriority(1)
                    }
                    Text(room.previewText).font(chatFont(13)).foregroundStyle(room.lastMessage == nil ? ChatColors.gray : Color(hex: 0x555555)).lineLimit(1)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if room.unreadTotal > 0 { UnreadBadge(count: room.unreadTotal) }
            else { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: 0xC4C4C4)) }
        }.padding(.horizontal, 18).padding(.vertical, 14).background(.white).contentShape(Rectangle())
    }

    private func emptyState(symbol: String, title: String, message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 44, weight: .light)).foregroundStyle(Color(hex: 0xC9CFC9))
            Text(title).font(chatFont(15, "SemiBold")).foregroundStyle(Color(hex: 0x4A4A4A))
            Text(message).font(chatFont(13)).foregroundStyle(ChatColors.gray).multilineTextAlignment(.center).lineSpacing(4)
        }.padding(.horizontal, 40).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @MainActor private func load(reset: Bool) async {
        guard reset || !loading else { return }
        let request = UUID(); requestID = request
        loading = true; error = nil
        defer { if requestID == request { loading = false } }
        do {
            let nextPage = reset ? 0 : page + 1
            let result = try await session.client.rooms(page: nextPage)
            try Task.checkCancellation()
            guard requestID == request else { return }
            if reset { rooms = result; ChatUnreadStore.shared.apply(rooms: result) } else {
                let existing = Set(rooms.map(\.id))
                rooms.append(contentsOf: result.filter { !existing.contains($0.id) })
            }
            page = nextPage; hasMore = !result.isEmpty
        } catch is CancellationError {} catch { if requestID == request { self.error = error.localizedDescription } }
    }

    /// Hides the room for this user only; the other member keeps it and a new message brings it back.
    @MainActor private func leave(_ room: ChatRoom) async {
        do {
            try await session.client.leaveRoom(roomId: room.id)
            withAnimation { rooms.removeAll { $0.id == room.id } }
            await load(reset: true)
        } catch is CancellationError {} catch { leaveError = error.localizedDescription }
    }
}

/// Wording shared by the chat list and the room for leaving a chat room.
private enum ChatLeaveCopy {
    static let title = "채팅방을 나가시겠습니까?"
    static let message = "내 채팅 목록에서만 사라지고 대화 내용은 지워지지 않습니다. 상대가 새 메시지를 보내면 다시 나타납니다."
    static let failure = "채팅방을 나가지 못했습니다"
}

struct ChatRoomView: View {
    let room: ChatRoom
    /// True when the room was pushed from its own post's detail screen: "go to the post" then pops
    /// back instead of stacking a second copy of that screen.
    var openedFromPost = false
    @EnvironmentObject private var session: AppSession

    var body: some View {
        ChatConversationView(room: room, api: session.client, currentUserID: session.user?.id, openedFromPost: openedFromPost)
            .toolbar(.hidden, for: .navigationBar).navigationBarBackButtonHidden()
            .toolbar(.hidden, for: .tabBar)
    }
}

private struct ChatConversationView: View {
    let room: ChatRoom
    let api: APIClient
    let currentUserID: Int64?
    let openedFromPost: Bool
    @StateObject private var chat: ChatClient
    @StateObject private var keyboard = KeyboardObserver()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft = ""
    @State private var sendError: String?
    // The STOMP handshake normally finishes well under a second; only show "connecting" if it drags on.
    @State private var connectionSlow = false
    @State private var confirmsLeave = false
    @State private var leaving = false
    @State private var leaveError: String?
    @State private var confirmsBlock = false
    @State private var blocking = false
    @State private var blockError: String?
    @State private var postItem: FinderItem?
    @State private var openingPost = false
    @State private var postError: String?
    @FocusState private var composerFocused: Bool
    private var partnerID: Int64? { room.partnerID(for: currentUserID) }
    private var partnerLabel: String { room.partnerName ?? "이 사용자" }
    private var showsConnectionBanner: Bool { chat.errorMessage != nil || (!chat.isConnected && connectionSlow) }
    private var canSend: Bool { chat.isConnected && !draft.trimmed.isEmpty && !chat.isSending }

    init(room: ChatRoom, api: APIClient, currentUserID: Int64?, openedFromPost: Bool = false) {
        self.room = room; self.api = api; self.currentUserID = currentUserID; self.openedFromPost = openedFromPost
        _chat = StateObject(wrappedValue: ChatClient(api: api))
    }

    var body: some View {
        VStack(spacing: 0) {
            // The title and the post-type icon both open the room's post (rooms without a post: no action).
            FinderNavBar(title: room.displayTitle, subtitle: room.roomSubtitle, onBack: { dismiss() },
                         onTitleTap: room.post == nil ? nil : { openPost() }) {
                Button { openPost() } label: {
                    FinderAvatar(systemName: room.symbolName, diameter: 36, muted: room.postType == nil, fill: room.avatarFill, symbolColor: room.avatarSymbolColor)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(room.post == nil || openingPost).accessibilityLabel("게시글 보기")
                Menu {
                    if room.post != nil {
                        Button { openPost() } label: { Label("게시글 보기", systemImage: "doc.text") }
                    }
                    if partnerID != nil {
                        Button(role: .destructive) { composerFocused = false; confirmsBlock = true } label: {
                            Label("사용자 차단", systemImage: "hand.raised")
                        }
                    }
                    Button(role: .destructive) { composerFocused = false; confirmsLeave = true } label: {
                        Label("채팅방 나가기", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 18, weight: .semibold)).foregroundStyle(ChatColors.text)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("더보기").disabled(leaving || blocking)
            }
            if showsConnectionBanner { connectionBanner }
            if chat.isLoading && chat.messages.isEmpty {
                ProgressView().tint(ChatColors.green).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if chat.messages.isEmpty {
                VStack(spacing: 12) {
                    FinderAvatar(systemName: room.symbolName, diameter: 64, muted: room.postType == nil, fill: room.avatarFill, symbolColor: room.avatarSymbolColor)
                    Text(room.displayTitle).font(chatFont(16, "Bold")).foregroundStyle(ChatColors.text).multilineTextAlignment(.center)
                    Text("첫 메시지를 보내 대화를 시작해보세요.").font(chatFont(13)).foregroundStyle(ChatColors.gray)
                    if let sendError { Text(sendError).font(chatFont(12)).foregroundStyle(ChatColors.error).padding(.top, 4) }
                }.padding(.horizontal, 32).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            if chat.hasOlderMessages {
                                Color.clear.frame(height: 1).onAppear { Task { await chat.loadOlder() } }
                            }
                            ForEach(Array(chat.messages.enumerated()), id: \.element.id) { index, message in
                                let previous = index > 0 ? chat.messages[index - 1] : nil
                                if previous == nil || chatDayKey(previous!.createdAt) != chatDayKey(message.createdAt) {
                                    daySeparator(message.createdAt)
                                }
                                messageBubble(message, continued: previous?.senderId == message.senderId
                                              && chatDayKey(previous!.createdAt) == chatDayKey(message.createdAt)).id(message.id)
                            }
                            if let sendError {
                                Text(sendError).font(chatFont(12)).foregroundStyle(ChatColors.error).frame(maxWidth: .infinity, alignment: .trailing)
                            }
                            Color.clear.frame(height: 1).id("latest-message")
                        }.padding(.horizontal, 16).padding(.vertical, 14)
                    }.defaultScrollAnchor(.bottom).scrollDismissesKeyboard(.interactively)
                        .onChange(of: chat.messages.last?.id) { _, lastID in
                            if lastID != nil { withAnimation { proxy.scrollTo("latest-message", anchor: .bottom) } }
                        }
                        .onChange(of: composerFocused) { _, focused in
                            if focused { proxy.scrollTo("latest-message", anchor: .bottom) }
                        }
                        // The list shrinks as the keyboard rises. A single scrollTo runs against the old, taller
                        // layout and ends up one keyboard height short, so scroll now and again once the
                        // keyboard animation has finished and the final frame is known.
                        .onChange(of: keyboard.height) { _, height in
                            guard height > 0 else { return }
                            withAnimation(keyboard.animation) { proxy.scrollTo("latest-message", anchor: .bottom) }
                            let settle = keyboard.duration
                            Task { @MainActor in
                                try? await Task.sleep(for: .seconds(settle + 0.05))
                                var transaction = Transaction(); transaction.disablesAnimations = true
                                withTransaction(transaction) { proxy.scrollTo("latest-message", anchor: .bottom) }
                            }
                        }
                }
            }
            composer
        }
        // Explicit keyboard avoidance: UIKit frame notifications move the composer and the message
        // list above the keyboard on every iOS version; SwiftUI's own keyboard inset is turned off.
        .padding(.bottom, keyboard.height)
        .animation(keyboard.animation, value: keyboard.height)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .background(.white).foregroundStyle(ChatColors.text)
            .task(id: room.id) { await chat.connect(roomID: room.id) }
            .task(id: chat.isConnected) {
                connectionSlow = false
                guard !chat.isConnected else { return }
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled && !chat.isConnected { withAnimation { connectionSlow = true } }
            }
            .onDisappear { chat.disconnect() }
            .alert(ChatLeaveCopy.title, isPresented: $confirmsLeave) {
                Button("나가기", role: .destructive) { Task { await leave() } }
                Button("취소", role: .cancel) {}
            } message: { Text(ChatLeaveCopy.message) }
            .alert(ChatLeaveCopy.failure, isPresented: Binding(get: { leaveError != nil }, set: { if !$0 { leaveError = nil } })) {
                Button("확인", role: .cancel) {}
            } message: { Text(leaveError ?? "") }
            // Same wording as the block dialog on the post detail screen.
            .alert("이 사용자를 차단하시겠습니까?", isPresented: $confirmsBlock) {
                Button("차단하기", role: .destructive) { Task { await blockPartner() } }
                Button("취소", role: .cancel) {}
            } message: { Text("\(partnerLabel) 님의 게시글이 보이지 않고 서로 채팅할 수 없게 됩니다. 마이페이지의 차단한 사용자에서 해제할 수 있습니다.") }
            .alert("사용자를 차단하지 못했습니다", isPresented: Binding(get: { blockError != nil }, set: { if !$0 { blockError = nil } })) {
                Button("확인", role: .cancel) {}
            } message: { Text(blockError ?? "") }
            .alert("게시글을 열 수 없습니다", isPresented: Binding(get: { postError != nil }, set: { if !$0 { postError = nil } })) {
                Button("확인", role: .cancel) {}
            } message: { Text(postError ?? "") }
            .navigationDestination(item: $postItem) { ItemDetailView(initialItem: $0) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { chat.disconnect() }
                else if phase == .active && !chat.isConnected && !chat.isLoading {
                    Task { await chat.connect(roomID: room.id) }
                }
            }
    }

    /// Leaves on the server, then closes the socket and the screen. The server also revokes this
    /// room's subscriptions, so nothing is sent or marked read after the request succeeds.
    @MainActor private func leave() async {
        guard !leaving else { return }
        leaving = true; defer { leaving = false }
        do {
            try await api.leaveRoom(roomId: room.id)
            chat.disconnect()
            dismiss()
        } catch is CancellationError {} catch { leaveError = error.localizedDescription }
    }

    /// Opens the post this room belongs to. Coming from that post's own detail screen, going back
    /// is the same destination, so the room just closes.
    private func openPost() {
        guard let post = room.post, !openingPost else { return }
        composerFocused = false
        if openedFromPost { dismiss(); return }
        openingPost = true
        Task { @MainActor in
            defer { openingPost = false }
            do { postItem = try await api.item(type: post.type, id: post.id) }
            catch is CancellationError {}
            catch let error as APIError where error.statusCode == 404 { postError = "삭제되었거나 찾을 수 없는 게시글입니다." }
            catch { postError = error.localizedDescription }
        }
    }

    /// Blocks the other member (server PR #52). The server then hides this room from both lists and
    /// rejects further messages, so the screen closes.
    @MainActor private func blockPartner() async {
        guard !blocking, let partnerID else { return }
        blocking = true; defer { blocking = false }
        do {
            _ = try await api.block(userID: partnerID)
            if let me = currentUserID { BlockedUserNames(accountID: me).remember(room.partnerName, for: partnerID) }
            NotificationCenter.default.post(name: .findersModerationChanged, object: nil)
            chat.disconnect()
            dismiss()
        } catch is CancellationError {} catch { blockError = error.localizedDescription }
    }

    private var connectionBanner: some View {
        HStack(spacing: 8) {
            if chat.errorMessage == nil { ProgressView().controlSize(.mini).tint(ChatColors.bannerText) }
            else { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12)) }
            Text(chat.errorMessage ?? "실시간 채팅에 연결하는 중입니다…").font(chatFont(12, "Medium"))
        }.foregroundStyle(ChatColors.bannerText).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 9).background(ChatColors.banner)
    }

    private func daySeparator(_ value: String) -> some View {
        Text(chatDayLabel(value)).font(chatFont(11, "Medium")).foregroundStyle(ChatColors.gray)
            .padding(.horizontal, 12).padding(.vertical, 5).background(ChatColors.field, in: Capsule())
            .frame(maxWidth: .infinity).padding(.vertical, 6)
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("", text: $draft,
                      prompt: Text(chat.isConnected ? "메시지를 입력하세요" : "서버 연결을 기다리는 중…").foregroundStyle(ChatColors.gray),
                      axis: .vertical)
                .font(chatFont(15)).lineLimit(1...5)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(ChatColors.field, in: RoundedRectangle(cornerRadius: 22))
                .focused($composerFocused).disabled(!chat.isConnected)
                .onChange(of: draft) { _, value in
                    if value.count > 2000 { draft = String(value.prefix(2000)) }
                    if sendError != nil { sendError = nil }
                }
            Button(action: send) {
                Image(systemName: "paperplane.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(canSend ? ChatColors.green : Color(hex: 0xC8D6CA), in: Circle())
            }.buttonStyle(.plain).disabled(!canSend).accessibilityLabel("보내기")
        }.padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 10).background(.white)
            .overlay(alignment: .top) { Rectangle().fill(ChatColors.line).frame(height: 0.5) }
    }

    private func messageBubble(_ message: ChatMessage, continued: Bool) -> some View {
        let mine = currentUserID != nil && message.senderId == currentUserID
        return HStack(spacing: 0) {
            if mine { Spacer(minLength: 48) }
            HStack(alignment: .bottom, spacing: 6) {
                if mine { meta(message, mine: true) }
                Text(message.content).font(chatFont(15)).foregroundStyle(mine ? .white : ChatColors.text).lineSpacing(4)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(mine ? ChatColors.green : ChatColors.incoming, in: UnevenRoundedRectangle(
                        topLeadingRadius: mine || continued ? 18 : 6, bottomLeadingRadius: 18,
                        bottomTrailingRadius: 18, topTrailingRadius: mine && !continued ? 6 : 18))
                if !mine { meta(message, mine: false) }
            }.frame(maxWidth: 320, alignment: mine ? .trailing : .leading)
            if !mine { Spacer(minLength: 48) }
        }.frame(maxWidth: .infinity).padding(.top, continued ? 0 : 6)
    }

    private func meta(_ message: ChatMessage, mine: Bool) -> some View {
        VStack(alignment: mine ? .trailing : .leading, spacing: 2) {
            if mine {
                let read = (message.unreadCount ?? 1) == 0
                Text(read ? "읽음" : "안읽음").font(chatFont(10, "Medium")).foregroundStyle(read ? ChatColors.green : ChatColors.gray)
            }
            Text(chatClock(message.createdAt)).font(chatFont(10)).foregroundStyle(ChatColors.gray)
        }.fixedSize()
    }

    private func send() {
        guard canSend else { return }
        let submitted = draft
        sendError = nil
        Task { @MainActor in
            do { try await chat.send(submitted); if draft == submitted { draft = "" } }
            catch is CancellationError {} catch { sendError = error.localizedDescription }
        }
    }
}
