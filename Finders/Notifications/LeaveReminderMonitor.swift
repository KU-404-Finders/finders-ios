import CoreLocation
import UIKit
import UserNotifications
#if canImport(WeatherKit)
import WeatherKit
#endif

/// 분실물 예방 알림: watches the chosen buildings and posts a local notification when the phone
/// leaves one after a long enough stay. iOS relaunches the app in the background for these events,
/// so `start()` runs from the app delegate at every launch.
/// Two system APIs do the same job: `CLLocationManager` region monitoring where the system offers
/// it, otherwise `CLMonitor` (the iOS 27 simulator reports region monitoring as unavailable).
/// Nothing is sent to the Finders server, and the weather lookup uses the campus centre, not the
/// user's position.
@MainActor
final class LeaveReminderMonitor: NSObject, ObservableObject {
    static let shared = LeaveReminderMonitor()

    @Published private(set) var settings: LeaveReminderSettings
    @Published private(set) var authorization: CLAuthorizationStatus
    /// iOS refused to watch a building (seen on simulators); the settings screen says so.
    @Published private(set) var monitoringFailed = false
    private let manager: CLLocationManager
    private let visits = LeaveReminderVisits()
    private var started = false
    private var geo: CLMonitor?
    private var eventsTask: Task<Void, Never>?
    private var syncTask: Task<Void, Never>?
    private static let monitorName = "findersLeaveReminder"
    private static let askedAlwaysKey = "finders.leaveReminder.askedAlways"

    private override init() {
        let manager = CLLocationManager()
        self.manager = manager
        settings = .load()
        authorization = manager.authorizationStatus
        super.init()
    }

    /// Region events are delivered while the app is in use with "앱을 사용하는 동안", and also after
    /// it is closed with "항상".
    var canMonitor: Bool { authorization == .authorizedAlways || authorization == .authorizedWhenInUse }

    func start() {
        guard !started else { return }
        started = true
        manager.delegate = self
        sync()
        #if DEBUG
        // `-FindersLeaveReminderSimulate 20` plays an arrival at that building and, once the stay is
        // long enough, the departure. Pair it with `-FindersLeaveReminderDwellSeconds 5`.
        let simulated = UserDefaults.standard.integer(forKey: "FindersLeaveReminderSimulate")
        if simulated > 0 {
            let identifier = LeaveReminderRegion.identifierPrefix + String(simulated)
            Task {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                entered(identifier)
                try? await Task.sleep(nanoseconds: UInt64((dwell + 1) * 1_000_000_000))
                left(identifier)
            }
        }
        #endif
    }

    func update(_ next: LeaveReminderSettings) {
        guard next != settings else { return }
        let turnedOn = next.enabled && !settings.enabled
        settings = next
        next.save()
        if turnedOn { requestPermissions() }
        sync()
    }

