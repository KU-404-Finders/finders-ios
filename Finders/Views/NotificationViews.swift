import SwiftUI
import UIKit
import UserNotifications

// 알림함과 알림 설정 (server PR #61, docs/notification-inbox.md). Android has no screen for these yet,
// so the layout follows the iOS Settings and Mail lists instead of an Android counterpart.

/// Bell in the green top bars, left of the search button: opens the inbox in one tap and shows how
/// many chat rooms have unread notifications.
struct InboxBellLink: View {
    @ObservedObject private var unread = ChatUnreadStore.shared
    var body: some View {
        NavigationLink { NotificationInboxView() } label: {
            Image(systemName: "bell").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .overlay(alignment: .topTrailing) {
                    if unread.inboxUnread > 0 {
                        Text(unread.inboxUnread > 99 ? "99+" : String(unread.inboxUnread))
                            .font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 5).frame(minWidth: 17, minHeight: 17)
                            .background(Color(hex: 0xE53935), in: Capsule()).offset(x: -2, y: 3)
                    }
                }
                .contentShape(Circle())
        }.buttonStyle(.plain).accessibilityLabel("알림함")
            .accessibilityValue(unread.inboxUnread > 0 ? "새 알림 \(unread.inboxUnread)개" : "")
    }
}

/// 알림함, opened from the bell. Unread rows of one chat room arrive grouped; opening a row reads it
/// and opens the room.
struct NotificationInboxView: View {
    @EnvironmentObject private var session: AppSession
    @ObservedObject private var unread = ChatUnreadStore.shared
    @State private var items: [InboxNotification] = []
    @State private var snapshot: Int64?
    @State private var nextBefore: Int64?
    @State private var loading = true
    @State private var loadingMore = false
    @State private var working = false
    @State private var unsupported: String?
    @State private var error: String?
    @State private var openRoom: ChatRoom?
    @State private var openPost: FinderItem?
    @State private var confirmsDeleteAll = false

    private var hasUnread: Bool { items.contains(where: \.isUnread) }
    /// Deletions are kept on this device (the server has no delete endpoint); see `InboxDeletions`.
    private var deletions: InboxDeletions? { session.user.map { InboxDeletions(accountID: $0.id) } }

