import ChallengeCore
import Foundation
import Testing
@testable import ChallengeSyncKit

/// The iPhone's policy: every remaining slot today and tomorrow is queued, because a
/// suspended app cannot schedule the next one in time. The Mac's one-slot policy is
/// covered by the Mac's WaterReminderTests.
@MainActor private final class QueueCenter: WaterNotificationCenter {
    var pending: [Date] = []
    var delivered: [Date] = []
    var singleRequests = 0
    var permissionRequests = 0
    var failAfterFirstAdd = false
    func permission() async -> WaterNotificationPermission { .allowed }
    func requestPermission() async throws { permissionRequests += 1 }
    func cancel() { pending = [] }
    func clearDelivered() async -> Date? {
        defer { delivered = [] }
        return delivered.max()
    }
    func schedule(at date: Date, timeZone: TimeZone) async throws { singleRequests += 1; pending = [date] }
    func schedule(_ dates: [Date], timeZone: TimeZone) async throws {
        if failAfterFirstAdd {
            pending = Array(dates.prefix(1))
            throw URLError(.unknown)
        }
        pending = dates
    }
}

@MainActor private func queued(at now: Date) -> (WaterReminderController, QueueCenter, UserDefaults, String) {
    let suite = "QueuedReminderTests.\(UUID())"
    let defaults = UserDefaults(suiteName: suite)!
    let center = QueueCenter()
    let controller = WaterReminderController(defaults: defaults, center: center, wording: .iPhone,
                                             policy: .queued, clock: { now })
    return (controller, center, defaults, suite)
}

private let jersey = TimeZone(identifier: "Europe/Jersey")!
private func jerseyTime(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    Challenge.calendar(for: jersey).date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))!
}

