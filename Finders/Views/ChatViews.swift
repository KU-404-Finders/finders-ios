import SwiftUI

// These screens follow ChatListScreen.kt and ChatRoomScreen.kt.
private enum ChatColors {
    static let green = Color(red: 27 / 255, green: 100 / 255, blue: 37 / 255)
    static let field = Color(white: 244 / 255)
    static let gray = Color(white: 138 / 255)
    static let text = Color(white: 34 / 255)
    static let error = Color(red: 211 / 255, green: 47 / 255, blue: 47 / 255)
    static let mine = Color(red: 228 / 255, green: 246 / 255, blue: 229 / 255)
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

struct ChatListView: View {
    var onBack: (() -> Void)? = nil
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var rooms: [ChatRoom] = []
    @State private var loading = true
    @State private var error: String?
    @State private var page = 0
    @State private var hasMore = true
    @State private var requestID = UUID()

    var body: some View {
        VStack(spacing: 0) {
            ChatBackTitleBar(title: "채팅") {
                if let onBack { onBack() } else { dismiss() }
            }
            if loading && rooms.isEmpty {
                ProgressView().tint(ChatColors.green).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                Text(error).font(chatFont(14)).foregroundStyle(ChatColors.error)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if rooms.isEmpty {
                Text("아직 참여 중인 채팅방이 없습니다.").font(chatFont(14)).foregroundStyle(ChatColors.gray)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rooms) { room in
                            NavigationLink { ChatRoomView(room: room) } label: { roomRow(room) }.buttonStyle(.plain)
                        }
                        if hasMore {
                            Color.clear.frame(height: 1).onAppear { Task { await load(reset: false) } }
                        }
                    }
                }.refreshable { await load(reset: true) }
            }
        }.background(.white).toolbar(.hidden, for: .navigationBar).navigationBarBackButtonHidden()
            .task { await load(reset: true) }
    }

    private func roomRow(_ room: ChatRoom) -> some View {
        HStack(spacing: 12) {
            Text("채팅").font(chatFont(11)).foregroundStyle(ChatColors.gray)
                .frame(width: 62, height: 62).background(Color(white: 237 / 255), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 5) {
                Text(room.displayTitle).font(chatFont(15, "Bold")).foregroundStyle(ChatColors.text).lineLimit(1)
                Text("참여자 \(room.creatorId) · \(room.recipientId)").font(chatFont(12)).foregroundStyle(ChatColors.gray)
                Text(room.previewText).font(chatFont(13)).foregroundStyle(Color(white: 85 / 255)).lineLimit(1)
            }.frame(maxWidth: .infinity, alignment: .leading)
            // Android shows HH:mm of lastMessageAt ?: createdAt; chat times are UTC, so convert to the device zone.
            Text(chatClock(room.activityAt)).font(chatFont(11)).foregroundStyle(ChatColors.gray)
        }.padding(.horizontal, 18).padding(.vertical, 16).background(.white).contentShape(Rectangle())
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
            if reset { rooms = result } else {
                let existing = Set(rooms.map(\.id))
                rooms.append(contentsOf: result.filter { !existing.contains($0.id) })
            }
            page = nextPage; hasMore = !result.isEmpty
        } catch is CancellationError {} catch { if requestID == request { self.error = error.localizedDescription } }
    }
}

struct ChatRoomView: View {
    let room: ChatRoom
    @EnvironmentObject private var session: AppSession

    var body: some View {
        ChatConversationView(room: room, api: session.client, currentUserID: session.user?.id)
            .toolbar(.hidden, for: .navigationBar).navigationBarBackButtonHidden()
            .toolbar(.hidden, for: .tabBar)
    }
}

private struct ChatConversationView: View {
    let room: ChatRoom
    let currentUserID: Int64?
    @StateObject private var chat: ChatClient
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft = ""
    @State private var sendError: String?
    @FocusState private var composerFocused: Bool
    private var canSend: Bool { chat.isConnected && !draft.trimmed.isEmpty && !chat.isSending }

    init(room: ChatRoom, api: APIClient, currentUserID: Int64?) {
        self.room = room; self.currentUserID = currentUserID
        _chat = StateObject(wrappedValue: ChatClient(api: api))
    }

    var body: some View {
        VStack(spacing: 0) {
            ChatBackTitleBar(title: "1:1 채팅") { dismiss() }
            if !chat.isConnected || chat.errorMessage != nil {
                Text(chat.errorMessage ?? "실시간 채팅 연결 중...")
                    .font(chatFont(12)).foregroundStyle(ChatColors.error)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 8)
            }
            Text("채팅방 #\(room.id)").font(chatFont(12)).foregroundStyle(ChatColors.gray)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 10)
                .background(Color(white: 249 / 255))

