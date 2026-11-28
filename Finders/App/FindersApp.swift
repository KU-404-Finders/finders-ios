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
                guard phase == .active else { return }
                appDelegate.refreshInstallationID()
                Task { await FindersNotifications.removeMisdirected() }
            }
            // Login and logout change whose notifications may stay in Notification Center.
            .onChange(of: session.isAuthenticated) { _, _ in
                Task { await FindersNotifications.removeMisdirected() }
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
// The bar itself is the system tab bar, so iOS 26 and later draw it as floating Liquid Glass with
// content scrolling underneath; earlier versions get the standard bar. Pushed screens cover it
// because the TabView sits inside the navigation stack.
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
            TabView(selection: $tab) {
                BoardView(type: .lost, onProfile: { tab = 3 })
                    .tabItem { Label("분실물", systemImage: "magnifyingglass") }.tag(0)
                BoardView(type: .found, onProfile: { tab = 3 })
                    .tabItem { Label("습득물", systemImage: "checkmark.circle") }.tag(1)
                ChatListView(onBack: { tab = 1 })
                    .tabItem { Label("채팅", systemImage: "bubble.left.and.bubble.right") }.tag(2)
                    .badge(unread.total)
                ProfileView(onHome: { tab = 1 }, onSearch: { showsSearch = true })
                    .tabItem { Label("마이페이지", systemImage: "person") }.tag(3)
            }
            .tint(FinderTheme.green)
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
}
