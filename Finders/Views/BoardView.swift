import SwiftUI
import Combine

// HomeScreen.kt + FoundBoardScreen.kt / LostBoardScreen.kt.
struct BoardView: View {
    @EnvironmentObject private var session: AppSession
    let type: ItemType
    let onProfile: () -> Void
    @State private var posts: [FinderItem] = []
    @State private var selectedBuilding: String?
    /// Lost board only: nil shows every category.
    @State private var selectedCategory: String?
    @State private var loading = false
    @State private var error: String?
    @State private var generation = UUID()
    @State private var showsSearch = false
    @State private var showsCompose = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if type == .found {
                        VStack(alignment: .leading, spacing: 0) {
                            // The map sits in its own card so the list below reads as a separate section.
                            CampusMapView(selectedBuilding: $selectedBuilding).frame(height: 330)
                                .clipShape(RoundedRectangle(cornerRadius: 18))
                                .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.black.opacity(0.08), lineWidth: 1))
                                .shadow(color: .black.opacity(0.07), radius: 8, y: 3)
                                .padding(.horizontal, 16)
                            sectionHeader(title: selectedBuilding.map { "\($0) 습득물" } ?? "전체 습득물") {
                                if selectedBuilding != nil {
                                    Button("전체보기") { selectedBuilding = nil }.finderFont(13, .semibold).foregroundStyle(FinderTheme.green)
                                        .padding(.horizontal, 12).padding(.vertical, 6).background(FinderTheme.mint, in: Capsule())
                                }
                            }.padding(.top, 22)
                        }
                    } else {
                        // Same heading and rule as the found board, with the category filter on the right.
                        sectionHeader(title: "전체 분실물") { categoryFilter }
                    }
                    if loading { ProgressView().frame(maxWidth: .infinity).padding(10) }
                    if let error { ErrorNotice(message: error, retry: { Task { await load() } }).padding(.horizontal, 20) }
                    if !loading, error == nil, visiblePosts.isEmpty {
                        FinderEmptyState(symbol: "", title: "", message: emptyMessage)
                    }
                    ForEach(visiblePosts, id: \.stableID) { item in
                        NavigationLink { ItemDetailView(initialItem: item) } label: { ItemCard(item: item, showStatus: false) }
                            .buttonStyle(.plain).padding(.horizontal, 20)
                    }
                }.padding(.vertical, 20).padding(.bottom, 58)
            }.finderRefreshable { await load() }
                .overlay(alignment: .bottomTrailing) {
                    Button { showsCompose = true } label: {
                        Image(systemName: "plus").font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.white).frame(width: 58, height: 58)
                            .background(FinderTheme.green, in: Circle())
                            .shadow(color: FinderTheme.green.opacity(0.35), radius: 8, y: 4)
                    }.accessibilityLabel("게시글 작성").padding(16)
                }
        }
        .background(FinderTheme.canvas)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: "\(type.rawValue)-\(selectedBuilding ?? "")") { await load() }
        // After a block the server hides that author's posts; reload instead of showing stale cards.
        .onReceive(NotificationCenter.default.publisher(for: .findersModerationChanged)) { _ in Task { await load() } }
        .navigationDestination(isPresented: $showsSearch) { SearchView() }
        .navigationDestination(isPresented: $showsCompose) { ComposeView(type: type) }
    }
    /// Shown instead of a blank area when the list is empty, naming the filter that emptied it.
    private var emptyMessage: String {
        switch type {
        case .lost: return selectedCategory.map { "\($0) 분류의 분실물이 없습니다." } ?? "분실물 게시글이 없습니다."
        case .found: return selectedBuilding.map { "\($0)에 등록된 습득물 게시글이 없습니다." } ?? "습득물 게시글이 없습니다."
        }
    }
    /// Posts after the category filter. Kinds are free text on the server, so they are matched
    /// through `ItemCategory.canonical`.
    private var visiblePosts: [FinderItem] {
        guard type == .lost, let selectedCategory else { return posts }
        return posts.filter { ItemCategory.matches(kind: $0.kind, category: selectedCategory) }
    }
    private var categoryFilter: some View {
        Menu {
            Picker("분류", selection: $selectedCategory) {
                Text("전체").tag(String?.none)
                ForEach(ItemCategory.all, id: \.self) { Text($0).tag(String?.some($0)) }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal.decrease").font(.system(size: 13, weight: .semibold))
                Text(selectedCategory ?? "필터").finderFont(13, .semibold)
            }
            .foregroundStyle(selectedCategory == nil ? FinderTheme.green : .white)
            .padding(.horizontal, 12).frame(height: 30)
            .background(selectedCategory == nil ? FinderTheme.mint : FinderTheme.green, in: Capsule())
            .contentShape(Capsule())
        }.accessibilityLabel("분류 필터").accessibilityValue(selectedCategory ?? "전체")
    }
    /// Heading row with a hairline below it. The boards list open posts only (`load` drops returned
    /// ones), which is also why their cards carry no 미해결 badge.
    private func sectionHeader<Trailing: View>(title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "mappin.and.ellipse").font(.system(size: 14, weight: .semibold)).foregroundStyle(FinderTheme.green)
                Text(title).finderFont(16, .bold).foregroundStyle(FinderTheme.ink)
                Spacer(minLength: 8)
                trailing()
            }.frame(minHeight: 30)
            Rectangle().fill(Color.black.opacity(0.08)).frame(height: 1).padding(.top, 2)
        }.padding(.horizontal, 20).padding(.bottom, 2)
    }
    private var topBar: some View {
        // 마이페이지 button on the left, the board name centred on the bar, inbox bell and search on
        // the right.
        ZStack {
            FinderTopBarTitle(title: type == .found ? "습득물 게시판" : "분실물 게시판")
            HStack(spacing: 0) {
                FinderIconButton(systemName: "person.crop.circle", label: "마이페이지", size: 24, weight: .regular,
                                 tint: .white, action: onProfile)
                Spacer(minLength: 0)
                InboxBellLink()
                FinderIconButton(systemName: "magnifyingglass", label: "검색", size: 20, weight: .semibold,
                                 tint: .white) { showsSearch = true }
            }
        }.padding(.horizontal, 12).frame(height: 56).background(FinderTheme.green)
    }
    @MainActor private func load() async {
        let current = UUID(); generation = current; loading = true; error = nil
        defer { if current == generation { loading = false } }
        do {
            let items = try await session.client.items(type: type, buildingName: type == .found ? selectedBuilding : nil)
            try Task.checkCancellation()
            if current == generation { posts = items.filter { !$0.isReturned } }
        } catch { if !Task.isCancelled && current == generation { self.error = error.localizedDescription } }
    }
}

