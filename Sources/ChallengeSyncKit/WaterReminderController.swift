import ChallengeCore
import Foundation
import Observation
import UserNotifications

public enum WaterNotificationPermission: Equatable, Sendable {
    case notDetermined, denied, allowed, unknown
}

@MainActor
public protocol WaterNotificationCenter: AnyObject {
    func permission() async -> WaterNotificationPermission
    func requestPermission() async throws
    /// Removes every pending water reminder this app scheduled.
    func cancel()
    /// Clear only water alerts still in Notification Centre and return the latest delivery.
    func clearDelivered() async -> Date?
    func schedule(at date: Date, timeZone: TimeZone) async throws
    /// Queues several reminders at once (`ReminderPolicy.queued`); `cancel()` removes them all.
    func schedule(_ dates: [Date], timeZone: TimeZone) async throws
}

extension WaterNotificationCenter {
    public func clearDelivered() async -> Date? { nil }

    /// A centre that holds one request at a time keeps only the earliest date.
    public func schedule(_ dates: [Date], timeZone: TimeZone) async throws {
        if let first = dates.first { try await schedule(at: first, timeZone: timeZone) }
    }
}

extension DeviceWording {
    /// iOS can deliver an old request after a widget pour or a sync on another device.
    /// Ask about progress and leave room for a partial glass, even if the target changed.
    var waterReminder: (title: String, body: String) {
        if self == .iPhone {
            return ("Water check", "Still below your goal? Have a glass, or just what’s left.")
        }
        return ("Water check-in", "Time for some water. Drink only what you still need toward today's goal.")
    }
}

/// Owns only its own identifiers; never removes another feature's notifications.
@MainActor
public final class NativeWaterNotificationCenter: NSObject, WaterNotificationCenter, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private let identifier = "daily-challenge.water.next"
    /// Queued reminders use numbered identifiers below this bound (iOS keeps at most 64 pending).
    private static let queuedLimit = ReminderPolicy.queuedLimit
    private let wording: DeviceWording

    public init(wording: DeviceWording = .mac) {
        self.wording = wording
        super.init()
        center.delegate = self
    }

    public nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    public func permission() async -> WaterNotificationPermission {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notDetermined
        case .denied: .denied
        case .authorized, .provisional, .ephemeral: .allowed
        @unknown default: .unknown
        }
    }

    public func requestPermission() async throws {
        _ = try await center.requestAuthorization(options: [.alert, .sound])
    }

    private var identifiers: [String] {
        [identifier] + (0..<Self.queuedLimit).map { "\(identifier).\($0)" }
    }

    public func cancel() {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    public func clearDelivered() async -> Date? {
        let owned = Set(identifiers)
        // Keep UNNotification objects on the system callback's executor.
        let water: [(id: String, date: Date)] = await withCheckedContinuation { continuation in
            center.getDeliveredNotifications { notifications in
                continuation.resume(returning: notifications.compactMap {
                    let id = $0.request.identifier
                    return owned.contains(id) ? (id, $0.date) : nil
                })
            }
        }
        guard !water.isEmpty else { return nil }
        center.removeDeliveredNotifications(withIdentifiers: water.map(\.id))
        return water.map(\.date).max()
    }

    public func schedule(at date: Date, timeZone: TimeZone) async throws {
        try await add(identifier: identifier, at: date, timeZone: timeZone)
    }

    public func schedule(_ dates: [Date], timeZone: TimeZone) async throws {
        for (index, date) in dates.prefix(Self.queuedLimit).enumerated() {
            try await add(identifier: "\(identifier).\(index)", at: date, timeZone: timeZone)
        }
    }

    private func add(identifier: String, at date: Date, timeZone: TimeZone) async throws {
        let content = UNMutableNotificationContent()
        let text = wording.waterReminder
        content.title = text.title
        content.body = text.body
        content.sound = .default
        let calendar = Challenge.calendar(for: timeZone)
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        components.timeZone = timeZone
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
    }
}

/// How far ahead reminders are handed to the system.
public enum ReminderPolicy: Sendable, Equatable {
    /// At most one request within the next minute, re-planned every few seconds while
    /// the app runs (the Mac: a menu-bar app that stays running and awake).
    case nextSlot
    /// Eligible slots today and tomorrow, so reminders still arrive while the app
    /// is suspended (iOS). Re-planned whenever the app learns a new total.
    case queued