    /// Location first ("앱을 사용하는 동안"), then the upgrade to "항상" once that is granted, and the
    /// notification permission in case the first-launch prompt was dismissed.
    private func requestPermissions() {
        if authorization == .notDetermined { manager.requestWhenInUseAuthorization() } else { requestAlwaysOnce() }
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) }
    }

    private func requestAlwaysOnce() {
        let defaults = UserDefaults.standard
        guard authorization == .authorizedWhenInUse, settings.enabled, !defaults.bool(forKey: Self.askedAlwaysKey) else { return }
        defaults.set(true, forKey: Self.askedAlwaysKey)
        manager.requestAlwaysAuthorization()
    }

    /// Makes the monitored buildings match the settings. Runs one at a time, in call order.
    private func sync() {
        let previous = syncTask
        syncTask = Task { [weak self] in
            await previous?.value
            await self?.syncNow()
        }
    }

    private func syncNow() async {
        let wanted: [LeaveReminderRegion] = settings.enabled && canMonitor
            ? CampusStore.shared.buildings.filter { settings.buildingIDs.contains($0.id) }.compactMap(LeaveReminderRegion.init(building:))
            : []
        if wanted.isEmpty { monitoringFailed = false }
        if CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) {
            syncRegions(wanted)
        } else {
            await syncConditions(wanted)
        }
        visits.keepOnly(wanted.map(\.buildingID))
    }

    /// A region that is already watched is kept only while its circle still matches, so a changed
    /// radius rule reaches buildings chosen under the old one.
    private func syncRegions(_ wanted: [LeaveReminderRegion]) {
        let wantedByID = Dictionary(uniqueKeysWithValues: wanted.map { ($0.identifier, $0) })
        var kept = Set<String>()
        for region in manager.monitoredRegions where region.identifier.hasPrefix(LeaveReminderRegion.identifierPrefix) {
            if let item = wantedByID[region.identifier], let circle = region as? CLCircularRegion,
               abs(circle.radius - min(item.radius, manager.maximumRegionMonitoringDistance)) < 1 {
                kept.insert(region.identifier)
            } else {
                manager.stopMonitoring(for: region)
            }
        }
        for item in wanted where !kept.contains(item.identifier) {
            let region = CLCircularRegion(center: CLLocationCoordinate2D(latitude: item.latitude, longitude: item.longitude),
                                          radius: min(item.radius, manager.maximumRegionMonitoringDistance), identifier: item.identifier)
            region.notifyOnEntry = true
            region.notifyOnExit = true
            manager.startMonitoring(for: region)
        }
    }

    private func syncConditions(_ wanted: [LeaveReminderRegion]) async {
        let monitor = await openMonitor()
        let wantedByID = Dictionary(uniqueKeysWithValues: wanted.map { ($0.identifier, $0) })
        var kept = Set<String>()
        for identifier in await monitor.identifiers {
            if let item = wantedByID[identifier],
               let circle = await monitor.record(for: identifier)?.condition as? CLMonitor.CircularGeographicCondition,
               abs(circle.radius - item.radius) < 1 {
                kept.insert(identifier)
            } else {
                await monitor.remove(identifier)
            }
        }
        for item in wanted where !kept.contains(item.identifier) {
            let condition = CLMonitor.CircularGeographicCondition(
                center: CLLocationCoordinate2D(latitude: item.latitude, longitude: item.longitude), radius: item.radius)
            // Unknown at first: the monitor then reports whether the phone is already inside.
            await monitor.add(condition, identifier: item.identifier, assuming: .unknown)
        }
    }

    /// One monitor per name may exist, and its events must be awaited for iOS to deliver them.
    private func openMonitor() async -> CLMonitor {
        if let geo { return geo }
        let monitor = await CLMonitor(Self.monitorName)
        geo = monitor
        eventsTask = Task { [weak self] in
            do {
                for try await event in await monitor.events {
                    let identifier = event.identifier, state = event.state
                    await MainActor.run {
                        switch state {
                        case .satisfied: self?.monitoringFailed = false; self?.entered(identifier)
                        case .unsatisfied: self?.monitoringFailed = false; self?.left(identifier)
                        case .unmonitored: self?.monitoringFailed = true
                        default: break
                        }
                    }
                }
            } catch {}
        }
        return monitor
    }

    private var dwell: TimeInterval {
        #if DEBUG
        // `-FindersLeaveReminderDwellSeconds 5` shortens the stay for simulator checks.
        let seconds = UserDefaults.standard.double(forKey: "FindersLeaveReminderDwellSeconds")
        if seconds > 0 { return seconds }
        #endif
        return settings.dwell
    }

    /// A new stay begins: the weather is read now, because rain on the way in means an umbrella was
    /// carried in. It is read again on leaving (`left`). The reminder itself waits for the departure.
    private func entered(_ identifier: String) {
        guard settings.enabled, let id = LeaveReminderRegion.buildingID(identifier: identifier),
              visits.entered(id), settings.items.contains(where: { $0.condition == .rain }) else { return }
        // The app may have been woken only for this event: keep it alive until the weather is stored.
        let hold = BackgroundHold()
        Task {
            if let raining = await LeaveReminderWeather.isRaining() { visits.recordRainAtEntry(id, raining: raining) }
            hold.end()
        }
    }

    private func left(_ identifier: String) {
        guard let id = LeaveReminderRegion.buildingID(identifier: identifier),
              let stay = visits.left(id, dwell: dwell), settings.enabled, PushDeviceRegistrar.shared.isLoggedIn else { return }
        let name = CampusStore.shared.buildings.first { $0.id == id }?.name
        let hold = BackgroundHold()
        Task {
            // Rain at either end counts. The second lookup is skipped when it already rained on the way
            // in, and when no item asks about rain.
            var rain = LeaveReminderRain(atEntry: stay.rainedAtEntry)
            if rain.atEntry != true, settings.items.contains(where: { $0.condition == .rain }) {
                rain.atExit = await LeaveReminderWeather.isRaining()
            }
            await post(building: name, rain: rain, identifier: identifier)
            hold.end()
        }
    }

    /// Posts the reminder now. A second reminder for the same building replaces the first.
    func post(building: String?, rain: LeaveReminderRain, identifier: String) async {
        let message = LeaveReminderMessage.make(building: building, items: settings.items, rain: rain)
        let content = UNMutableNotificationContent()
        content.title = message.title
        if let subtitle = message.subtitle { content.subtitle = subtitle }
        content.body = message.body
        content.sound = .default
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
    }

    /// "테스트 알림 보내기": the reminder as if the building had been entered right now. Returns
    /// what the weather lookup said, for the settings screen; `.notNeeded` when no item asks for it.
    func postPreview(building: String?) async -> LeaveReminderWeatherCheck {
        let needsWeather = settings.items.contains { $0.condition == .rain }
        let raining = needsWeather ? await LeaveReminderWeather.isRaining() : nil
        await post(building: building, rain: LeaveReminderRain(atEntry: raining), identifier: "findersLeaveReminderPreview")
        guard needsWeather else { return .notNeeded }
        return raining.map { $0 ? .raining : .dry } ?? .failed
    }
}