// SearchScreen.kt: search is separate, across both boards, without category chips.
struct SearchView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var keyword = ""
    @State private var posts: [FinderItem] = []
    @State private var error: String?
    @FocusState private var focused: Bool
    private var filtered: [FinderItem] {
        guard !keyword.trimmed.isEmpty else { return [] }
        return posts.filter { "\($0.title) \($0.kind) \($0.type.noun) \($0.content) \($0.locationLabel)".localizedCaseInsensitiveContains(keyword.trimmed) }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                FinderIconButton(systemName: "chevron.left", label: "뒤로가기", size: 19, weight: .semibold) { dismiss() }
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold)).foregroundStyle(FinderTheme.textGray)
                    TextField("물건 이름, 장소, 종류 검색", text: $keyword).finderFont(15)
                        .focused($focused).submitLabel(.search).onSubmit { focused = false }
                    if !keyword.isEmpty {
                        Button { keyword = "" } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 17)).foregroundStyle(Color(hex: 0xBDBDBD))
                                .frame(width: 32, height: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("검색어 지우기")
                    }
                }.padding(.leading, 14).padding(.trailing, 6).frame(height: 46)
                    .background(FinderTheme.canvas, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(focused ? FinderTheme.green.opacity(0.6) : .clear, lineWidth: 1.5))
                    .padding(.trailing, 12)
            }.padding(.leading, 8).padding(.vertical, 8).background(.white)
                .overlay(alignment: .bottom) { Rectangle().fill(Color.black.opacity(0.06)).frame(height: 0.5) }
            if let error { ErrorNotice(message: error, retry: { Task { await load() } }).padding(16) }
            if keyword.trimmed.isEmpty || filtered.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: keyword.trimmed.isEmpty ? "magnifyingglass" : "tray")
                        .font(.system(size: 44, weight: .light)).foregroundStyle(Color(hex: 0xC9CFC9))
                    Text(keyword.trimmed.isEmpty ? "찾는 물건이나 장소를 검색해보세요" : "검색 결과가 없습니다")
                        .finderFont(15, .medium).foregroundStyle(Color(hex: 0x6F6F6F))
                    if keyword.trimmed.isEmpty {
                        Text("제목, 종류, 건물 이름으로 분실물과 습득물을 함께 찾습니다.").finderFont(13).foregroundStyle(FinderTheme.textGray)
                            .multilineTextAlignment(.center)
                    }
                }.padding(.horizontal, 40).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(filtered, id: \.stableID) { item in
                            NavigationLink { ItemDetailView(initialItem: item) } label: { ItemCard(item: item, showStatus: false) }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal, 16).padding(.vertical, 18)
                }
            }
        }.background(FinderTheme.canvas).toolbar(.hidden, for: .navigationBar).task { await load() }
    }
    @MainActor private func load() async {
        error = nil
        do {
            async let found = session.client.items(type: .found)
            async let lost = session.client.items(type: .lost)
            posts = try await found + lost
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
}
