import SwiftUI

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
            tabButton(0, "분실물", icon: .search)
            tabButton(1, "습득물", icon: .checkCircle)
            tabButton(2, "채팅", icon: .chat)
            tabButton(3, "마이페이지", icon: .person)
        }.frame(height: 80).background(Color.white.ignoresSafeArea(edges: .bottom))
    }
    private func tabButton(_ index: Int, _ title: String, icon: AndroidIcon.Kind) -> some View {
        Button { tab = index } label: {
            VStack(spacing: 4) {
                AndroidIcon(kind: icon).frame(width: 24, height: 24)
                    .frame(width: 64, height: 32)
                    .background(tab == index ? Color(hex: 0xE7F3E9) : .clear, in: Capsule())
                Text(title).finderFont(12, tab == index ? .medium : .regular)
            }.foregroundStyle(tab == index ? FinderTheme.green : .gray)
                .frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(tab == index ? .isSelected : [])
    }
}

// Material outlined icon geometry used by Android's AppBottomBar.
struct AndroidIcon: View {
    enum Kind { case search, checkCircle, chat, person, account }
    let kind: Kind
    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width, proxy.size.height) / 24
            Path { p in
                switch kind {
                case .search:
                    p.addEllipse(in: CGRect(x: 3.5, y: 3.5, width: 13, height: 13))
                    p.move(to: CGPoint(x: 15, y: 15)); p.addLine(to: CGPoint(x: 21, y: 21))
                case .checkCircle:
                    p.addEllipse(in: CGRect(x: 3, y: 3, width: 18, height: 18))
                    p.move(to: CGPoint(x: 7, y: 12)); p.addLine(to: CGPoint(x: 10.5, y: 15.5)); p.addLine(to: CGPoint(x: 17, y: 9))
                case .chat:
                    p.move(to: CGPoint(x: 3, y: 3)); p.addLine(to: CGPoint(x: 21, y: 3)); p.addLine(to: CGPoint(x: 21, y: 17)); p.addLine(to: CGPoint(x: 7, y: 17)); p.addLine(to: CGPoint(x: 3, y: 21)); p.closeSubpath()
                case .person:
                    p.addEllipse(in: CGRect(x: 8, y: 3, width: 8, height: 8))
                    p.move(to: CGPoint(x: 4, y: 21)); p.addLine(to: CGPoint(x: 4, y: 18)); p.addCurve(to: CGPoint(x: 20, y: 18), control1: CGPoint(x: 4, y: 12.5), control2: CGPoint(x: 20, y: 12.5)); p.addLine(to: CGPoint(x: 20, y: 21)); p.closeSubpath()
                case .account:
                    p.addEllipse(in: CGRect(x: 2, y: 2, width: 20, height: 20))
                    p.addEllipse(in: CGRect(x: 8.5, y: 5, width: 7, height: 7))
                    p.move(to: CGPoint(x: 5, y: 19)); p.addCurve(to: CGPoint(x: 19, y: 19), control1: CGPoint(x: 5, y: 12.5), control2: CGPoint(x: 19, y: 12.5))
                }
            }.strokedPath(StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
                .applying(CGAffineTransform(scaleX: scale, y: scale))
        }
    }
}
