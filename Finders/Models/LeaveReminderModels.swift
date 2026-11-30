import Foundation

// 분실물 예방 알림 (iOS only, no server): the user picks the buildings where they take classes; when
// the phone leaves one of them after staying long enough, a local notification asks whether the
// belongings were taken. Everything here stays on the device; the location is never sent anywhere.

/// When an item is mentioned in the reminder.
enum LeaveReminderCondition: String, Codable, CaseIterable, Identifiable {
    case always, rain, never
    var id: String { rawValue }
    var label: String {
        switch self {
        case .always: return "항상 받기"
        case .rain: return "비 올 때 받기"
        case .never: return "받지 않기"
        }
    }
}

struct LeaveReminderItem: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var condition: LeaveReminderCondition
}

/// Device-local settings (UserDefaults). Not tied to the account: they describe this phone.
struct LeaveReminderSettings: Codable, Equatable {
    var enabled = false
    /// `CampusBuilding.id` values, at most `maxBuildings`.
    var buildingIDs: [Int] = []
    /// A building counts as visited after staying this long.
    var dwellMinutes = 15
    var items: [LeaveReminderItem] = LeaveReminderSettings.defaultItems

    /// iOS monitors at most 20 conditions per app.
    static let maxBuildings = 20
    static let maxItems = 12
    static let maxItemNameLength = 12
    static let dwellChoices = [5, 10, 15, 30, 60]
    /// What a first-time user sees; more items are added by name on the settings screen.
    static let defaultItems = [LeaveReminderItem(name: "우산", condition: .rain)]
    private static let key = "finders.leaveReminder.settings"

    static func load(from defaults: UserDefaults = .standard) -> LeaveReminderSettings {
        guard let data = defaults.data(forKey: key),
              var value = try? JSONDecoder().decode(LeaveReminderSettings.self, from: data) else { return LeaveReminderSettings() }
        value.buildingIDs = Array(value.buildingIDs.prefix(maxBuildings))
        if !dwellChoices.contains(value.dwellMinutes) { value.dwellMinutes = 15 }
        return value
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }

    /// Trimmed, length-limited name, or nil when it is empty, already listed or the list is full.
    func acceptedItemName(_ raw: String) -> String? {
        let name = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxItemNameLength))
        guard !name.isEmpty, items.count < Self.maxItems, !items.contains(where: { $0.name == name }) else { return nil }
        return name
    }

    var dwell: TimeInterval { Double(dwellMinutes) * 60 }
    static func dwellLabel(_ minutes: Int) -> String { minutes >= 60 ? "\(minutes / 60)시간 이상" : "\(minutes)분 이상" }
}

/// Weather at the two ends of a stay. Rain at either end counts (2026-11-30): rain on the way in means
/// an umbrella was carried in and may be forgotten once it stops; rain on the way out means one is
/// needed now. Nil is a reading that failed.
struct LeaveReminderRain: Equatable {
    var atEntry: Bool?
    var atExit: Bool?

    /// True when it rained at either end; nil when neither reading succeeded, so nothing is guessed.
    var seen: Bool? {
        if atEntry == true || atExit == true { return true }
        return atEntry == nil && atExit == nil ? nil : false
    }

    var note: String? {
        if atEntry == true { return "들어올 때 비가 왔어요" }
        return atExit == true ? "지금 비가 오고 있어요" : nil
    }
}

/// Text of one reminder.
struct LeaveReminderMessage: Equatable {
    let title: String
    let subtitle: String?
    let body: String

    /// Rain-only items are mentioned when it rained on the way in or is raining on the way out. When
    /// the weather could not be read they are left out rather than guessed. With no item to mention
    /// the reminder still asks in general terms, because the user turned the feature on for this building.
    static func make(building: String?, items: [LeaveReminderItem], rain: LeaveReminderRain) -> LeaveReminderMessage {
        let names = items.filter { item in
            switch item.condition {
            case .always: return true
            case .rain: return rain.seen == true
            case .never: return false
            }
        }.map(\.name)
        let place = building.map { "\($0)에서 나오셨어요. " } ?? ""
        let question = names.isEmpty ? "두고 온 물건이 없는지 확인해 보세요." : "\(names.joined(separator: ", ")) 챙기셨나요?"
        return LeaveReminderMessage(title: "소지품 챙기셨나요?", subtitle: rain.note, body: place + question)
    }
}

/// A finished stay that was long enough to remind.
struct LeaveReminderStay: Equatable {
    /// Weather when the building was entered: an umbrella is carried in when it rains on arrival and
    /// forgotten when it has stopped by the time of leaving. Nil when the weather was not read. The
    /// weather on leaving is read at that moment (`LeaveReminderRain`).
    let rainedAtEntry: Bool?
}