    static let queuedLimit = 48

    public var intervalRange: ClosedRange<Int> {
        switch self {
        case .nextSlot: 15...240
        case .queued: 90...240
        }
    }

    func adjusted(_ settings: WaterReminderSettings) -> WaterReminderSettings {
        var result = settings
        result.intervalMinutes = max(intervalRange.lowerBound, settings.intervalMinutes)
        return result
    }

    /// Across midnight or a clock change, adjacent wall times can be closer
    /// than the selected interval. Skip a slot, keeping the remaining anchors.
    func plan(_ upcoming: [Date], after last: Date?, intervalMinutes: Int) -> [Date] {
        guard self == .queued else { return Array(upcoming.prefix(1)) }
        let gap = TimeInterval(intervalMinutes * 60)
        var result: [Date] = []
        for date in upcoming {
            if let previous = result.last ?? last, date.timeIntervalSince(previous) < gap { continue }
            result.append(date)
            if result.count == Self.queuedLimit { break }
        }
        return result
    }

    func horizon(from now: Date) -> Date {
        switch self {
        case .nextSlot: now.addingTimeInterval(60)
        case .queued: now.addingTimeInterval(48 * 3_600)
        }
    }
}

/// Reconciles independently of any window's lifetime. With `.nextSlot`, a short rolling
/// horizon keeps at most one pending request; with `.queued`, the remaining slots of
/// today and tomorrow are pending. Sleep clears them; wake plans future slots only.
/// The system still owns actual delivery (including Focus and system delays).
/// Each app drives `sleep()`, `wake()` and periodic refreshes from its own lifecycle.
@MainActor @Observable
public final class WaterReminderController {
    public static let defaultsKey = "water-reminders.device.v1"
    private static let queueKey = "water-reminders.queue.v1"
    public private(set) var settings: WaterReminderSettings
    public private(set) var permission: WaterNotificationPermission = .unknown
    public private(set) var errorMessage: String?
    /// The earliest pending reminder.
    public var scheduledDate: Date? { scheduledDates.first }
    public private(set) var scheduledDates: [Date] = []
    public let policy: ReminderPolicy
    /// The challenge's zone: the reminder window is wall-clock time there.
    public private(set) var timeZone: TimeZone = .current
    public let wording: DeviceWording
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let center: any WaterNotificationCenter
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private var waterByDay: [Date: Int] = [:]
    @ObservationIgnored private var goalByDay: [Date: Int] = [:]
    private var calendar: Calendar { Challenge.calendar(for: timeZone) }
    private var water: Int? { waterByDay[calendar.startOfDay(for: clock())] }
    private var goal: Int { goalByDay[calendar.startOfDay(for: clock())] ?? Challenge.Targets.standard.water.goal }
    @ObservationIgnored private var asleep = false
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var requestAuthorization = false
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var clearDelivered = false
    // The last elapsed slot and the bounded queue. A restart or a dismissed banner
    // must not let a change of hours put two reminders a few minutes apart.
    @ObservationIgnored private var queuedSlots: [Date] = []

    public init(defaults: UserDefaults, center: any WaterNotificationCenter, wording: DeviceWording,
                policy: ReminderPolicy = .nextSlot, clock: @escaping () -> Date = Date.init) {
        self.wording = wording
        self.policy = policy
        self.defaults = defaults
        self.center = center
        self.clock = clock
        if let data = defaults.data(forKey: Self.defaultsKey),
           let decoded = try? JSONDecoder().decode(WaterReminderSettings.self, from: data), decoded.isValid {
            let adjusted = policy.adjusted(decoded)
            settings = adjusted
            if adjusted != decoded {
                center.cancel()
                defaults.set(try? JSONEncoder().encode(adjusted), forKey: Self.defaultsKey)
            }
        } else { settings = WaterReminderSettings() }
        if policy == .queued {
            queuedSlots = defaults.array(forKey: Self.queueKey) as? [Date] ?? []
        }
    }

    public var status: String {
        switch permission {
        case .notDetermined: return "Permission not determined. Toggle reminders off/on to request notifications."
        case .denied: return "Notifications denied. Open \(wording.notificationSettings)."
        case .unknown: return "Checking notification permission."
        case .allowed:
            if !settings.enabled { return "Permission allowed · Reminders off on this \(wording.device)." }
            if water == nil { return "Permission allowed · Waiting for a local challenge." }
            if water! >= goal { return "Permission allowed · Today's water goal met." }
            return "Permission allowed · Reminders enabled on this \(wording.device). Delivery depends on \(wording.system) and Focus."
        }
    }

