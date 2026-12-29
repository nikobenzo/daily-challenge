import ReferenceCore
import ReferenceSyncKit
import Foundation
import Observation

// The glue between a `World` and the code at c419efb. `OldWorld.swift` is this file with the module
// names changed (scripts/check-sync-reference.sh checks that it still is).

@MainActor private final class OldTransport: ReferenceCore.ChallengeTransport {
    let server: ScriptedServer
    init(_ server: ScriptedServer) { self.server = server }

    func fetchChallenge(ownerID: UUID) async throws -> ReferenceCore.ChallengeRecord? {
        try await server.fetchChallenge(owner: ownerID)?.old
    }

    func insertChallenge(_ record: ReferenceCore.ChallengeRecord) async throws {
        try await server.insert(RecordSpec(record), body: Canon.text(record))
    }

    func upload(_ events: [ReferenceCore.ChallengeEvent], ownerID: UUID) async throws {
        try await server.upload(events.map { EventSpec($0) }, owner: ownerID, body: Canon.text(events))
    }

    func fetchEvents(ownerID: UUID, challengeID: UUID) async throws -> ReferenceCore.RemoteEvents {
        let answer = try await server.fetchEvents(owner: ownerID, challenge: challengeID)
        return .init(events: answer.events.map(\.old), skipped: answer.skipped)
    }
}

@MainActor private final class OldCentre: ReferenceSyncKit.WaterNotificationCenter {
    let lines: Lines
    init(_ lines: Lines) { self.lines = lines }
    func permission() async -> ReferenceSyncKit.WaterNotificationPermission { .allowed }
    func requestPermission() async throws {}
    func cancel() { lines.add("reminders cancelled") }
    func schedule(at date: Date, timeZone: TimeZone) async throws {
        lines.add("reminder at \(date.timeIntervalSince1970) \(timeZone.identifier)")
    }
    func schedule(_ dates: [Date], timeZone: TimeZone) async throws {
        lines.add("reminders at \(dates.map(\.timeIntervalSince1970)) \(timeZone.identifier)")
    }
}

/// A store other processes could write too: either read from the file at every use, or kept
/// while the file is still the file last seen, as the iPhone's shared store keeps it.
private final class OldAccess: ReferenceSyncKit.TrackerStoreAccess {
    let directory: URL
    let remembers: Bool
    private var last: (stamp: FileStamp, owner: UUID, store: ReferenceCore.ChallengeStore)?

    init(directory: URL, remembers: Bool) {
        self.directory = directory
        self.remembers = remembers
    }

    private func history(_ owner: UUID) throws -> ReferenceCore.ChallengeStore {
        if remembers, let last, last.owner == owner, FileStamp(historyFile(owner, in: directory)) == last.stamp {
            return last.store
        }
        let store = try ReferenceCore.ChallengeStore(ownerID: owner, directory: directory)
        remember(store, owner)
        return store
    }

    private func remember(_ store: ReferenceCore.ChallengeStore, _ owner: UUID) {
        last = FileStamp(historyFile(owner, in: directory)).map { ($0, owner, store) }
    }

    func observeCompletion(ownerID: UUID, now: Date, localCompletionDay: Date?, localExtrasDay: Date?) throws -> ReferenceSyncKit.CompletionCelebration? {
        let store = try history(ownerID)
        guard let challenge = store.challenge, let record = store.record else { return nil }
        let ledger = ReferenceSyncKit.CelebrationLedger(file: directory.appendingPathComponent("celebrations-\(ownerID.uuidString).json"))
        return ledger.observe(challenge, challengeID: record.id, now: now, localCompletionDay: localCompletionDay,
                              localExtrasDay: localExtrasDay)
    }

    func activate(ownerID: UUID?) throws -> ReferenceCore.ChallengeStore? {
        last = nil
        return try ownerID.map { try history($0) }
    }

    func transaction<Result>(ownerID: UUID, _ operation: (inout ReferenceCore.ChallengeStore) throws -> Result) throws -> (ReferenceCore.ChallengeStore, Result) {
        var store = try history(ownerID)
        let result = try operation(&store)
        remember(store, ownerID)
        return (store, result)
    }