            if chat.isLoading && chat.messages.isEmpty {
                ProgressView().tint(ChatColors.green).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let sendError {
                Text(sendError).font(chatFont(14)).foregroundStyle(ChatColors.error).padding(20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if chat.messages.isEmpty {
                Text("아직 메시지가 없습니다.").font(chatFont(14)).foregroundStyle(ChatColors.gray)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            if chat.hasOlderMessages {
                                Color.clear.frame(height: 1).onAppear {
                                    Task { await chat.loadOlder() }
                                }
                            }
                            ForEach(chat.messages) { message in
                                messageBubble(message).id(message.id)
                            }
                            Color.clear.frame(height: 1).id("latest-message")
                        }.padding(.horizontal, 16).padding(.vertical, 16)
                    }.defaultScrollAnchor(.bottom).scrollDismissesKeyboard(.interactively)
                        .onChange(of: chat.messages.last?.id) { _, lastID in
                            if lastID != nil { proxy.scrollTo("latest-message", anchor: .bottom) }
                        }
                        .onChange(of: composerFocused) { _, focused in
                            if focused { proxy.scrollTo("latest-message", anchor: .bottom) }
                        }
                }
            }
            composer
        }.background(.white).foregroundStyle(ChatColors.text)
            .task(id: room.id) { await chat.connect(roomID: room.id) }
            .onDisappear { chat.disconnect() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { chat.disconnect() }
                else if phase == .active && !chat.isConnected && !chat.isLoading {
                    Task { await chat.connect(roomID: room.id) }
                }
            }
    }

    private var composer: some View {
        HStack(spacing: 10) {
            TextField("", text: $draft, prompt: Text(chat.isConnected ? "메시지를 입력하세요." : "서버 연결을 기다리는 중...").foregroundStyle(ChatColors.gray))
                .font(chatFont(13)).padding(.horizontal, 16).frame(height: 56)
                .background(ChatColors.field, in: RoundedRectangle(cornerRadius: 12))
                .focused($composerFocused).disabled(!chat.isConnected).submitLabel(.send).onSubmit(send)
                .onChange(of: draft) { _, value in
                    if value.count > 2000 { draft = String(value.prefix(2000)) }
                    if sendError != nil { sendError = nil }
                }
            Button(action: send) {
                Text("➤").font(chatFont(18, "Bold")).foregroundStyle(.white).frame(width: 42, height: 42)
                    .background(canSend ? ChatColors.green : Color(red: 183 / 255, green: 203 / 255, blue: 185 / 255), in: Circle())
            }.buttonStyle(.plain).disabled(!canSend)
        }.padding(.horizontal, 16).padding(.vertical, 10).background(.white)
    }

    private func messageBubble(_ message: ChatMessage) -> some View {
        let mine = currentUserID != nil && message.senderId == currentUserID
        return HStack {
            if mine { Spacer(minLength: 30) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
                if !mine {
                    Text("사용자 #\(message.senderId)").font(chatFont(11)).foregroundStyle(ChatColors.gray)
                }
                Text(message.content).font(chatFont(14)).foregroundStyle(ChatColors.text).lineSpacing(4).textSelection(.enabled)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(mine ? ChatColors.mine : ChatColors.field, in: UnevenRoundedRectangle(
                        topLeadingRadius: 16, bottomLeadingRadius: mine ? 16 : 4,
                        bottomTrailingRadius: mine ? 4 : 16, topTrailingRadius: 16))
                    .frame(maxWidth: 280, alignment: mine ? .trailing : .leading)
                HStack(spacing: 6) {
                    Text(chatClock(message.createdAt)).font(chatFont(10)).foregroundStyle(ChatColors.gray)
                    // Android ChatRoomScreen: own messages show 읽음 (unreadCount == 0) or 안읽음.
                    if mine {
                        let read = (message.unreadCount ?? 1) == 0
                        Text(read ? "읽음" : "안읽음").font(chatFont(10, "Medium"))
                            .foregroundStyle(read ? ChatColors.green : ChatColors.gray)
                    }
                }
            }
            if !mine { Spacer(minLength: 30) }
        }.frame(maxWidth: .infinity)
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

private struct ChatBackTitleBar: View {
    let title: String
    let back: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Button(action: back) {
                Image("img_left_arrow").resizable().scaledToFit().frame(width: 24, height: 24)
            }.accessibilityLabel("뒤로가기")
            Text(title).font(chatFont(22, "Bold")).foregroundStyle(Color(white: 30 / 255))
            Spacer(minLength: 0)
        }.padding(.horizontal, 10).frame(height: 56).background(ChatColors.field)
    }
}