@Test @MainActor func queuedUpgradeKeepsTheWindowAndLongerIntervalsWithoutPrompting() async throws {
    for minutes in [15, 30, 60, 75, 90, 105, 180, 240] {
        let suite = "QueuedUpgrade.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let center = QueueCenter()
        let old = WaterReminderSettings(enabled: true, intervalMinutes: minutes, startMinute: 430, endMinute: 1170)
        defaults.set(try JSONEncoder().encode(old), forKey: WaterReminderController.defaultsKey)
        center.pending = [jerseyTime(8, 7, 25)]
        let phone = WaterReminderController(defaults: defaults, center: center, wording: .iPhone,
                                             policy: .queued, clock: { jerseyTime(8, 7) })
        var expected = old
        expected.intervalMinutes = max(90, minutes)
        #expect(phone.settings == expected)
        if minutes < 90 { #expect(center.pending.isEmpty) }
        let saved = try #require(defaults.data(forKey: WaterReminderController.defaultsKey))
        #expect(try JSONDecoder().decode(WaterReminderSettings.self, from: saved) == expected)
        phone.refresh(waterMillilitres: 0, nextDayWaterMillilitres: 0, timeZone: jersey)
        await phone.settle()
        #expect(center.permissionRequests == 0)
        #expect(center.pending.first == jerseyTime(8, 7, 10))
        #expect(center.pending.dropFirst().first == jerseyTime(8, 7, 10).addingTimeInterval(Double(expected.intervalMinutes * 60)))
        let minimumGap = TimeInterval(expected.intervalMinutes * 60)
        #expect(zip(center.pending, center.pending.dropFirst()).allSatisfy { $1.timeIntervalSince($0) >= minimumGap })
    }
}

@Test @MainActor func onlyThePhoneRaisesShortIntervalsEvenWhenDisabled() async {
    let (phone, center, defaults, suite) = queued(at: jerseyTime(8, 8))
    defer { defaults.removePersistentDomain(forName: suite) }
    phone.update(.init(enabled: false, intervalMinutes: 30))
    await phone.settle()
    #expect(!phone.settings.enabled && phone.settings.intervalMinutes == 90)
    #expect(center.permissionRequests == 0 && center.pending.isEmpty)
    #expect(phone.policy.intervalRange == 90...240)
    let mac = WaterReminderController(defaults: defaults, center: center, wording: .mac)
    mac.update(.init(enabled: false, intervalMinutes: 30))
    await mac.settle()
    #expect(mac.settings.intervalMinutes == 30)
    #expect(mac.policy.intervalRange == 15...240)
}

@Test @MainActor func failedQueueReplacementLeavesNoPartialRemindersAndCanRetry() async {
    let (phone, center, defaults, suite) = queued(at: jerseyTime(8, 8))
    defer { defaults.removePersistentDomain(forName: suite) }
    center.failAfterFirstAdd = true
    phone.update(.init(enabled: true))
    phone.refresh(waterMillilitres: 0, timeZone: jersey)
    await phone.settle()
    #expect(phone.errorMessage != nil)
    #expect(center.pending.isEmpty && phone.scheduledDates.isEmpty)
    center.failAfterFirstAdd = false
    phone.refresh(waterMillilitres: 0, timeZone: jersey)
    await phone.settle()
    #expect(phone.errorMessage == nil)
    #expect(center.pending.count == 9 && center.pending == phone.scheduledDates)
}

@Test @MainActor func foregroundClearsOldWaterChecksAndSpacesTheNextOneFromActualDelivery() async {
    let (phone, center, defaults, suite) = queued(at: jerseyTime(8, 11, 27))
    defer { defaults.removePersistentDomain(forName: suite) }
    center.delivered = [jerseyTime(8, 10, 45), jerseyTime(8, 9), jerseyTime(8, 10, 30)]
    phone.update(.init(enabled: true, intervalMinutes: 30))
    phone.refresh(waterMillilitres: 0, nextDayWaterMillilitres: 0, timeZone: jersey)
    phone.acknowledgeReminders()
    await phone.settle()
    #expect(center.delivered.isEmpty)
    #expect(center.pending.first == jerseyTime(8, 13, 30))
    #expect(center.pending.last == jerseyTime(9, 21))
    center.delivered = [jerseyTime(8, 11)]
    phone.update(.init(enabled: false))
    await phone.settle()
    #expect(center.delivered.isEmpty && center.pending.isEmpty)
}

@Test @MainActor func changingHoursAfterRelaunchRespectsTheLastSlotEvenWhenDismissed() async {
    let (phone, center, defaults, suite) = queued(at: jerseyTime(8, 8))
    defer { defaults.removePersistentDomain(forName: suite) }
    phone.update(.init(enabled: true))
    phone.refresh(waterMillilitres: 0, timeZone: jersey)
    await phone.settle()
    #expect(center.pending.first == jerseyTime(8, 9))
    let reopened = WaterReminderController(defaults: defaults, center: center, wording: .iPhone,
                                            policy: .queued, clock: { jerseyTime(8, 9, 5) })
    reopened.refresh(waterMillilitres: 0, timeZone: jersey)
    reopened.update(.init(enabled: true, startMinute: 9 * 60 + 15))
    await reopened.settle()
    #expect(center.pending.first == jerseyTime(8, 10, 45))
}

@Test @MainActor func queuedSlotsStayApartAcrossMidnightAndTheSpringClockChange() async {
    // 00:45 and 02:15 are only half an hour apart on 29 March in Jersey.
    let now = ISO8601DateFormatter().date(from: "2026-03-29T00:00:00Z")!
    let (phone, center, defaults, suite) = queued(at: now)
    defer { defaults.removePersistentDomain(forName: suite) }
    phone.update(.init(enabled: true, startMinute: 45, endMinute: 1439))
    phone.refresh(waterMillilitres: 0, nextDayWaterMillilitres: 0, timeZone: jersey)
    await phone.settle()
    #expect(center.pending.first == now.addingTimeInterval(45 * 60))
    #expect(center.pending.dropFirst().first == now.addingTimeInterval(165 * 60))
    #expect(zip(center.pending, center.pending.dropFirst()).allSatisfy { $1.timeIntervalSince($0) >= 90 * 60 })
    phone.update(.init(enabled: true, intervalMinutes: 105, startMinute: 0, endMinute: 1439))
    await phone.settle()
    #expect(center.pending.count > 14)
    #expect(zip(center.pending, center.pending.dropFirst()).allSatisfy { $1.timeIntervalSince($0) >= 105 * 60 })
}

@Test @MainActor func queuedPolicyHandsTheSystemEveryRemainingSlotOfTodayAndTomorrow() async {
    let (controller, center, defaults, suite) = queued(at: jerseyTime(8, 11))
    defer { defaults.removePersistentDomain(forName: suite) }
    controller.refresh(waterMillilitres: 450, nextDayWaterMillilitres: 0, timeZone: jersey)
    controller.update(.init(enabled: true))
    await controller.settle()
    // 12:00 … 21:00 today (7 slots) and 09:00 … 21:00 tomorrow (9 slots), every 90 minutes.
    #expect(center.pending.count == 16)
    #expect(center.pending.first == jerseyTime(8, 12))
    #expect(center.pending.last == jerseyTime(9, 21))
    #expect(controller.scheduledDates == center.pending)
    #expect(controller.scheduledDate == jerseyTime(8, 12))
    #expect(center.singleRequests == 0)
    #expect(controller.status == "Permission allowed · Reminders enabled on this iPhone. Delivery depends on iOS and Focus.")
}

@Test @MainActor func meetingTodaysGoalDropsTodaysQueuedRemindersButKeepsTomorrows() async {
    let (controller, center, defaults, suite) = queued(at: jerseyTime(8, 11))
    defer { defaults.removePersistentDomain(forName: suite) }
    controller.update(.init(enabled: true))
    controller.refresh(waterMillilitres: 4_050, nextDayWaterMillilitres: 0, timeZone: jersey)
    await controller.settle()
    #expect(center.pending.count == 9)
    #expect(center.pending.first == jerseyTime(9, 9))
    // An undo below the goal brings back only future slots of today.
    controller.refresh(waterMillilitres: 3_600, nextDayWaterMillilitres: 0, timeZone: jersey)
    await controller.settle()
    #expect(center.pending.first == jerseyTime(8, 12))
}

@Test @MainActor func turningQueuedRemindersOffCancelsAllOfThem() async {
    let (controller, center, defaults, suite) = queued(at: jerseyTime(8, 11))
    defer { defaults.removePersistentDomain(forName: suite) }
    controller.refresh(waterMillilitres: 0, nextDayWaterMillilitres: 0, timeZone: jersey)
    controller.update(.init(enabled: true))
    await controller.settle()
    #expect(!center.pending.isEmpty)
    controller.update(.init(enabled: false))
    await controller.settle()
    #expect(center.pending.isEmpty)
    #expect(controller.scheduledDates.isEmpty)
    #expect(controller.status == "Permission allowed · Reminders off on this iPhone.")
}

@Test func iPhoneSyncWordingNamesTheDevice() {
    #expect(SyncState.savedLocally(pending: 2).plainText(on: .iPhone) == "Saved on this iPhone, 2 changes waiting")
    #expect(SyncState.synced(at: Date(), clockWarning: true).clockWarningText(on: .iPhone)
        == "This iPhone's clock looks ahead of the server; check Settings > General > Date & Time if this keeps happening")
    #expect(SyncState.localOnly.plainText(on: .mac) == "Saved on this Mac only, not connected to the server")
}

/// Notification copy has no input for live progress or the number of deliveries.
@Test func queuedPhoneReminderAsksAboutProgressAndLeavesRoomForAPartialGlass() {
    let words = DeviceWording.iPhone.waterReminder
    #expect(words.title == "Water check")
    #expect(words.body == "Still below your goal? Have a glass, or just what’s left.")
}

@Test func theMacKeepsItsReminderWords() {
    let words = DeviceWording.mac.waterReminder
    #expect(words.title == "Water check-in")
    #expect(words.body == "Time for some water. Drink only what you still need toward today's goal.")
}