    func removeAccountData(ownerID: UUID) throws {
        last = nil
        try ReferenceSyncKit.TrackerModel.removeAccountFiles(ownerID: ownerID, in: [directory])
    }
}

@MainActor private func oldText(_ schedule: ReferenceCore.Challenge.ExtraSchedule) -> String {
    switch schedule {
    case .once: "once"
    case .weekdays(let days): "weekdays \(days.sorted())"
    case .every(let interval): "every \(interval)"
    }
}

@MainActor private func oldText(_ targets: ReferenceCore.Challenge.Targets) -> String {
    let slots = ReferenceCore.Challenge.TargetSlot.allCases.map { slot -> String in
        let target = targets[slot]
        return "\(slot.rawValue)=\(target.name)/\(target.amount.map(String.init) ?? "-")/\(target.unit?.rawValue ?? "-")/\(target.icon ?? "-")"
    }
    return "water \(targets.water.goal)/\(targets.water.glass) " + slots.joined(separator: " ")
}

/// Everything the model publishes to the app, as text.
@MainActor private func oldState(_ model: ReferenceSyncKit.TrackerModel) -> [String] {
    var lines: [String] = []
    func add(_ name: String, _ value: Any?) { lines.append("\(name): \(value.map { "\($0)" } ?? "-")") }
    add("owner", model.ownerID)
    add("store", model.store == nil ? "none" : "open")
    add("challenge", model.challenge.map { Canon.text($0) })
    add("settings", model.store?.record.map { Canon.text($0) })
    add("waiting", model.store.map { Canon.text($0.pending) })
    add("waiting count", model.store?.pendingCount)
    add("clock warning", model.store?.hasClockWarning)
    add("sync state", model.syncState)
    add("footer", model.syncState.footerText)
    add("plain", model.syncState.plainText(on: .iPhone))
    add("clock text", model.syncState.clockWarningText(on: .iPhone))
    add("status", model.syncStatus)
    add("skipped", model.skippedRows)
    add("skipped notice", model.skippedNotice)
    add("sync error", model.syncError)
    add("last sync", model.lastSync?.timeIntervalSince1970)
    add("retry after", model.retryAfter?.timeIntervalSince1970)
    add("flags", [model.syncActive, model.isSyncing, model.setupChecked, model.canStartChallenge,
                  model.isEditingHistory, model.canEdit, model.canUndo, model.canAddExtra])
    add("error", model.errorMessage)
    add("celebration", model.celebration.map { "\($0.kind.rawValue) \($0.started.timeIntervalSince1970)" })
    add("now", model.now.timeIntervalSince1970)
    add("selected", model.selectedDay.timeIntervalSince1970)
    add("today", model.today.timeIntervalSince1970)
    add("day number", model.dayNumber)
    add("zone", model.dates.timeZone.identifier)
    if let summary = model.summary {
        add("day", "\(summary.status.rawValue) \(summary.waterMillilitres) ml \(summary.waterComplete) \(summary.isComplete) \(summary.diet.rawValue)")
        add("day interval", "\(summary.interval.start.timeIntervalSince1970) \(summary.interval.duration)")
        add("pours", summary.activePours.map { "\($0.id) \($0.millilitres)" })
        add("habits", summary.completedHabits.map(\.rawValue).sorted())
        add("day targets", oldText(summary.targets))
        add("day extras", summary.extras.map { "\($0.id) \($0.title) \(summary.completedExtras.contains($0.id)) \(summary.isLate($0))" })
        add("extras done", "\(summary.extrasDone)/\(summary.extrasTotal) \(summary.allExtrasDone)")
    }
    if let streaks = model.streaks {
        add("streaks", "\(streaks.current) \(streaks.best) \(streaks.milestones.map(\.timeIntervalSince1970))")
    }
    add("entries of the day", model.history.map(\.id))
    add("open extras", model.activeExtras.map {
        "\($0.id) \($0.title) \(oldText($0.schedule)) \($0.firstDay.timeIntervalSince1970) \($0.completedOn?.timeIntervalSince1970 ?? -1) \($0.archivedFrom?.timeIntervalSince1970 ?? -1)"
    })
    add("targets", oldText(model.todayTargets))
    if let reminders = model.reminders {
        add("reminders", "\(reminders.scheduledDates.map(\.timeIntervalSince1970)) \(reminders.permission) \(reminders.timeZone.identifier) \(reminders.errorMessage ?? "-")")
        add("reminders status", reminders.status)
    }
    return lines
}

