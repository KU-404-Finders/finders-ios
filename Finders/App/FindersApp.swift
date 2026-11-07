import SwiftUI
import UIKit

// Every screen draws its own FinderNavBar and hides the system bar, which also disables UIKit's
// edge-swipe back gesture. Re-attach the gesture so swiping from the left edge still pops the stack.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
        interactivePopGestureRecognizer?.isEnabled = true
    }
    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}

@main
struct FindersApp: App {
    @UIApplicationDelegateAdaptor(FindersAppDelegate.self) private var appDelegate
    @StateObject private var session = AppSession()
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup {
            ZStack {
                if session.isRestoring { ProgressView() }
                else if session.isAuthenticated { MainTabView() }
                else { WelcomeView() }
            }
            .environmentObject(session)
            .environment(\.font, .finder(14))
            .tint(FinderTheme.green)
            .preferredColorScheme(.light)
            .task { await session.restore() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { appDelegate.refreshInstallationID() }
            }
        }
    }
}

/// Screen a notification tap opens on top of the current tab (Android MainActivity deep links).
private enum NotificationRoute: Hashable, Identifiable {
    case room(ChatRoom)
    case item(FinderItem)
    var id: String {
        switch self {
        case .room(let room): return "room-\(room.id)"
        case .item(let item): return item.stableID
        }
    }
}

// MainNavGraph starts at Found; AppBottomBar has these four routes in this order.
struct MainTabView: View {
    @EnvironmentObject private var session: AppSession
    @ObservedObject private var router = NotificationRouter.shared
    @ObservedObject private var unread = ChatUnreadStore.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 1
    @State private var showsSearch = false
    @State private var route: NotificationRoute?
    @State private var routeError: String?
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Group {
                    switch tab {
                    case 0: BoardView(type: .lost, onProfile: { tab = 3 })
                    case 1: BoardView(type: .found, onProfile: { tab = 3 })
                    case 2: ChatListView(onBack: { tab = 1 })
                    default: ProfileView(onHome: { tab = 1 }, onSearch: { showsSearch = true })
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                bottomBar
            }
            .background(FinderTheme.canvas)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showsSearch) { SearchView() }
            .navigationDestination(item: $route) { route in
                switch route {
                case .room(let room): ChatRoomView(room: room)
                case .item(let item): ItemDetailView(initialItem: item)
                }
            }
        }
        // Android asks for POST_NOTIFICATIONS once when a main route is first shown.
        .task { await FindersNotifications.requestAuthorizationOnce() }
        // Chat tab badge: refresh on launch, on return to the foreground, and when a push arrives.
        .task { unread.refresh(using: session.client) }
        .onChange(of: scenePhase) { _, phase in if phase == .active { unread.refresh(using: session.client) } }
        .onChange(of: router.pending) { _, target in if target != nil { unread.refresh(using: session.client) } }
        .onDisappear { unread.clear() }
        // A plain Task: clearing `pending` inside a `.task(id:)` would cancel the fetch it started.
        .onChange(of: router.pending, initial: true) { _, target in
            guard target != nil else { return }
            Task { await openPendingNotification() }
        }
        .alert("알림을 열 수 없습니다", isPresented: Binding(get: { routeError != nil }, set: { if !$0 { routeError = nil } })) {
            Button("확인", role: .cancel) {}
        } message: { Text(routeError ?? "") }
    }

    /// Consumes the pending target once, like Android's `pendingNotificationTarget = null`, and skips
    /// navigation when that screen is already open.
    @MainActor private func openPendingNotification() async {
        guard let target = router.pending, session.isAuthenticated else { return }
        router.pending = nil
        do {
            switch target {
            case .chat(let roomID):
                if case .room(let current)? = route, current.id == roomID { return }
                tab = 2
                guard let room = try await session.client.findRoom(id: roomID) else { routeError = "채팅방을 찾을 수 없습니다."; return }
                route = .room(room)
            case .post(let postID, let postType):
                if case .item(let current)? = route, current.id == postID, current.type == postType { return }
                tab = postType == .lost ? 0 : 1
                route = .item(try await session.client.item(type: postType, id: postID))
            }
        } catch is CancellationError {} catch { routeError = error.localizedDescription }
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            tabButton(0, "분실물", icon: "magnifyingglass", selectedIcon: "magnifyingglass")
            tabButton(1, "습득물", icon: "checkmark.circle", selectedIcon: "checkmark.circle.fill")
            tabButton(2, "채팅", icon: "bubble.left.and.bubble.right", selectedIcon: "bubble.left.and.bubble.right.fill", badge: unread.total)
            tabButton(3, "마이페이지", icon: "person", selectedIcon: "person.fill")
        }.frame(height: 80).background(Color.white.ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) { Rectangle().fill(Color.black.opacity(0.06)).frame(height: 0.5) }
    }
    private func tabButton(_ index: Int, _ title: String, icon: String, selectedIcon: String, badge: Int = 0) -> some View {
        let selected = tab == index
        return Button { withAnimation(.easeOut(duration: 0.18)) { tab = index } } label: {
            VStack(spacing: 5) {
                Image(systemName: selected ? selectedIcon : icon).font(.system(size: 21, weight: selected ? .semibold : .regular))
                    .frame(width: 64, height: 32)
                    .background(selected ? Color(hex: 0xE7F3E9) : .clear, in: Capsule())
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            Text(badge > 99 ? "99+" : String(badge)).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 5).frame(minWidth: 17, minHeight: 17)
                                .background(Color(hex: 0xE53935), in: Capsule())
                                .offset(x: 4, y: -4)
                        }
                    }
                Text(title).finderFont(12, selected ? .semibold : .regular)
            }.foregroundStyle(selected ? FinderTheme.green : Color(hex: 0x8A8A8A))
                .frame(maxWidth: .infinity).frame(height: 72).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityValue(badge > 0 ? "안 읽은 메시지 \(badge)개" : "")
    }
}