    var body: some View {
        VStack(spacing: 0) {
            FinderNavBar(title: "알림함") {
                HStack(spacing: 16) {
                    if hasUnread {
                        Button("모두 읽음") { Task { await readAll() } }
                            .finderFont(15, .semibold).foregroundStyle(FinderTheme.green).frame(minHeight: 44)
                    }
                    if !items.isEmpty {
                        Button("전체 삭제") { confirmsDeleteAll = true }
                            .finderFont(15, .semibold).foregroundStyle(Color(hex: 0xD32F2F)).frame(minHeight: 44)
                    }
                }.padding(.trailing, 10).disabled(working)
            }
            List {
                if let unsupported {
                    placeholder(symbol: "bell.slash", title: "알림함을 사용할 수 없습니다", message: unsupported)
                } else if loading && items.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                        .listRowSeparator(.hidden).listRowBackground(Color.clear)
                } else if let error, items.isEmpty {
                    placeholder(symbol: "exclamationmark.triangle", title: "알림을 불러오지 못했습니다", message: error)
                } else if items.isEmpty {
                    placeholder(symbol: "bell", title: "받은 알림이 없습니다", message: "새 채팅과 내 글에 달린 댓글이 여기에 모입니다.")
                } else {
                    if let error {
                        Text(error).finderFont(13).foregroundStyle(FinderTheme.orange).listRowSeparator(.hidden)
                    }
                    ForEach(items) { item in
                        Button { Task { await open(item) } } label: { row(item) }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                // The app-wide green tint would otherwise colour the destructive action too.
                                Button("삭제", role: .destructive) { Task { await delete(item) } }.tint(Color(hex: 0xD32F2F))
                                if item.isUnread {
                                    Button("읽음") { Task { await read(item) } }.tint(FinderTheme.green)
                                }
                            }
                            .alignmentGuide(.listRowSeparatorLeading) { _ in 72 }
                    }
                    if nextBefore != nil {
                        ProgressView().frame(maxWidth: .infinity).listRowSeparator(.hidden)
                            .onAppear { Task { await load(reset: false) } }
                    }
                }
            }.listStyle(.plain).scrollContentBackground(.hidden).finderRefreshable { await load(reset: true) }
        }
        .background(.white).foregroundStyle(FinderTheme.ink)
        .toolbar(.hidden, for: .navigationBar).navigationBarBackButtonHidden()
        // Runs again when the user comes back from a room, so rows read there show as read.
        .task { await load(reset: true) }
        .onChange(of: unread.arrivals) { _, _ in Task { await load(reset: true) } }
        .navigationDestination(item: $openRoom) { ChatRoomView(room: $0) }
        .navigationDestination(item: $openPost) { ItemDetailView(initialItem: $0) }
        .confirmationDialog("알림을 모두 삭제할까요?", isPresented: $confirmsDeleteAll, titleVisibility: .visible) {
            Button("전체 삭제", role: .destructive) { Task { await deleteAll() } }
            Button("취소", role: .cancel) {}
        } message: { Text("지금 보이는 알림이 모두 읽음 처리되고 알림함에서 지워집니다.") }
    }

    private func row(_ item: InboxNotification) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(item.isUnread ? FinderTheme.green : .clear).frame(width: 9, height: 9).padding(.top, 16)
                .accessibilityLabel(item.isUnread ? "읽지 않음" : "")
            Image(systemName: item.symbolName).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(item.isUnread ? FinderTheme.green : SettingsStyle.secondary)
                .frame(width: 40, height: 40)
                .background(item.isUnread ? FinderTheme.mint : Color(hex: 0xEFEFF1), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.titleLabel).finderFont(15, item.isUnread ? .bold : .medium).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(item.timeLabel).finderFont(12).foregroundStyle(SettingsStyle.secondary).fixedSize()
                }
                if !item.bodyLabel.isEmpty {
                    Text(item.bodyLabel).finderFont(14)
                        .foregroundStyle(item.isUnread ? Color(hex: 0x3C3C43) : SettingsStyle.secondary)
                        .lineLimit(2).multilineTextAlignment(.leading)
                }
                if let label = item.unreadLabel {
                    Text(label).finderFont(12, .semibold).foregroundStyle(FinderTheme.green)
                }
            }
        }.padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }

    private func placeholder(symbol: String, title: String, message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 34, weight: .regular)).foregroundStyle(Color(hex: 0xC7C7CC))
            Text(title).finderFont(16, .semibold)
            Text(message).finderFont(13).foregroundStyle(SettingsStyle.secondary).multilineTextAlignment(.center).lineSpacing(3)
        }.frame(maxWidth: .infinity).padding(.top, 90).padding(.horizontal, 24)
            .listRowSeparator(.hidden).listRowBackground(Color.clear)
    }

    @MainActor private func load(reset: Bool) async {
        if reset { loading = true }
        else {
            guard !loadingMore, snapshot != nil, nextBefore != nil else { return }
            loadingMore = true
        }
        defer { if reset { loading = false } else { loadingMore = false } }
        do {
            var page = reset ? try await session.client.notifications()
                             : try await session.client.notifications(snapshot: snapshot, before: nextBefore)
            try Task.checkCancellation()
            if reset { items = []; snapshot = page.snapshotSequence }
            append(page)
            // A page made only of deleted rows would leave the list empty with more to come.
            var extraPages = 0
            while items.isEmpty, let snapshot, let before = nextBefore, extraPages < 5 {
                page = try await session.client.notifications(snapshot: snapshot, before: before)
                try Task.checkCancellation()
                append(page); extraPages += 1
            }
            error = nil; unsupported = nil
            if reset { ChatUnreadStore.shared.refreshInbox() }
        } catch is CancellationError {
        } catch let failure as APIError where failure.isUnsupported {
            unsupported = failure.localizedDescription; items = []; nextBefore = nil
        } catch { self.error = error.localizedDescription }
    }

    /// Adds the page's rows that were not deleted on this device and moves the cursor. Rows on later
    /// pages are older than the cursor, so paging stops once it is inside the "전체 삭제" range.
    @MainActor private func append(_ page: InboxPage) {
        let known = Set(items.map(\.id))
        let fresh = page.items.filter { !known.contains($0.id) }
        items.append(contentsOf: deletions?.visible(fresh) ?? fresh)
        let cleared = deletions?.clearedThrough ?? 0
        nextBefore = page.nextBeforeSequence.flatMap { $0 - 1 > cleared ? $0 : nil }
    }

    @MainActor private func open(_ item: InboxNotification) async {
        guard !working else { return }
        working = true; defer { working = false }
        do {
            if item.isUnread { try await session.client.markNotificationRead(id: item.id) }
            switch item.target {
            case .chat(let roomID)?:
                guard let room = try await session.client.findRoom(id: roomID) else {
                    error = "채팅방을 찾을 수 없습니다."; await load(reset: true); return
                }
                error = nil; openRoom = room
            case .post(let postID, let postType)?:
                // Comment rows (server PR #63) open the post the comment was written on.
                let post = try await session.client.item(type: postType, id: postID)
                error = nil; openPost = post
            case nil:
                await load(reset: true)
            }
        } catch is CancellationError {
        } catch let failure as APIError where failure.statusCode == 404 {
            error = "삭제되었거나 찾을 수 없는 게시글입니다."; await load(reset: true)
        } catch { self.error = error.localizedDescription }
    }

    @MainActor private func read(_ item: InboxNotification) async {
        guard !working else { return }
        working = true; defer { working = false }
        do { try await session.client.markNotificationRead(id: item.id); await load(reset: true) }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    /// Reads the row on the server first when it is unread (so the bell count drops), then hides it.
    @MainActor private func delete(_ item: InboxNotification) async {
        guard !working else { return }
        working = true; defer { working = false }
        do {
            if item.isUnread { try await session.client.markNotificationRead(id: item.id) }
            deletions?.delete(item, among: items)
            withAnimation { items.removeAll { $0.id == item.id } }
            error = nil; ChatUnreadStore.shared.refreshInbox()
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    @MainActor private func deleteAll() async {
        guard !working, let snapshot else { return }
        working = true; defer { working = false }
        do {
            if hasUnread { try await session.client.markAllNotificationsRead(through: snapshot) }
            deletions?.deleteAll(through: snapshot)
            withAnimation { items = [] }
            nextBefore = nil; error = nil
            await load(reset: true)   // notifications that arrived after the snapshot
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    @MainActor private func readAll() async {
        guard !working, let snapshot else { return }
        working = true; defer { working = false }
        do { try await session.client.markAllNotificationsRead(through: snapshot); await load(reset: true) }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
}

/// 마이페이지 → 알림 설정. Like the Settings app there is no save button: each change is sent as a
/// PATCH with only the changed fields, and a rejected change snaps back to the stored value.
/// Rows are plain text without tile icons, as on the inner pages of the Settings app. The server
/// also stores quiet hours (`quietHours`); this screen does not offer them.
struct NotificationSettingsView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.scenePhase) private var scenePhase
    @State private var saved: NotificationSettings?
    @State private var draft: NotificationSettings?
    @State private var loading = true
    @State private var unsupported: String?
    @State private var error: String?
    @State private var systemDenied = false
    @State private var saveTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            FinderNavBar(title: "알림 설정")
            List {
                if systemDenied { systemSection }
                if let unsupported {
                    Section { Text(unsupported).finderFont(14).foregroundStyle(SettingsStyle.secondary).lineSpacing(3) }
                } else if let draft {
                    if let error {
                        Section { Text(error).finderFont(14).foregroundStyle(FinderTheme.orange) }
                    }
                    Section {
                        Toggle(isOn: bind(\.chatEnabled, true)) { title("채팅 알림") }
                    } header: { header("채팅") }
                    Section {
                        Toggle(isOn: bind(\.commentEnabled, true)) { title("댓글 알림") }
                        Toggle(isOn: bind(\.similarItemEnabled, true)) { title("유사 게시글 알림") }
                        if draft.similarItemEnabled {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    title("알림 기준 유사도")
                                    Spacer()
                                    Text("\(draft.thresholdPercent)% 이상").finderFont(15).foregroundStyle(SettingsStyle.secondary)
                                }
                                Slider(value: bind(\.similarityThreshold, 0.5, save: false), in: 0.05...1, step: 0.05) { editing in
                                    if !editing { scheduleSave() }
                                }.accessibilityLabel("알림 기준 유사도")
                            }.padding(.vertical, 4)
                        }
                    } header: { header("게시글") }
                } else if loading {
                    Section { ProgressView().frame(maxWidth: .infinity) }.listRowBackground(Color.clear)
                } else {
                    Section { ErrorNotice(message: error ?? "알림 설정을 불러오지 못했습니다.", retry: { Task { await load() } }) }
                }
            }.listStyle(.insetGrouped).scrollContentBackground(.hidden).contentMargins(.top, 16, for: .scrollContent)
                .tint(FinderTheme.green).finderRefreshable { await load() }
        }
        .background(SettingsStyle.canvas).foregroundStyle(FinderTheme.ink)
        .toolbar(.hidden, for: .navigationBar).navigationBarBackButtonHidden()
        .task { await load() }
        .task(id: scenePhase) { await refreshSystemStatus() }
        .onDisappear(perform: flush)
    }

    private var systemSection: some View {
        Section {
            Button {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
            } label: {
                HStack {
                    title("iPhone 알림 켜기")
                    Spacer()
                    Text("설정 열기").finderFont(15).foregroundStyle(FinderTheme.green)
                }
            }
        } footer: {
            Text("iPhone 설정에서 찾을건대 알림이 꺼져 있어 푸시가 표시되지 않습니다.")
                .finderFont(12).foregroundStyle(SettingsStyle.secondary).lineSpacing(2)
        }
    }

    private func title(_ text: String) -> some View { Text(text).finderFont(16).foregroundStyle(FinderTheme.ink) }
    private func header(_ text: String) -> some View { Text(text).finderFont(13).foregroundStyle(SettingsStyle.secondary) }

    /// Binding into the draft. Toggles save at once; the slider saves when the drag ends.
    private func bind<T>(_ path: WritableKeyPath<NotificationSettings, T>, _ fallback: T, save: Bool = true) -> Binding<T> {
        Binding(get: { draft?[keyPath: path] ?? fallback },
                set: { draft?[keyPath: path] = $0; if save { scheduleSave() } })
    }

    /// The newest change wins: a save that has not started yet is replaced.
    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            guard !Task.isCancelled else { return }
            await save()
        }
    }

    private func pendingPatch() -> NotificationSettingsPatch? {
        guard let saved, let draft else { return nil }
        return saved.patch(to: draft, timeZone: saved.quietHours.timeZone)
    }

    @MainActor private func save() async {
        guard let sent = draft, let patch = pendingPatch() else { return }
        do {
            let result = try await session.client.updateNotificationSettings(patch)
            saved = result; error = nil
            if draft == sent { draft = result }   // keep edits made while the request was in flight
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
            draft = saved
        }
    }

    /// Leaving mid-drag: send what the slider shows without touching view state afterwards.
    private func flush() {
        saveTask?.cancel(); saveTask = nil
        guard let patch = pendingPatch() else { return }
        let client = session.client
        Task { _ = try? await client.updateNotificationSettings(patch) }
    }

    @MainActor private func load() async {
        loading = true; defer { loading = false }
        do {
            let result = try await session.client.notificationSettings()
            try Task.checkCancellation()
            saved = result; draft = result; error = nil; unsupported = nil
        } catch is CancellationError {
        } catch let failure as APIError where failure.isUnsupported {
            unsupported = failure.localizedDescription; saved = nil; draft = nil
        } catch { self.error = error.localizedDescription }
    }

    @MainActor private func refreshSystemStatus() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        systemDenied = status == .denied
    }
}