@MainActor private func oldApply(_ tap: Tap, to model: ReferenceSyncKit.TrackerModel, in world: World) {
    func answered(_ reason: String?) { world.answers.append("answered: \(reason ?? "saved")") }
    switch tap {
    case .start: model.startChallenge(on: world.challengeStart, timeZone: world.zone)
    case .glass: model.addWater()
    case .water(let amount): model.addWater(amount)
    case .custom(let text): model.addCustomWater(text)
    case .undo: model.undoWater()
    case .habit(let name): model.toggle(.init(rawValue: name)!)
    case .diet(let state): model.setDiet(.init(rawValue: state)!)
    case .addExtra(let title, let weekdays, let every):
        answered(model.addExtra(title, schedule: .init(weekdays: weekdays, every: every) ?? .once))
    case .toggleExtra(let index):
        if let extra = model.summary?.extras[safe: index] { model.toggleExtra(extra.id) }
    case .archiveExtra(let index):
        if let extra = model.activeExtras[safe: index] { answered(model.archiveExtra(extra.id)) }
    case .renameExtra(let index, let title):
        if let extra = model.activeExtras[safe: index] { answered(model.renameExtra(extra.id, to: title)) }
    case .scheduleExtra(let index, let weekdays, let every):
        if let extra = model.activeExtras[safe: index], let schedule = ReferenceCore.Challenge.ExtraSchedule(weekdays: weekdays, every: every) {
            answered(model.scheduleExtra(extra.id, schedule))
        }
    case .waterGoal(let goal, let glass):
        var targets = model.todayTargets
        targets.water = .init(goal: goal, glass: glass)
        answered(model.setTargets(targets))
    case .target(let slot, let name, let minutes):
        var targets = model.todayTargets
        targets[.init(rawValue: slot)!] = .init(name: name, amount: minutes, unit: minutes == nil ? nil : .minutes)
        answered(model.setTargets(targets))
    case .showDay(let back): model.selectHistoryDay(model.today.addingTimeInterval(Double(-back) * 86_400 + 43_200))
    case .edit: model.enableCorrections()
    case .today: model.showToday()
    case .refresh: model.refresh()
    case .reload: model.reload()
    case .dismiss: model.dismissError()
    }
}

/// Counts how often the model tells its observers that the store has changed.
@MainActor private final class OldWatcher {
    private(set) var count = 0
    private let model: ReferenceSyncKit.TrackerModel

    init(_ model: ReferenceSyncKit.TrackerModel) {
        self.model = model
        watch()
    }

    private func watch() {
        withObservationTracking { _ = model.store } onChange: { [weak self] in
            Task { @MainActor in
                self?.count += 1
                self?.watch()
            }
        }
    }
}

/// A world run by the code at c419efb.
@MainActor func makeOldWorld(owner: UUID, clock: TestClock, access: AccessKind) -> World {
    let world = World(owner: owner, clock: clock)
    let store: (any ReferenceSyncKit.TrackerStoreAccess)? = access == .none ? nil
        : OldAccess(directory: world.directory, remembers: access == .remembering)
    let model = ReferenceSyncKit.TrackerModel(directory: world.directory, clock: { clock.now }, access: store)
    let suite = "sync-equivalence-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    let reminders = ReferenceSyncKit.WaterReminderController(defaults: defaults, center: OldCentre(world.centre), wording: .iPhone,
                                                             policy: .queued, clock: { clock.now })
    model.reminders = reminders
    reminders.update(.init(enabled: true, intervalMinutes: 120))
    model.configureSync(OldTransport(world.server))
    world.activate = { model.activate(ownerID: $0) }
    world.tap = { [unowned world] in oldApply($0, to: model, in: world) }
    world.sync = { await model.sync(force: $0) }
    world.settle = {
        await reminders.settle()
        defaults.removePersistentDomain(forName: suite)
    }
    world.state = { oldState(model) }
    let watcher = OldWatcher(model)
    world.publications = { watcher.count }
    return world
}