/// Visit bookkeeping: when each monitored building was entered and whether it was raining then.
/// Kept in UserDefaults because the app may be relaunched in the background between entering and
/// leaving.
struct LeaveReminderVisits {
    private static let key = "finders.leaveReminder.enteredAt"
    private static let rainKey = "finders.leaveReminder.rainAtEntry"
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private var entries: [String: Double] {
        get { defaults.dictionary(forKey: Self.key) as? [String: Double] ?? [:] }
        nonmutating set { defaults.set(newValue, forKey: Self.key) }
    }
    private var rain: [String: Bool] {
        get { defaults.dictionary(forKey: Self.rainKey) as? [String: Bool] ?? [:] }
        nonmutating set { defaults.set(newValue, forKey: Self.rainKey) }
    }

    /// Starts a stay and returns true; a repeated "inside" report keeps the first entry time and
    /// returns false, so the stay does not restart.
    @discardableResult
    func entered(_ buildingID: Int, at date: Date = Date()) -> Bool {
        var entries = entries
        guard entries[String(buildingID)] == nil else { return false }
        entries[String(buildingID)] = date.timeIntervalSince1970
        self.entries = entries
        var rain = rain
        rain[String(buildingID)] = nil   // a leftover from a missed exit must not leak into this stay
        self.rain = rain
        return true
    }

    /// Weather read right after entering. Ignored once the stay has ended.
    func recordRainAtEntry(_ buildingID: Int, raining: Bool) {
        guard entries[String(buildingID)] != nil else { return }
        var rain = rain
        rain[String(buildingID)] = raining
        self.rain = rain
    }

    /// Ends the stay; returns it when it was long enough to remind. A stay longer than a day is a
    /// missed exit (phone off, permission changed) and does not remind.
    func left(_ buildingID: Int, at date: Date = Date(), dwell: TimeInterval) -> LeaveReminderStay? {
        var entries = entries, rain = rain
        let rained = rain.removeValue(forKey: String(buildingID))
        self.rain = rain
        guard let start = entries.removeValue(forKey: String(buildingID)) else { return nil }
        self.entries = entries
        let stayed = date.timeIntervalSince1970 - start
        return stayed >= dwell && stayed < 24 * 3600 ? LeaveReminderStay(rainedAtEntry: rained) : nil
    }

    func keepOnly(_ buildingIDs: [Int]) {
        let keep = Set(buildingIDs.map(String.init))
        entries = entries.filter { keep.contains($0.key) }
        rain = rain.filter { keep.contains($0.key) }
    }
}

/// Circle that stands for a building when iOS watches it.
struct LeaveReminderRegion: Equatable {
    let buildingID: Int
    let latitude: Double
    let longitude: Double
    let radius: Double

    static let identifierPrefix = "findersLeaveReminderBuilding"
    static let minimumRadius = 50.0
    static let maximumRadius = 250.0
    static let margin = 40.0
    var identifier: String { Self.identifierPrefix + String(buildingID) }
    static func buildingID(identifier: String) -> Int? {
        identifier.hasPrefix(identifierPrefix) ? Int(identifier.dropFirst(identifierPrefix.count)) : nil
    }

    /// Centre of the outline's bounding box; the radius reaches the farthest corner plus a margin for
    /// GPS drift indoors. The floor was 100 m until 2026-11-21; at 50 m no campus building is clamped,
    /// so every circle follows its building (54 to 124 m) and neighbours overlap less. iOS still
    /// decides how far past the boundary the phone must be before it reports a crossing.
    init?(building: CampusBuilding) {
        let points = building.rings.flatMap { $0 }
        guard let minLat = points.map(\.latitude).min(), let maxLat = points.map(\.latitude).max(),
              let minLon = points.map(\.longitude).min(), let maxLon = points.map(\.longitude).max() else { return nil }
        let centerLat = (minLat + maxLat) / 2, centerLon = (minLon + maxLon) / 2
        let metersPerDegreeLat = 111_320.0
        let metersPerDegreeLon = metersPerDegreeLat * cos(centerLat * .pi / 180)
        let reach = points.map { point -> Double in
            let dy = (point.latitude - centerLat) * metersPerDegreeLat
            let dx = (point.longitude - centerLon) * metersPerDegreeLon
            return (dx * dx + dy * dy).squareRoot()
        }.max() ?? 0
        buildingID = building.id
        latitude = centerLat
        longitude = centerLon
        radius = min(Self.maximumRadius, max(Self.minimumRadius, reach + Self.margin))
    }
}

/// Campus centre used for the weather lookup, so the user's own position is never sent to the
/// weather service.
enum LeaveReminderCampus {
    static let latitude = 37.5418
    static let longitude = 127.0760
}
