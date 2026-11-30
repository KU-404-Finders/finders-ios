import CoreLocation
import SwiftUI
import UserNotifications

/// 마이페이지 → 분실물 예방 알림. Same plain-text settings rows as `NotificationSettingsView`; every
/// change is stored on the device at once (no save button).
struct LeaveReminderSettingsView: View {
    @ObservedObject private var monitor = LeaveReminderMonitor.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var newItem = ""
    @State private var notificationsDenied = false
    @State private var attribution: (mark: URL, legal: URL)?
    @State private var sendingPreview = false
    @State private var weatherNote: String?
    @FocusState private var addingItem: Bool

    private var settings: LeaveReminderSettings { monitor.settings }

    var body: some View {
        VStack(spacing: 0) {
            FinderNavBar(title: "분실물 예방 알림")
            List {
                Section {
                    Toggle(isOn: bind(\.enabled)) { title("예방 알림 사용") }
                } footer: {
                    footer("수업을 듣는 건물들을 지정하면, 그 건물에서 떠날 때 소지품을 챙겼는지 물어보는 알림을 전송합니다.")
                }
                if settings.enabled {
                    permissionSections
                    Section {
                        NavigationLink { LeaveReminderBuildingPicker() } label: {
                            HStack {
                                title("알림 건물")
                                Spacer(minLength: 8)
                                Text(buildingSummary).finderFont(15).foregroundStyle(SettingsStyle.secondary).lineLimit(1)
                            }
                        }
                        Picker(selection: bind(\.dwellMinutes)) {
                            ForEach(LeaveReminderSettings.dwellChoices, id: \.self) { Text(LeaveReminderSettings.dwellLabel($0)).tag($0) }
                        } label: { title("방문 판단 기준") }
                    }
                    Section {
                        ForEach(settings.items) { item in
                            Picker(selection: condition(of: item)) {
                                ForEach(LeaveReminderCondition.allCases) { Text($0.label).tag($0) }
                            } label: { title(item.name) }
                        }.onDelete(perform: deleteItems)
                        HStack {
                            TextField("물건 이름", text: $newItem).finderFont(16).focused($addingItem)
                                .submitLabel(.done).onSubmit(addItem)
                            Button("추가", action: addItem).finderFont(15).buttonStyle(.borderless)
                                .disabled(settings.acceptedItemName(newItem) == nil)
                        }
                    } footer: {
                        footer("'비 올 때 받기'는 건물에 들어갈 때나 나올 때 비가 오고 있는 경우를 의미합니다. 항목을 왼쪽으로 밀면 삭제됩니다.")
                    }
                    Section {
                        preview
                        Button { sendPreview() } label: {
                            HStack {
                                Text("테스트 알림 보내기").finderFont(16).foregroundStyle(FinderTheme.green)
                                Spacer()
                                if sendingPreview { ProgressView() }
                            }
                        }.disabled(sendingPreview || notificationsDenied)
                        if let weatherNote {
                            Text(weatherNote).finderFont(13).foregroundStyle(SettingsStyle.secondary)
                        }
                    } footer: { weatherCredit }
                }
            }.listStyle(.insetGrouped).scrollContentBackground(.hidden).contentMargins(.top, 16, for: .scrollContent)
                .tint(FinderTheme.green).scrollDismissesKeyboard(.interactively)
        }
        .background(SettingsStyle.canvas).foregroundStyle(FinderTheme.ink)
        .toolbar(.hidden, for: .navigationBar).navigationBarBackButtonHidden()
        .task(id: scenePhase) { await refreshNotificationStatus() }
        .task { attribution = await LeaveReminderWeather.attribution() }
    }

    // MARK: Permissions

    @ViewBuilder private var permissionSections: some View {
        switch monitor.authorization {
        case .denied, .restricted:
            settingsLink("위치 접근 허용", note: "iPhone 설정에서 찾을건대의 위치 접근이 꺼져 있어 건물을 떠나는 것을 알 수 없습니다.")
        case .authorizedWhenInUse:
            settingsLink("위치 접근을 ‘항상’으로 변경", note: "지금은 앱을 사용하는 동안에만 감지합니다. 앱을 닫아 두어도 알림을 받으려면 위치 접근을 ‘항상’으로 바꿔 주세요.")
        default: EmptyView()
        }
        if monitor.monitoringFailed {
            Section {
                Text("이 기기에서 건물 감지를 시작하지 못했습니다. 잠시 뒤 알림을 껐다 켜 보세요.")
                    .finderFont(14).foregroundStyle(FinderTheme.orange).lineSpacing(2)
            }
        }
        if notificationsDenied {
            settingsLink("iPhone 알림 켜기", note: "iPhone 설정에서 찾을건대 알림이 꺼져 있어 예방 알림이 표시되지 않습니다.",
                         url: UIApplication.openNotificationSettingsURLString)
        }
    }

    private func settingsLink(_ text: String, note: String, url: String = UIApplication.openSettingsURLString) -> some View {
        Section {
            Button {
                if let url = URL(string: url) { UIApplication.shared.open(url) }
            } label: {
                HStack {
                    title(text)
                    Spacer()
                    Text("설정 열기").finderFont(15).foregroundStyle(FinderTheme.green)
                }
            }
        } footer: { footer(note) }
    }

    // MARK: Preview and weather credit

