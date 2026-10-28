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
    @StateObject private var session = AppSession()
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
        }
    }
}

// MainNavGraph starts at Found; AppBottomBar has these four routes in this order.
struct MainTabView: View {
    @State private var tab = 1
    @State private var showsSearch = false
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
        }
    }
    private var bottomBar: some View {
        HStack(spacing: 0) {
            tabButton(0, "분실물", icon: "magnifyingglass", selectedIcon: "magnifyingglass")
            tabButton(1, "습득물", icon: "checkmark.circle", selectedIcon: "checkmark.circle.fill")
            tabButton(2, "채팅", icon: "bubble.left.and.bubble.right", selectedIcon: "bubble.left.and.bubble.right.fill")
            tabButton(3, "마이페이지", icon: "person", selectedIcon: "person.fill")
        }.frame(height: 80).background(Color.white.ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) { Rectangle().fill(Color.black.opacity(0.06)).frame(height: 0.5) }
    }
    private func tabButton(_ index: Int, _ title: String, icon: String, selectedIcon: String) -> some View {
        let selected = tab == index
        return Button { withAnimation(.easeOut(duration: 0.18)) { tab = index } } label: {
            VStack(spacing: 5) {
                Image(systemName: selected ? selectedIcon : icon).font(.system(size: 21, weight: selected ? .semibold : .regular))
                    .frame(width: 64, height: 32)
                    .background(selected ? Color(hex: 0xE7F3E9) : .clear, in: Capsule())
                Text(title).finderFont(12, selected ? .semibold : .regular)
            }.foregroundStyle(selected ? FinderTheme.green : Color(hex: 0x8A8A8A))
                .frame(maxWidth: .infinity).frame(height: 72).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}
