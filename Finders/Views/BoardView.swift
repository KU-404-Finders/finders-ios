import SwiftUI

// HomeScreen.kt + FoundBoardScreen.kt / LostBoardScreen.kt.
struct BoardView: View {
    @EnvironmentObject private var session: AppSession
    let type: ItemType
    let onProfile: () -> Void
    @State private var posts: [FinderItem] = []
    @State private var selectedBuilding: String?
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
                        VStack(alignment: .leading, spacing: 8) {
                            CampusMapView(selectedBuilding: $selectedBuilding).frame(height: 330)
                            if let selectedBuilding {
                                HStack {
                                    Text("📍 \(selectedBuilding) 게시물만 보는 중").finderFont(13, .bold).foregroundStyle(FinderTheme.green)
                                    Spacer(minLength: 0)
                                    Button("전체보기") { self.selectedBuilding = nil }.finderFont(13)
                                }.padding(.horizontal, 20)
                            } else {
                                Text("📍 전체 구역 게시물").finderFont(13).foregroundStyle(.gray).padding(.horizontal, 20)
                            }
                        }
                    } else {
                        Text("전체 분실물 게시물").finderFont(13).foregroundStyle(.gray)
                            .padding(.horizontal, 20).padding(.vertical, 4)
                    }
                    if loading { ProgressView().frame(maxWidth: .infinity).padding(10) }
                    if let error { ErrorNotice(message: error, retry: { Task { await load() } }).padding(.horizontal, 20) }
                    ForEach(posts, id: \.stableID) { item in
                        NavigationLink { ItemDetailView(initialItem: item) } label: { ItemCard(item: item) }
                            .buttonStyle(.plain).padding(.horizontal, 20)
                    }
                }.padding(.vertical, 20).padding(.bottom, 58)
            }.refreshable { await load() }
                .overlay(alignment: .bottomTrailing) {
                    Button { showsCompose = true } label: {
                        Image(systemName: "plus").font(.system(size: 24))
                            .foregroundStyle(.white).frame(width: 56, height: 56)
                            .background(FinderTheme.green, in: RoundedRectangle(cornerRadius: 16))
                            .shadow(color: .black.opacity(0.15), radius: 3, y: 2)
                    }.accessibilityLabel("게시글 작성").padding(16)
                }
        }
        .background(FinderTheme.canvas)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: "\(type.rawValue)-\(selectedBuilding ?? "")") { await load() }
        .navigationDestination(isPresented: $showsSearch) { SearchView() }
        .navigationDestination(isPresented: $showsCompose) { ComposeView(type: type) }
    }
    private var topBar: some View {
        HStack(spacing: 0) {
            Button(action: onProfile) {
                AndroidIcon(kind: .account).frame(width: 34, height: 34).frame(width: 44, height: 44)
            }.accessibilityLabel("마이페이지").foregroundStyle(.white.opacity(0.9))
            Text(type == .found ? "습득물 캠퍼스맵" : "분실물 게시판")
                .finderFont(18, .bold).foregroundStyle(.white).frame(maxWidth: .infinity)
            Button { showsSearch = true } label: {
                Text("⌕").finderFont(36).foregroundStyle(.white.opacity(0.85)).frame(width: 44, height: 44)
            }.accessibilityLabel("검색")
        }.padding(.horizontal, 18).frame(height: 56).background(FinderTheme.green)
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
            HStack(spacing: 10) {
                Button { dismiss() } label: { Text("‹").finderFont(36, .light).foregroundStyle(.black) }.accessibilityLabel("뒤로가기")
                TextField("물건 이름, 장소, 태그 검색", text: $keyword).finderFont(12)
                    .focused($focused).submitLabel(.search).onSubmit { focused = false }
                    .padding(.horizontal, 16).frame(height: 56).background(FinderTheme.canvas, in: RoundedRectangle(cornerRadius: 6))
                Text("⌕").finderFont(34).foregroundStyle(Color(hex: 0x8F8F8F)).padding(.leading, 2)
            }.padding(.horizontal, 16).padding(.vertical, 10).background(.white)
            if let error { ErrorNotice(message: error, retry: { Task { await load() } }).padding(16) }
            if keyword.trimmed.isEmpty || filtered.isEmpty {
                VStack(spacing: 14) {
                    if keyword.trimmed.isEmpty { Text("⌕").finderFont(70).foregroundStyle(Color(hex: 0xE0E0E0)) }
                    Text(keyword.trimmed.isEmpty ? "검색어를 입력해보세요" : "검색 결과가 없습니다.").finderFont(15, .medium)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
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