    /// What the reminder would say after entering in the rain, with the current items.
    private var preview: some View {
        let name = CampusStore.shared.buildings.first { settings.buildingIDs.contains($0.id) }?.name
        let message = LeaveReminderMessage.make(building: name, items: settings.items, rain: LeaveReminderRain(atEntry: true))
        return VStack(alignment: .leading, spacing: 4) {
            Text(message.title).finderFont(15, .semibold).foregroundStyle(FinderTheme.ink)
            if let subtitle = message.subtitle { Text(subtitle).finderFont(13).foregroundStyle(SettingsStyle.secondary) }
            Text(message.body).finderFont(14).foregroundStyle(FinderTheme.ink).lineSpacing(2)
        }.padding(.vertical, 4).accessibilityElement(children: .combine)
    }

    private var weatherCredit: some View {
        HStack(spacing: 6) {
            if let attribution {
                AsyncImage(url: attribution.mark) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
                    .frame(height: 12).accessibilityLabel("Apple Weather")
            } else {
                Text("날씨 정보: \u{F8FF} Weather").finderFont(12).foregroundStyle(SettingsStyle.secondary)
            }
            Link("데이터 출처", destination: attribution?.legal ?? LeaveReminderWeather.fallbackLegalURL).finderFont(12)
        }
    }

    // MARK: Editing

    private func bind<T>(_ path: WritableKeyPath<LeaveReminderSettings, T>) -> Binding<T> {
        Binding(get: { monitor.settings[keyPath: path] },
                set: { var next = monitor.settings; next[keyPath: path] = $0; monitor.update(next) })
    }

    private func condition(of item: LeaveReminderItem) -> Binding<LeaveReminderCondition> {
        Binding(get: { monitor.settings.items.first { $0.id == item.id }?.condition ?? item.condition },
                set: { value in
                    var next = monitor.settings
                    guard let index = next.items.firstIndex(where: { $0.id == item.id }) else { return }
                    next.items[index].condition = value
                    monitor.update(next)
                })
    }

    private func addItem() {
        guard let name = settings.acceptedItemName(newItem) else { return }
        var next = settings
        next.items.append(LeaveReminderItem(name: name, condition: .always))
        monitor.update(next)
        newItem = ""
    }

    private func deleteItems(_ offsets: IndexSet) {
        var next = settings
        next.items.remove(atOffsets: offsets)
        monitor.update(next)
    }

    private func sendPreview() {
        addingItem = false
        sendingPreview = true
        let name = CampusStore.shared.buildings.first { settings.buildingIDs.contains($0.id) }?.name
        Task {
            weatherNote = await monitor.postPreview(building: name).note
            sendingPreview = false
        }
    }

    private var buildingSummary: String {
        let names = CampusStore.shared.buildings.filter { settings.buildingIDs.contains($0.id) }.map(\.name)
        guard let first = names.first else { return "선택 안 함" }
        return names.count == 1 ? first : "\(first) 외 \(names.count - 1)곳"
    }

    @MainActor private func refreshNotificationStatus() async {
        notificationsDenied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    private func title(_ text: String) -> some View { Text(text).finderFont(16).foregroundStyle(FinderTheme.ink) }
    private func footer(_ text: String) -> some View {
        Text(text).finderFont(12).foregroundStyle(SettingsStyle.secondary).lineSpacing(2)
    }
}

/// Buildings to watch, with a checkmark per row like the iOS Settings pickers. Outdoor landmarks
/// have no "inside", so they are not offered.
struct LeaveReminderBuildingPicker: View {
    @ObservedObject private var monitor = LeaveReminderMonitor.shared
    private let buildings = CampusStore.shared.buildings.filter { !$0.isOutdoor }
        .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }

    var body: some View {
        let selected = Set(monitor.settings.buildingIDs)
        let full = selected.count >= LeaveReminderSettings.maxBuildings
        return VStack(spacing: 0) {
            FinderNavBar(title: "알림 건물")
            List {
                Section {
                    ForEach(buildings) { building in
                        let isOn = selected.contains(building.id)
                        Button { toggle(building.id) } label: {
                            HStack {
                                Text(building.name).finderFont(16).foregroundStyle(FinderTheme.ink)
                                Spacer()
                                if isOn { Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(FinderTheme.green) }
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).disabled(full && !isOn)
                            .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                } header: {
                    Text("수업을 듣는 건물").finderFont(13).foregroundStyle(SettingsStyle.secondary)
                } footer: {
                    Text("최대 \(LeaveReminderSettings.maxBuildings)곳까지 고를 수 있습니다. 가까이 붙어 있는 건물은 함께 감지될 수 있습니다.")
                        .finderFont(12).foregroundStyle(SettingsStyle.secondary).lineSpacing(2)
                }
            }.listStyle(.insetGrouped).scrollContentBackground(.hidden).contentMargins(.top, 16, for: .scrollContent)
        }
        .background(SettingsStyle.canvas).foregroundStyle(FinderTheme.ink)
        .toolbar(.hidden, for: .navigationBar).navigationBarBackButtonHidden()
    }

    private func toggle(_ id: Int) {
        var next = monitor.settings
        if let index = next.buildingIDs.firstIndex(of: id) { next.buildingIDs.remove(at: index) }
        else if next.buildingIDs.count < LeaveReminderSettings.maxBuildings { next.buildingIDs.append(id) }
        monitor.update(next)
    }
}