/// Outcome of one weather lookup, shown under the test button.
enum LeaveReminderWeatherCheck {
    case notNeeded, raining, dry, failed
    var note: String? {
        switch self {
        case .notNeeded: return nil
        case .raining: return "지금 캠퍼스 날씨: 비 또는 눈이 옵니다."
        case .dry: return "지금 캠퍼스 날씨: 비가 오지 않습니다."
        case .failed: return "날씨를 확인하지 못했습니다. ‘비 올 때 받기’ 물건은 빠집니다."
        }
    }
}

extension LeaveReminderMonitor: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            authorization = status
            requestAlwaysOnce()
            sync()
        }
    }

    /// Asked right after monitoring starts, because iOS reports no "entered" event for a region the
    /// phone is already inside.
    nonisolated func locationManager(_ manager: CLLocationManager, didStartMonitoringFor region: CLRegion) {
        manager.requestState(for: region)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didDetermineState state: CLRegionState, for region: CLRegion) {
        guard state == .inside else { return }
        let identifier = region.identifier
        Task { @MainActor in entered(identifier) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        let identifier = region.identifier
        Task { @MainActor in entered(identifier) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        let identifier = region.identifier
        Task { @MainActor in left(identifier) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {
        Task { @MainActor in monitoringFailed = true }
    }
}

/// WeatherKit lookup for the campus. Needs the WeatherKit capability on the App ID; without it (or
/// offline) the answer is nil and rain-only items are left out of the reminder.
enum LeaveReminderWeather {
    static let fallbackLegalURL = URL(string: "https://weatherkit.apple.com/legal-attribution.html")!

    /// Rain or snow at the campus now: falling at this moment, or likely (50% or more) in the
    /// current hour's forecast.
    static func isRaining(timeout: TimeInterval = 8) async -> Bool? {
        await withTaskGroup(of: Bool?.self) { group in
            group.addTask { await fetch() }
            group.addTask { try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private static func fetch() async -> Bool? {
        #if canImport(WeatherKit)
        do {
            let campus = CLLocation(latitude: LeaveReminderCampus.latitude, longitude: LeaveReminderCampus.longitude)
            let (current, hourly) = try await WeatherService.shared.weather(for: campus, including: .current, .hourly)
            if current.precipitationIntensity.value > 0 { return true }
            let now = Date()
            return hourly.forecast.contains { hour in
                hour.date > now.addingTimeInterval(-3600) && hour.date <= now
                    && hour.precipitation != .none && hour.precipitationChance >= 0.5
            }
        } catch { return nil }
        #else
        return nil
        #endif
    }

    #if DEBUG
    /// `-FindersWeatherProbe YES`: one lookup whose outcome, error included, is printed to the
    /// console (`devicectl device process launch --console`). The reminder path hides the error.
    static func probe() async -> String {
        #if canImport(WeatherKit)
        do {
            let campus = CLLocation(latitude: LeaveReminderCampus.latitude, longitude: LeaveReminderCampus.longitude)
            let current = try await WeatherService.shared.weather(for: campus, including: .current)
            return "WEATHERPROBE ok condition=\(current.condition) intensity=\(current.precipitationIntensity.value)"
        } catch {
            let ns = error as NSError
            return "WEATHERPROBE error type=\(type(of: error)) domain=\(ns.domain) code=\(ns.code) text=\(error) info=\(ns.userInfo)"
        }
        #else
        return "WEATHERPROBE unavailable"
        #endif
    }
    #endif

    /// Apple requires its mark and legal link wherever WeatherKit data is used.
    static func attribution() async -> (mark: URL, legal: URL)? {
        #if canImport(WeatherKit)
        guard let value = try? await WeatherService.shared.attribution else { return nil }
        return (value.combinedMarkLightURL, value.legalPageURL)
        #else
        return nil
        #endif
    }
}

/// A background-task assertion that ends once, whether the work finishes or iOS runs out of time.
@MainActor
private final class BackgroundHold {
    private var id = UIBackgroundTaskIdentifier.invalid
    init() { id = UIApplication.shared.beginBackgroundTask { [weak self] in Task { @MainActor in self?.end() } } }
    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