    public func update(_ settings: WaterReminderSettings) {
        guard settings.isValid else { return }
        let settings = policy.adjusted(settings)
        let enabling = settings.enabled && !self.settings.enabled
        if !settings.enabled { clearDelivered = true }
        self.settings = settings
        defaults.set(try? JSONEncoder().encode(settings), forKey: Self.defaultsKey)
        requestAuthorization = settings.enabled && (requestAuthorization || enabling)
        changed()
    }

    /// Seeing the app supersedes old water checks, including ones from an earlier build.
    /// Without this, macOS keeps one on the lock screen and shows it at every wake.
    public func acknowledgeReminders() {
        clearDelivered = true
        changed(cancel: false)
    }

    /// Each day's total and its own goal: reminders stop for a day once its goal is met.
    public func refresh(waterMillilitres: Int?, nextDayWaterMillilitres: Int? = nil,
                        waterGoal: Int = Challenge.Targets.standard.water.goal,
                        nextDayWaterGoal: Int = Challenge.Targets.standard.water.goal, timeZone: TimeZone) {
        let zoneChanged = self.timeZone != timeZone
        self.timeZone = timeZone
        let day = calendar.startOfDay(for: clock())
        let nextDay = calendar.date(byAdding: .day, value: 1, to: day)!
        var totals: [Date: Int] = [:]
        totals[day] = waterMillilitres
        totals[nextDay] = nextDayWaterMillilitres
        let goals = [day: waterGoal, nextDay: nextDayWaterGoal]
        let totalsChanged = waterByDay != totals || goalByDay != goals || zoneChanged
        waterByDay = totals
        goalByDay = goals
        changed(cancel: totalsChanged)
    }

    public func sleep() {
        asleep = true
        changed()
    }

    public func wake() {
        asleep = false
        changed()
    }

    private func changed(cancel: Bool = true) {
        revision += 1
        // Synchronous cancellation even if a previous async add is still in flight.
        if cancel {
            center.cancel()
            scheduledDates = []
        }
        guard worker == nil else { return }
        worker = Task { await reconcile() }
    }

    /// Exposed to fixture tests so they can wait for all serialized work.
    public func settle() async { await worker?.value }

    private func reconcile() async {
        var deliveries: [Date] = []
        while true {
            let token = revision
            if clearDelivered {
                clearDelivered = false
                if let delivered = await center.clearDelivered() { deliveries.append(delivered) }
            }
            if requestAuthorization {
                requestAuthorization = false
                do { try await center.requestPermission(); errorMessage = nil }
                catch { errorMessage = "Notification permission failed: \(error.localizedDescription)" }
            }
            permission = await center.permission()
            guard token == revision else { continue }
            let now = clock()
            let zone = timeZone
            let upcoming = WaterReminderPlanner(timeZone: zone, clock: { now }).upcoming(
                settings: settings, through: policy.horizon(from: now),
                goal: { goalByDay[$0] ?? Challenge.Targets.standard.water.goal },
                waterMillilitres: { waterByDay[$0] })
            let last = (queuedSlots + deliveries).filter { $0 <= now }.max()
            let planned = policy.plan(upcoming, after: last, intervalMinutes: settings.intervalMinutes)
            let desired = !asleep && permission == .allowed ? planned : []
            if desired != scheduledDates || desired.isEmpty {
                center.cancel()
                scheduledDates = []
                if !desired.isEmpty {
                    do {
                        if policy == .nextSlot {
                            try await center.schedule(at: desired[0], timeZone: zone)
                        } else {
                            try await center.schedule(desired, timeZone: zone)
                        }
                        if token == revision { scheduledDates = desired; errorMessage = nil }
                    } catch {
                        center.cancel() // An add can fail partway through a batch.
                        errorMessage = "Could not schedule water reminder: \(error.localizedDescription)"
                    }
                }
            }
            if token == revision {
                if policy == .queued {
                    let history = (last.map { [$0] } ?? []) + scheduledDates
                    if history != queuedSlots {
                        queuedSlots = history
                        defaults.set(history, forKey: Self.queueKey)
                    }
                }
                worker = nil
                return
            }
            center.cancel() // A stale async add must not survive a new total/account/settings.
        }
    }
}
