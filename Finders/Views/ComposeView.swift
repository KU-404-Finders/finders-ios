import SwiftUI
import PhotosUI
import ImageIO

// Visible copy/layout: Android PostWriteScreen.kt and LocationPickerScreen.kt.
@MainActor
struct ComposeView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    let type: ItemType
    let editingItem: FinderItem?
    @State private var selectedType: ItemType
    @State private var draft: ItemDraft
    @State private var photo: PhotosPickerItem?
    @State private var imageData: Data?
    @State private var loadingPhoto = false
    @State private var saving = false
    @State private var error: String?
    @State private var showLocations = false
    @State private var lostIndoor: [IndoorSpot]
    @State private var lostOutdoor: [OutdoorPoint]
    @State private var foundIndoor: IndoorSpot?
    @State private var foundOutdoor: OutdoorPoint?
    @State private var photoGeneration = UUID()

    init(type: ItemType, editingItem: FinderItem? = nil) {
        self.type = type; self.editingItem = editingItem
        var draft = editingItem.map(ItemDraft.init(item:)) ?? ItemDraft()
        if editingItem == nil { draft.kind = "" }
        _selectedType = State(initialValue: type)
        _draft = State(initialValue: draft)
        _lostIndoor = State(initialValue: type == .lost ? draft.indoorSpots : [])
        _lostOutdoor = State(initialValue: type == .lost ? draft.outdoorPoints : [])
        let indoor = editingItem.flatMap { item -> IndoorSpot? in
            guard type == .found, let name = item.buildingName, let floor = item.floor else { return nil }
            return IndoorSpot(buildingName: name, floor: floor)
        }
        let outdoor = editingItem.flatMap { item -> OutdoorPoint? in
            guard type == .found, let lat = item.latitude, let lon = item.longitude else { return nil }
            return OutdoorPoint(latitude: lat, longitude: lon)
        }
        _foundIndoor = State(initialValue: indoor); _foundOutdoor = State(initialValue: outdoor)
    }
    private var canSubmit: Bool {
        let location = selectedType == .lost ? !lostIndoor.isEmpty || !lostOutdoor.isEmpty : foundIndoor != nil || foundOutdoor != nil
        let image = selectedType != .found || imageData != nil || editingItem?.imageUrl != nil
        return !draft.title.trimmed.isEmpty && !draft.kind.isEmpty && !draft.content.trimmed.isEmpty && location && image && !saving && !loadingPhoto && !session.isDemo
    }
    private var locationSummary: String {
        if selectedType == .lost {
            if lostOutdoor.isEmpty && lostIndoor.isEmpty { return "분실 위치 추가" }
            if !lostOutdoor.isEmpty && !lostIndoor.isEmpty { return "외부 \(lostOutdoor.count)개 · 내부 \(lostIndoor.count)개" }
            if !lostOutdoor.isEmpty { return "외부 경로 \(lostOutdoor.count)개" }
            return "내부 위치 \(lostIndoor.count)개"
        }
        if foundOutdoor != nil { return "습득 위치: 외부 핀 1개" }
        if let foundIndoor { return "습득 위치: \(postLocationText(foundIndoor))" }
        return "습득 위치 추가"
    }
    var body: some View {
        VStack(spacing: 0) {
            PostEditorHeader(title: editingItem == nil ? "새 글 쓰기" : "게시글 수정", onBack: { dismiss() })
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    PostEditorSegments(left: "분실물 등록", right: "습득물 등록", selectedLeft: selectedType == .lost,
                        onLeft: { if editingItem == nil { selectedType = .lost } },
                        onRight: { if editingItem == nil { selectedType = .found } })
                    Spacer().frame(height: 34)
                    sectionLabel("사진 등록")
                    photoBox
                    Spacer().frame(height: 20)
                    sectionLabel("제목")
                    TextField("", text: $draft.title).finderFont(16).padding(.horizontal, 16).frame(height: 52)
                        .background(PostEditorColor.field, in: RoundedRectangle(cornerRadius: 9)).accessibilityLabel("제목")
                    Spacer().frame(height: 20)
                    sectionLabel("분류")
                    Menu {
                        ForEach(ItemCategory.all, id: \.self) { category in Button(category) { draft.kind = category; error = nil } }
                    } label: {
                        HStack {
                            Text(draft.kind.isEmpty ? "선택" : draft.kind).finderFont(13)
                                .foregroundStyle(draft.kind.isEmpty ? Color(white: 89 / 255) : .black)
                            Spacer()
                            Text("▼").finderFont(20).foregroundStyle(Color(white: 142 / 255))
                        }.padding(.horizontal, 18).frame(height: 52)
                            .background(PostEditorColor.field, in: RoundedRectangle(cornerRadius: 9))
                    }
                    Spacer().frame(height: 12)
                    sectionLabel("위치")
                    Button { showLocations = true } label: {
                        HStack {
                            Text(locationSummary).finderFont(13).foregroundStyle(Color(white: 119 / 255))
                            Spacer()
                            Text("+").finderFont(32, .bold).foregroundStyle(Color(white: 140 / 255))
                        }.padding(.horizontal, 18).frame(height: 52)
                            .background(PostEditorColor.field, in: RoundedRectangle(cornerRadius: 9))
                    }.buttonStyle(.plain)
                    Spacer().frame(height: 20)
                    sectionLabel("상세 내용")
                    ZStack(alignment: .topLeading) {
                        if draft.content.isEmpty {
                            Text("ex )\n검은색 지갑을 공학관에서 잃어버렸습니다.\n바깥에 물결무늬가 있고, 오리 캐릭터가 달려있습니다.")
                                .finderFont(13).foregroundStyle(PostEditorColor.hint)
                                .padding(.horizontal, 16).padding(.top, 17).allowsHitTesting(false)
                        }
                        TextEditor(text: $draft.content).finderFont(16).scrollContentBackground(.hidden)
                            .padding(.horizontal, 11).padding(.vertical, 9).accessibilityLabel("상세 내용")
                    }.frame(height: 184).background(PostEditorColor.field, in: RoundedRectangle(cornerRadius: 9))
                    Spacer().frame(height: 20)
                    if let error { Text(error).finderFont(12, .semibold).foregroundStyle(PostEditorColor.error).padding(.bottom, 10) }
                    Button { Task { await save() } } label: {
                        Text(saving ? (editingItem == nil ? "등록 중..." : "수정 중...") : (editingItem == nil ? "등록하기" : "수정하기"))
                            .finderFont(15, .bold).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 45)
                            .background(canSubmit ? PostEditorColor.green : Color(white: 216 / 255), in: RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain).disabled(!canSubmit)
                    Spacer().frame(height: 24)
                }.padding(.horizontal, 20).padding(.vertical, 26)
            }.scrollDismissesKeyboard(.interactively)
        }.background(.white).toolbar(.hidden, for: .navigationBar).toolbar(.hidden, for: .tabBar)
            .interactiveDismissDisabled(saving)
            .fullScreenCover(isPresented: $showLocations) {
                PostLocationPicker(type: selectedType,
                    indoor: selectedType == .lost ? lostIndoor : foundIndoor.map { [$0] } ?? [],
                    outdoor: selectedType == .lost ? lostOutdoor : foundOutdoor.map { [$0] } ?? []) { indoor, outdoor in
                    if selectedType == .lost { lostIndoor = indoor; lostOutdoor = outdoor }
                    else { foundIndoor = indoor.first; foundOutdoor = outdoor.first }
                }
            }
            .task(id: photo) { await loadPhoto() }
            .onChange(of: draft.title) { _, _ in error = nil }
            .onChange(of: draft.content) { _, _ in error = nil }
    }
    private func sectionLabel(_ value: String) -> some View {
        Text(value).finderFont(14, .bold).foregroundStyle(.black).padding(.bottom, 10)
    }
    private var photoBox: some View {
        // PhotosPicker's label is nonisolated on the current SDK. Resolve observable
        // actor state here, then let the label capture an immutable view value.
        let preview = PostPhotoPreview(imageData: imageData,
            imageURL: session.client.imageURL(editingItem?.imageUrl), loading: loadingPhoto)
        return PhotosPicker(selection: $photo, matching: .images, photoLibrary: .shared()) { preview }
            .buttonStyle(.plain).disabled(saving)
    }
    @MainActor private func loadPhoto() async {
        let generation = UUID(); photoGeneration = generation
        guard let photo else { loadingPhoto = false; return }
        loadingPhoto = true
        defer { if generation == photoGeneration { loadingPhoto = false } }
        do {
            guard let data = try await photo.loadTransferable(type: Data.self),
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1800
                  ] as CFDictionary),
                  let jpeg = UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.85) else {
                throw APIError.validation("이미지를 읽을 수 없습니다.")
            }
            try Task.checkCancellation()
            if generation == photoGeneration { imageData = jpeg; error = nil }
        } catch { if !Task.isCancelled && generation == photoGeneration { self.error = error.localizedDescription } }
    }
    @MainActor private func save() async {
        guard canSubmit else { return }
        saving = true; error = nil
        defer { saving = false }
        var request = draft
        request.indoorSpots = lostIndoor; request.outdoorPoints = lostOutdoor
        if selectedType == .found {
            if let foundIndoor {
                request.locationType = .indoor; request.buildingName = foundIndoor.buildingName; request.floor = foundIndoor.floor
            } else if let foundOutdoor {
                request.locationType = .outdoor; request.latitude = foundOutdoor.latitude; request.longitude = foundOutdoor.longitude
            }
        }
        do {
            _ = try await session.client.saveItem(type: selectedType, draft: request, imageData: imageData, editingID: editingItem?.id)
            try? await session.refreshProfile()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

private struct PostPhotoPreview: View {
    let imageData: Data?
    let imageURL: URL?
    let loading: Bool
    var body: some View {
        ZStack {
            PostEditorColor.field
            if let imageData, let image = UIImage(data: imageData) {
                Image(uiImage: image).resizable().scaledToFit().accessibilityLabel("선택한 사진")
            } else if let imageURL {
                AsyncImage(url: imageURL) { phase in
                    if let image = phase.image { image.resizable().scaledToFit() }
                    else { placeholder }
                }
            } else { placeholder }
            if loading { ProgressView().tint(PostEditorColor.green) }
        }.frame(height: 184).clipShape(RoundedRectangle(cornerRadius: 20))
    }
    private var placeholder: some View {
        VStack(spacing: 18) {
            Text("+").finderFont(42, .bold).foregroundStyle(Color(white: 138 / 255))
            Text("사진을 등록해주세요").finderFont(13).foregroundStyle(PostEditorColor.hint)
        }
    }
}

private struct PostLocationPicker: View {
    @Environment(\.dismiss) private var dismiss
    let type: ItemType
    let onSubmit: ([IndoorSpot], [OutdoorPoint]) -> Void
    @State private var indoor: [IndoorSpot]
    @State private var outdoor: [OutdoorPoint]
    @State private var isOutdoor = true
    @State private var pendingBuilding: String?
    @State private var selectedFloor = 1

    init(type: ItemType, indoor: [IndoorSpot], outdoor: [OutdoorPoint], onSubmit: @escaping ([IndoorSpot], [OutdoorPoint]) -> Void) {
        self.type = type; self.onSubmit = onSubmit
        _indoor = State(initialValue: indoor); _outdoor = State(initialValue: outdoor)
    }
    private var pins: [CampusPin] {
        outdoor.enumerated().map { CampusPin(id: String($0.offset + 1), latitude: $0.element.latitude, longitude: $0.element.longitude) }
    }
    private var buildingSelection: Binding<String?> {
        Binding(get: { pendingBuilding }, set: { name in
            guard let name, let building = CampusStore.shared.building(named: name) else { return }
            if name == "일감호" { addIndoor(name: name, floor: 1) }
            else { selectedFloor = building.floors.first ?? 1; pendingBuilding = name }
        })
    }
    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                PostEditorHeader(title: type == .lost ? "분실 위치 추가" : "습득 위치 추가", onBack: { dismiss() })
                VStack(spacing: 0) {
                    PostEditorSegments(left: "외부", right: "내부", selectedLeft: isOutdoor,
                        onLeft: { isOutdoor = true }, onRight: { isOutdoor = false })
                        .padding(.top, 12).padding(.bottom, 18)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if isOutdoor {
                                CampusMapView(selectedBuilding: .constant(nil), pins: pins, connectPins: type == .lost, onPointSelected: addPoint)
                                    .frame(height: 430)
                                HStack(spacing: 10) {
                                    Button { outdoor = [] } label: {
                                        HStack(spacing: 2) {
                                            Text("🗑").finderFont(12)
                                            Text(type == .lost ? "전체 취소" : "선택 취소").finderFont(11, .bold)
                                        }.foregroundStyle(Color(red: 1, green: 59 / 255, blue: 59 / 255))
                                            .padding(.horizontal, 8).padding(.vertical, 6)
                                            .background(Color(red: 1, green: 240 / 255, blue: 240 / 255), in: RoundedRectangle(cornerRadius: 8))
                                    }.buttonStyle(.plain)
                                    Text(type == .lost ? "외부 핀 \(outdoor.count)/10 · 경로개수: \(outdoor.isEmpty ? 0 : 1)개" : "외부 핀 \(outdoor.count)/1")
                                        .finderFont(12).foregroundStyle(Color(white: 119 / 255))
                                }.padding(.top, 14)
                            } else {
                                CampusMapView(selectedBuilding: buildingSelection, highlightedBuildings: Set(indoor.map(\.buildingName)), buildingTapToleranceMeters: 4).frame(height: 430)
                                Text("건물 내부 위치 \(indoor.count)/\(type == .lost ? 3 : 1)")
                                    .finderFont(12).foregroundStyle(Color(white: 119 / 255)).padding(.top, 14).padding(.bottom, 10)
                                ForEach(Array(indoor.enumerated()), id: \.offset) { index, place in
                                    HStack {
                                        Text(postLocationText(place)).finderFont(14).foregroundStyle(Color(white: 68 / 255))
                                        Spacer()
                                        Button { indoor.remove(at: index) } label: {
                                            Text("X").finderFont(22).foregroundStyle(Color(white: 85 / 255))
                                        }.buttonStyle(.plain)
                                    }.padding(.horizontal, 18).frame(height: 52)
                                        .background(PostEditorColor.field, in: RoundedRectangle(cornerRadius: 9)).padding(.bottom, 10)
                                }
                            }
                        }
                    }
                    Button { onSubmit(indoor, outdoor); dismiss() } label: {
                        Text("등록하기").finderFont(15, .bold).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 45)
                            .background(PostEditorColor.green, in: RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain).padding(.top, 12).padding(.bottom, 12)
                }.padding(.horizontal, 20)
            }.allowsHitTesting(pendingBuilding == nil)
            if let name = pendingBuilding {
                Color.black.opacity(0.32).ignoresSafeArea().onTapGesture { pendingBuilding = nil }
                floorDialog(name: name)
            }
        }.background(.white)
    }
    private func floorDialog(name: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).finderFont(22, .bold).foregroundStyle(.black).padding(.bottom, 16)
            Text("몇 층인지 선택해주세요.").finderFont(14).foregroundStyle(.black).padding(.bottom, 16)
            Menu {
                ForEach(CampusStore.shared.building(named: name)?.floors ?? [1], id: \.self) { floor in
                    Button(postFloorText(floor)) { selectedFloor = floor }
                }
            } label: {
                HStack {
                    Text(postFloorText(selectedFloor)).finderFont(15).foregroundStyle(.black)
                    Spacer()
                    Text("▼").finderFont(16).foregroundStyle(Color(white: 119 / 255))
                }.padding(.horizontal, 16).frame(height: 52)
                    .background(PostEditorColor.field, in: RoundedRectangle(cornerRadius: 9))
            }
            HStack(spacing: 12) {
                Button { pendingBuilding = nil } label: {
                    Text("취소").finderFont(14, .bold).foregroundStyle(Color(white: 85 / 255)).frame(maxWidth: .infinity).frame(height: 50)
                        .background(PostEditorColor.field, in: RoundedRectangle(cornerRadius: 10))
                }
                Button { addIndoor(name: name, floor: selectedFloor); pendingBuilding = nil } label: {
                    Text("확인").finderFont(14, .bold).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 50)
                        .background(PostEditorColor.midGreen, in: RoundedRectangle(cornerRadius: 10))
                }
            }.buttonStyle(.plain).padding(.top, 24)
        }.padding(24).frame(maxWidth: 340).background(.white, in: RoundedRectangle(cornerRadius: 18)).padding(.horizontal, 24)
            .accessibilityAddTraits(.isModal)
    }
    private func addIndoor(name: String, floor: Int) {
        let place = IndoorSpot(buildingName: name, floor: floor)
        if type == .lost {
            if indoor.count < 3 && !indoor.contains(where: { $0.buildingName == name && $0.floor == floor }) { indoor.append(place) }
        } else { indoor = [place]; outdoor = [] }
    }
    private func addPoint(_ point: CampusCoordinate) {
        let pin = OutdoorPoint(latitude: point.latitude, longitude: point.longitude)
        if type == .lost { if outdoor.count < 10 { outdoor.append(pin) } }
        else { outdoor = [pin]; indoor = [] }
    }
}

private struct PostEditorHeader: View {
    let title: String
    let onBack: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Button(action: onBack) {
                Image("img_left_arrow").resizable().scaledToFit().frame(width: 24, height: 24)
            }.buttonStyle(.plain).accessibilityLabel("뒤로가기")
            Text(title).finderFont(22, .bold).foregroundStyle(Color(white: 30 / 255))
            Spacer()
        }.padding(.horizontal, 10).frame(height: 56).background(PostEditorColor.field)
    }
}
private struct PostEditorSegments: View {
    let left: String
    let right: String
    let selectedLeft: Bool
    let onLeft: () -> Void
    let onRight: () -> Void
    var body: some View {
        HStack(spacing: 0) {
            segment(left, selected: selectedLeft, action: onLeft)
            segment(right, selected: !selectedLeft, action: onRight)
        }.background(PostEditorColor.field, in: RoundedRectangle(cornerRadius: 9))
    }
    private func segment(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).finderFont(16, selected ? .bold : .medium).foregroundStyle(selected ? .white : Color(white: 140 / 255))
                .frame(maxWidth: .infinity).frame(height: 50)
                .background(selected ? PostEditorColor.midGreen : PostEditorColor.field, in: RoundedRectangle(cornerRadius: 9))
        }.buttonStyle(.plain)
    }
}
private enum PostEditorColor {
    static let green = Color(red: 27 / 255, green: 100 / 255, blue: 37 / 255)
    static let midGreen = Color(red: 53 / 255, green: 109 / 255, blue: 60 / 255)
    static let field = Color(white: 244 / 255)
    static let hint = Color(white: 154 / 255)
    static let error = Color(red: 211 / 255, green: 47 / 255, blue: 47 / 255)
}
private func postFloorText(_ floor: Int) -> String { floor < 0 ? "B\(-floor)층" : "\(floor)층" }
private func postLocationText(_ spot: IndoorSpot) -> String {
    spot.buildingName == "일감호" ? spot.buildingName : "\(spot.buildingName) \(postFloorText(spot.floor))"
}
