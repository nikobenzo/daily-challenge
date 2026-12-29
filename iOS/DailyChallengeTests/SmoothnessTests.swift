import ChallengeCore
import ChallengeSyncKit
import Foundation
import Testing
@testable import Daily_Challenge

// What keeps the app smooth, pinned as counts (docs/ios-performance.md). Nothing here reads a
// clock: a count that grows is a cause coming back, whatever the machine.

private final class Count: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func add() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}

/// One phone on the storage the real app uses, in a folder of its own, counting what it asks of
/// the widgets.
@MainActor private final class Phone {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("smooth-\(UUID().uuidString)")
    let shared: PhoneSharedStore
    let tracker: TrackerModel
    let widgetReloads = Count()
    /// An earlier state of the history file, for the writer that puts one back.
    var olderHistory: Data?

    init(owner: UUID) {
        shared = PhoneSharedStore(root: directory.appendingPathComponent("group"))
        tracker = TrackerModel(directory: directory, clock: { PhoneFixtures.now }, access: shared)
        shared.onCommitted = { [widgetReloads] in widgetReloads.add() }
        tracker.activate(ownerID: owner)
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }
}

@MainActor private func server() -> FixtureServer {
    let server = FixtureServer()
    server.delay = .zero
    return server
}

@Test @MainActor func aTickReloadsTheWidgetsOnceAndASyncWithNothingNewReloadsNone() async throws {
    let phone = Phone(owner: UUID()); defer { phone.remove() }
    phone.tracker.startChallenge(on: PhoneFixtures.now, timeZone: PhoneFixtures.zone)
    // Not automatic: the test asks for each sync, so nothing here depends on timing.
    phone.tracker.configureSync(server())
    await phone.tracker.sync(force: true)
    let before = phone.widgetReloads.value

    phone.tracker.toggle(.walk)
    #expect(phone.widgetReloads.value == before + 1)

    // The sync uploads the tick and hears it back: four transactions, nothing new to draw.
    await phone.tracker.sync(force: true)
    #expect(phone.tracker.syncError == nil && phone.tracker.store?.pendingCount == 0)
    #expect(phone.widgetReloads.value == before + 1)
    await phone.tracker.sync(force: true)
    phone.tracker.reload()
    #expect(phone.widgetReloads.value == before + 1)

    phone.tracker.addWater()
    phone.tracker.undoWater()
    #expect(phone.widgetReloads.value == before + 3)
}

@Test @MainActor func anEntryFromAnotherDeviceReloadsTheWidgetsOnce() async throws {
    let owner = UUID(), remote = server()
    let phone = Phone(owner: owner), other = Phone(owner: owner); defer { phone.remove(); other.remove() }
    phone.tracker.startChallenge(on: PhoneFixtures.now, timeZone: PhoneFixtures.zone)
    phone.tracker.configureSync(remote)
    other.tracker.configureSync(remote)
    await phone.tracker.sync(force: true)
    await other.tracker.sync(force: true)
    #expect(other.tracker.challenge != nil)
    other.tracker.addWater()
    await other.tracker.sync(force: true)
    let before = phone.widgetReloads.value

    await phone.tracker.sync(force: true)
    #expect(phone.tracker.summary?.waterMillilitres == 450)
    #expect(phone.widgetReloads.value == before + 1)
}

@Test @MainActor func startingAChallengeAndChangingAccountReloadTheWidgets() throws {
    let owner = UUID()
    let phone = Phone(owner: owner); defer { phone.remove() }
    let opened = phone.widgetReloads.value
    #expect(opened == 1)
    phone.tracker.startChallenge(on: PhoneFixtures.now, timeZone: PhoneFixtures.zone)
    #expect(phone.widgetReloads.value == opened + 1)
    phone.tracker.activate(ownerID: nil)
    #expect(phone.widgetReloads.value == opened + 2)
    phone.tracker.activate(ownerID: owner)
    #expect(phone.widgetReloads.value == opened + 3)
}

@Test @MainActor func theHistoryIsReadFromDiskOnceUntilAnotherWriterChangesIt() async throws {
    let phone = Phone(owner: UUID()); defer { phone.remove() }
    phone.tracker.startChallenge(on: PhoneFixtures.now, timeZone: PhoneFixtures.zone)
    phone.tracker.configureSync(server())
    await phone.tracker.sync(force: true)
    let reads = phone.shared.historyReads

    // Ticks, pours, the sync that uploads them and a return to the foreground: each used to read
    // and decode the whole history again, ten times for one tick and its sync.
    phone.tracker.toggle(.walk)
    phone.tracker.addWater()
    await phone.tracker.sync(force: true)
    phone.tracker.reload()
    #expect(phone.tracker.syncError == nil && phone.tracker.store?.pendingCount == 0)
    #expect(phone.shared.historyReads == reads)

    // The widgets' process saves a pour: the file is another file now, and is read once more.
    let widget = PhoneSharedStore(root: phone.directory.appendingPathComponent("group"))
    let account = try #require(widget.readActive()?.0)
    _ = try widget.transaction(account: account) { try $0.record(.pour(250), on: PhoneFixtures.now, at: PhoneFixtures.now) }
    phone.tracker.toggle(.workout)
    #expect(phone.shared.historyReads == reads + 1)
    #expect(phone.tracker.summary?.waterMillilitres == 700)
    #expect(phone.tracker.summary?.completedHabits == [.walk, .workout])
    // Both writers' entries are in the file a fresh accessor reads.
    let saved = try #require(PhoneSharedStore(root: phone.directory.appendingPathComponent("group")).readActive()?.1.challenge)
    #expect(saved.allActivities.count == phone.tracker.challenge?.allActivities.count)
    #expect(saved.summary(on: PhoneFixtures.now, asOf: PhoneFixtures.now).waterMillilitres == 700)
}

@Test @MainActor func aHistoryChangedInPlaceOrPutBackIsReadAgain() throws {
    let phone = Phone(owner: UUID()); defer { phone.remove() }
    phone.tracker.startChallenge(on: PhoneFixtures.now, timeZone: PhoneFixtures.zone)
    phone.tracker.addWater()
    let file = phone.directory.appendingPathComponent("group/challenge-\(phone.tracker.ownerID!.uuidString.lowercased()).json")
    let one = try Data(contentsOf: file)
    phone.tracker.addWater()
    #expect(phone.tracker.summary?.waterMillilitres == 900)
    // Written into the same file, not replacing it (a restore, a tool): the older history is back.
    let handle = try FileHandle(forWritingTo: file)
    try handle.truncate(atOffset: 0)
    try handle.write(contentsOf: one)
    try handle.close()
    phone.tracker.reload()
    #expect(phone.tracker.summary?.waterMillilitres == 450)
    phone.tracker.addWater()
    #expect(phone.tracker.summary?.waterMillilitres == 900)
    #expect(try PhoneSharedStore(root: phone.directory.appendingPathComponent("group")).readActive()?.1
        .challenge?.summary(on: PhoneFixtures.now, asOf: PhoneFixtures.now).waterMillilitres == 900)
}

// MARK: Who else writes the history
//
// The app keeps the history it last read or wrote and reads the file again only when the file is
// another file or was written into. A copy that stayed in use after someone else had saved would
// write over their entry. Everything that can write the file besides the app's own accessor is
// here, each followed at once by each kind of save the app makes: the other writer's change must
// be in the file after the app's save, and in what the app shows.

/// A writer that is not the app's own accessor.
private enum OtherWriter: String, CaseIterable {
    /// The widgets' process: a button's intent, through the recorder the intents use.
    case widgetPour, widgetUndo, widgetTick, widgetDiet, widgetExtra
    /// Another accessor in the app's own process.
    case secondAccessor
    /// The file replaced by one of the same size, with the same modification time.
    case replacedSameSizeAndTime
    /// Written into in place: an older, shorter history put back.
    case inPlaceShorter
    /// Written into in place with one amount changed: the same size, the modification time put back.
    case inPlaceSameSizeAndTime

    var addsAnEntry: Bool {
        switch self {
        case .replacedSameSizeAndTime, .inPlaceShorter, .inPlaceSameSizeAndTime: false
        default: true
        }
    }
}

/// What the app does next: each is a read of the history followed by a save.
private enum NextSave: String, CaseIterable {
    case tick, glass, undo, extra, goals, reloadThenTick, sync
}

/// The history as a new process reads it from the file.
@MainActor private func onDisk(_ phone: Phone) throws -> [UUID: Challenge.Activity] {
    let store = try ChallengeStore(ownerID: try #require(phone.tracker.ownerID), directory: phone.group)
    return Dictionary(uniqueKeysWithValues: (store.challenge?.allActivities ?? []).map { ($0.id, $0) })
}

private extension Phone {
    var group: URL { directory.appendingPathComponent("group") }
    var file: URL { group.appendingPathComponent("challenge-\(tracker.ownerID!.uuidString.lowercased()).json") }
    var inMemory: [UUID: Challenge.Activity] {
        Dictionary(uniqueKeysWithValues: (tracker.challenge?.allActivities ?? []).map { ($0.id, $0) })
    }

    /// A day with something of everything in it, saved by the app.
    func liveADay() -> UUID {
        tracker.startChallenge(on: PhoneFixtures.now, timeZone: PhoneFixtures.zone)
        #expect(tracker.addExtra("Call home") == nil)
        tracker.addWater()
        tracker.addWater(777)
        tracker.toggle(.workout)
        return tracker.activeExtras[0].id
    }

    /// The other writer saves. Says which entries it added.
    func write(_ writer: OtherWriter, extra: UUID, mustSave: Bool = true) throws -> Set<UUID> {
        let before = Set(try onDisk(self).keys)
        let other = PhoneSharedStore(root: group)
        let account = try #require(other.readActive()?.0)
        let binding = WidgetActionBinding(generation: account.generation, challengeID: try #require(account.challengeID))
        func widget(_ action: WidgetActionRequest.Action) throws {
            let recorder = WidgetActionRecorder(store: other, clock: { PhoneFixtures.now })
            guard case .recorded = try recorder.perform(WidgetActionRequest(action, binding: binding)) else {
                if mustSave { Issue.record("the widget's \(writer.rawValue) was not saved") }
                return
            }
        }
        var was = stat()
        #expect(stat(file.path, &was) == 0)
        switch writer {
        case .widgetPour: try widget(.pour)
        case .widgetUndo: try widget(.undoPour)
        case .widgetTick: try widget(.toggleHabit(.walk))
        case .widgetDiet: try widget(.toggleDiet)
        case .widgetExtra: try widget(.toggleExtra(extra))
        case .secondAccessor:
            _ = try other.transaction(account: account) { try $0.record(.pour(250), on: PhoneFixtures.now, at: PhoneFixtures.now) }
        case .replacedSameSizeAndTime, .inPlaceSameSizeAndTime:
            // The 777 ml glass becomes 666 ml: the same number of bytes. (Found by what is written
            // around the amount; three sevens alone can also turn up in an entry's identifier.)
            let text = try #require(String(data: try Data(contentsOf: file), encoding: .utf8))
            let glass = try #require(text.firstRange(of: /"_0"\s*:\s*777\b/))
            #expect(text.ranges(of: /"_0"\s*:\s*777\b/).count == 1)
            let changed = Data(text.replacingCharacters(in: glass, with: text[glass].replacingOccurrences(of: "777", with: "666")).utf8)
            if writer == .replacedSameSizeAndTime {
                try changed.write(to: file, options: .atomic)
            } else {
                let handle = try FileHandle(forWritingTo: file)
                try handle.write(contentsOf: changed)
                try handle.close()
            }
            // The modification time is put back to the nanosecond, and the permissions are a save's.
            var times = [was.st_atimespec, was.st_mtimespec]
            #expect(utimensat(AT_FDCWD, file.path, &times, 0) == 0)
            #expect(chmod(file.path, 0o600) == 0)
            var now = stat()
            #expect(stat(file.path, &now) == 0)
            #expect(now.st_size == was.st_size && now.st_mtimespec.tv_sec == was.st_mtimespec.tv_sec
                && now.st_mtimespec.tv_nsec == was.st_mtimespec.tv_nsec)
            // In place it is the same file still; replaced, it is another.
            #expect((now.st_ino == was.st_ino) == (writer == .inPlaceSameSizeAndTime))
        case .inPlaceShorter:
            let older = try #require(olderHistory)
            guard older.count < Int(was.st_size) else { return [] }
            let handle = try FileHandle(forWritingTo: file)
            try handle.truncate(atOffset: 0)
            try handle.write(contentsOf: older)
            try handle.close()
        }
        return Set(try onDisk(self).keys).subtracting(before)
    }
}

@Test @MainActor func everyOtherWriterOfTheHistoryIsSeenBeforeTheAppsNextSave() async throws {
    for writer in OtherWriter.allCases {
        for next in NextSave.allCases {
            // A history put back, or changed where it stands, no longer agrees with the server's
            // copy of the same entries; what a sync makes of that is the sync's own matter.
            if next == .sync, !writer.addsAnEntry { continue }
            let phone = Phone(owner: UUID()); defer { phone.remove() }
            let remote = server()
            let extra = phone.liveADay()
            phone.olderHistory = try Data(contentsOf: phone.file)
            phone.tracker.addWater(300)
            if next == .sync {
                phone.tracker.configureSync(remote)
                await phone.tracker.sync(force: true)
                #expect(phone.tracker.syncError == nil && phone.tracker.store?.pendingCount == 0)
            }
            let reads = phone.shared.historyReads
            let comment = Comment(rawValue: "\(writer.rawValue), then \(next.rawValue)")

            let added = try phone.write(writer, extra: extra)
            #expect(added.count == (writer.addsAnEntry ? 1 : 0), comment)
            let theirs = try onDisk(phone)
            #expect(phone.inMemory != theirs, "the app has not looked yet: \(comment)")

            switch next {
            case .tick: phone.tracker.toggle(.bibleReading)
            case .glass: phone.tracker.addWater()
            case .undo: phone.tracker.undoWater()
            case .extra: phone.tracker.toggleExtra(extra)
            case .goals:
                var targets = phone.tracker.todayTargets
                targets.water = Challenge.WaterTarget(goal: 3_500, glass: 300)
                #expect(phone.tracker.setTargets(targets) == nil, comment)
            case .reloadThenTick:
                phone.tracker.reload()
                #expect(phone.inMemory == theirs, comment)
                phone.tracker.toggle(.bibleReading)
            case .sync:
                await phone.tracker.sync(force: true)
                #expect(phone.tracker.syncError == nil && phone.tracker.store?.pendingCount == 0, comment)
                // The other writer's entry went up with the app's sync.
                #expect(added.allSatisfy { remote.events[$0] != nil }, comment)
            }

            // The file was read again, once, before the app saved.
            #expect(phone.shared.historyReads == reads + 1, comment)
            let after = try onDisk(phone)
            // Everything the other writer left is still there, as they left it ...
            for (id, activity) in theirs { #expect(after[id] == activity, comment) }
            // ... with what the app added, and nothing they had taken away.
            #expect(after.count == theirs.count + (next == .sync ? 0 : 1), comment)
            // And the app shows what the file holds.
            #expect(phone.inMemory == after, comment)
            #expect(phone.tracker.errorMessage == nil, comment)
        }
    }
}

@Test @MainActor func anAccountOpenedByASecondAccessorStopsTheFirstRatherThanLettingItSaveAStaleCopy() throws {
    // Two accessors cannot both hold the account: opening it again publishes a new generation,
    // and the first is refused, and reads afresh once it has opened the account again (as the app
    // does when its session changes).
    let phone = Phone(owner: UUID()); defer { phone.remove() }
    _ = phone.liveADay()
    let owner = try #require(phone.tracker.ownerID)
    let second = PhoneSharedStore(root: phone.group)
    _ = try second.activate(ownerID: owner)
    _ = try second.transaction(ownerID: owner) { try $0.record(.pour(250), on: PhoneFixtures.now, at: PhoneFixtures.now) }
    let theirs = try onDisk(phone)

    phone.tracker.addWater()
    #expect(phone.tracker.errorMessage != nil)
    #expect(try onDisk(phone) == theirs)
    phone.tracker.activate(ownerID: nil)
    phone.tracker.activate(ownerID: owner)
    #expect(phone.tracker.errorMessage == nil && phone.inMemory == theirs)
    phone.tracker.addWater()
    let after = try onDisk(phone)
    #expect(after.count == theirs.count + 1 && phone.inMemory == after)
    for (id, activity) in theirs { #expect(after[id] == activity) }
}

/// Numbers that are the same for the same seed, on any machine.
private struct Dice {
    private var state: UInt64
    init(_ seed: UInt64) {
        state = seed
        state = next() ^ 0x1234_5678_9ABC_DEF1
    }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func pick<T>(_ from: [T]) -> T { from[Int(next() % UInt64(from.count))] }
}

@Test @MainActor func inAnyOrderOfWritersTheAppNeverSavesOverSomeoneElsesEntry() async throws {
    var appSaves = 0, otherSaves = 0, syncs = 0
    for seed in 0..<40 as Range<UInt64> {
        var dice = Dice(seed)
        let phone = Phone(owner: UUID()); defer { phone.remove() }
        let remote = server()
        let extra = phone.liveADay()
        phone.olderHistory = try Data(contentsOf: phone.file)
        // Odd stories sync too; even ones also have the file put back or changed where it stands
        // (which a server's copy of the same entries would contradict).
        let syncing = seed % 2 == 1
        if syncing { phone.tracker.configureSync(remote) }
        let writers = OtherWriter.allCases.filter { $0.addsAnEntry || (!syncing && $0 != .inPlaceSameSizeAndTime
                                                                     && $0 != .replacedSameSizeAndTime) }
        let saves = NextSave.allCases.filter { syncing || $0 != .sync }
        var goal = 3_000

        for step in 0..<40 {
            let comment = Comment(rawValue: "seed \(seed), step \(step)")
            if dice.next() % 5 < 2 {
                let writer = dice.pick(writers)
                // A widget's button may find nothing to do (no glass to take back); that is no save.
                _ = try? phone.write(writer, extra: extra, mustSave: false)
                // Now and then the history that is put back next time is this one.
                if dice.next() % 3 == 0 { phone.olderHistory = try Data(contentsOf: phone.file) }
                otherSaves += 1
                continue
            }
            let before = try onDisk(phone)
            let save = dice.pick(saves)
            switch save {
            case .tick: phone.tracker.toggle(dice.pick(Challenge.Habit.allCases))
            case .glass: phone.tracker.addWater()
            case .undo: phone.tracker.undoWater()
            case .extra: phone.tracker.toggleExtra(extra)
            case .goals:
                goal += 100
                var targets = phone.tracker.todayTargets
                targets.water = Challenge.WaterTarget(goal: goal, glass: 300)
                _ = phone.tracker.setTargets(targets)
            case .reloadThenTick:
                phone.tracker.reload()
                #expect(phone.inMemory == before, comment)
                phone.tracker.toggle(.walk)
            case .sync:
                await phone.tracker.sync(force: true)
                #expect(phone.tracker.syncError == nil, comment)
                syncs += 1
            }
            appSaves += 1
            let after = try onDisk(phone)
            // Nothing that was in the file is gone or different, whoever put it there.
            for (id, activity) in before where after[id] != activity {
                Issue.record("\(comment): \(save.rawValue) lost or changed an entry that was in the file")
            }
            #expect(after.count - before.count <= 1, comment)
            #expect(phone.inMemory == after, comment)
        }
    }
    // The stories did what they are about.
    #expect(appSaves > 600 && otherSaves > 400 && syncs > 50)
    print("SMOOTH-WRITERS \(appSaves) saves by the app, \(syncs) of them syncs, among \(otherSaves) by other writers")
}

// MARK: What makes a widget draw again
//
// The app asks the widgets to reload when the challenge or the number of entries changed. Every
// way the app can change what a widget shows has to change one of the two. Here the widgets'
// own timeline is worked out from the file after each thing the app can do: whenever it differs
// from the one before, a reload was asked for; when it does not, none was.

/// Everything a widget draws from, as the widgets' process reads it now.
@MainActor private func widgetPicture(_ phone: Phone) -> String {
    let provider = ChallengeWidgetProvider(store: PhoneSharedStore(root: phone.group), clock: { PhoneFixtures.now })
    return provider.entries(now: PhoneFixtures.now).map { entry in
        var parts = ["\(entry.date.timeIntervalSince1970)", entry.state.rawValue, "\(entry.dayNumber ?? -1)", "\(entry.streak)",
                     entry.dateLabel, entry.binding.map { "\($0.generation) \($0.challengeID)" } ?? "no buttons"]
        if let summary = entry.summary {
            parts += ["\(summary.interval)", "\(summary.activePours)", summary.completedHabits.map(\.rawValue).sorted().joined(separator: ","),
                      "\(summary.diet)", "\(summary.status)", "\(summary.targets)", "\(summary.extras)",
                      summary.completedExtras.map(\.uuidString).sorted().joined(separator: ",")]
        }
        return parts.joined(separator: " | ")
    }.joined(separator: "\n")
}

@Test @MainActor func everythingTheAppCanChangeInAWidgetAsksTheWidgetsToReload() async throws {
    let owner = UUID(), remote = server()
    let phone = Phone(owner: owner), other = Phone(owner: owner); defer { phone.remove(); other.remove() }
    var shown = widgetPicture(phone)
    var reloads = phone.widgetReloads.value
    var changes = 0

    /// One thing the app does. `draws`: whether a widget shows something else afterwards.
    func does(_ name: String, draws: Bool, _ action: () async throws -> Void) async rethrows {
        try await action()
        let now = widgetPicture(phone)
        let asked = phone.widgetReloads.value - reloads
        #expect((now != shown) == draws, "\(name): \(draws ? "a widget shows something else" : "no widget shows anything else")")
        if now != shown {
            #expect(asked >= 1, "\(name) changed what a widget shows and asked for no reload")
            changes += 1
        } else {
            #expect(asked == 0, "\(name) changed nothing a widget shows and asked for \(asked) reloads")
        }
        shown = now
        reloads = phone.widgetReloads.value
    }
    func targets(_ change: (inout Challenge.Targets) -> Void) -> Challenge.Targets {
        var targets = phone.tracker.todayTargets
        change(&targets)
        return targets
    }

    #expect(shown.contains("signedOut") == false && shown.contains("noChallenge"))
    await does("starting the challenge", draws: true) {
        phone.tracker.startChallenge(on: PhoneFixtures.now, timeZone: PhoneFixtures.zone)
    }
    await does("a tick", draws: true) { phone.tracker.toggle(.walk) }
    await does("a tick taken back", draws: true) { phone.tracker.toggle(.walk) }
    await does("a glass", draws: true) { phone.tracker.addWater() }
    await does("a glass of another size", draws: true) { phone.tracker.addWater(300) }
    await does("an undo", draws: true) { phone.tracker.undoWater() }
    await does("the diet", draws: true) { phone.tracker.setDiet(.clean) }
    await does("a new extra", draws: true) { #expect(phone.tracker.addExtra("Call home") == nil) }
    let extra = try #require(phone.tracker.activeExtras.first?.id)
    await does("an extra ticked", draws: true) { phone.tracker.toggleExtra(extra) }
    await does("an extra unticked", draws: true) { phone.tracker.toggleExtra(extra) }
    await does("an extra renamed", draws: true) { #expect(phone.tracker.renameExtra(extra, to: "Call mum") == nil) }
    await does("an extra that repeats", draws: true) { #expect(phone.tracker.addExtra("Stretch", schedule: .every(2)) == nil) }
    await does("an extra put away", draws: true) { #expect(phone.tracker.archiveExtra(extra) == nil) }
    await does("another water goal", draws: true) {
        #expect(phone.tracker.setTargets(targets { $0.water = Challenge.WaterTarget(goal: 3_000, glass: 450) }) == nil)
    }
    await does("another glass size", draws: true) {
        #expect(phone.tracker.setTargets(targets { $0.water = Challenge.WaterTarget(goal: 3_000, glass: 250) }) == nil)
    }
    await does("another goal for a row", draws: true) {
        #expect(phone.tracker.setTargets(targets { $0.walk = Challenge.Target(name: "Run", amount: 30, unit: .minutes) }) == nil)
    }
    await does("the same goals saved again", draws: false) { #expect(phone.tracker.setTargets(phone.tracker.todayTargets) == nil) }

    // The server: the first sync uploads everything (nothing new to draw), and so does every
    // sync that brings nothing.
    phone.tracker.configureSync(remote)
    other.tracker.configureSync(remote)
    await does("the sync that uploads the day", draws: false) { await phone.tracker.sync(force: true) }
    #expect(phone.tracker.syncError == nil && phone.tracker.store?.pendingCount == 0)
    await does("a sync that brings nothing", draws: false) { await phone.tracker.sync(force: true) }
    await does("coming back to the app", draws: false) {
        phone.tracker.reload()
        phone.tracker.refresh()
    }
    // Another device's glass, tick, goal and extra arrive.
    await other.tracker.sync(force: true)
    #expect(other.tracker.challenge != nil)
    other.tracker.addWater()
    await other.tracker.sync(force: true)
    await does("another device's glass arriving", draws: true) { await phone.tracker.sync(force: true) }
    other.tracker.toggle(.workout)
    await other.tracker.sync(force: true)
    await does("another device's tick arriving", draws: true) { await phone.tracker.sync(force: true) }
    // A row this phone never changed, so that the other device's goal is the one in force
    // (both devices' clocks stand at the same instant here).
    var theirs = other.tracker.todayTargets
    theirs.workout = Challenge.Target(name: "Gym", amount: 60, unit: .minutes)
    #expect(other.tracker.setTargets(theirs) == nil)
    await other.tracker.sync(force: true)
    await does("another device's goal arriving", draws: true) { await phone.tracker.sync(force: true) }
    #expect(other.tracker.addExtra("Read") == nil)
    await other.tracker.sync(force: true)
    await does("another device's extra arriving", draws: true) { await phone.tracker.sync(force: true) }

    // The account: out, in again, and deleted.
    await does("signing out", draws: true) { phone.tracker.activate(ownerID: nil) }
    #expect(shown.contains("signedOut"))
    await does("signing in again", draws: true) { phone.tracker.activate(ownerID: owner) }
    try await does("the account deleted", draws: true) { try phone.tracker.removeLocalData(ownerID: owner) }
    // Starting again: another account's challenge on the same phone.
    let again = UUID()
    await does("another account signing in", draws: true) { phone.tracker.activate(ownerID: again) }
    // Setup waits for the server to say that the account has no challenge yet.
    await does("the server check before setup", draws: false) { await phone.tracker.sync(force: true) }
    #expect(phone.tracker.canStartChallenge && phone.tracker.challenge == nil)
    await does("starting again", draws: true) {
        phone.tracker.startChallenge(on: PhoneFixtures.now, timeZone: PhoneFixtures.zone)
    }
    #expect(phone.tracker.challenge != nil)
    // A phone that signs in to an account whose challenge is on the server takes it over.
    let third = Phone(owner: owner); defer { third.remove() }
    #expect(third.tracker.challenge == nil)
    let opened = third.widgetReloads.value, empty = widgetPicture(third)
    third.tracker.configureSync(remote)
    await third.tracker.sync(force: true)
    #expect(third.tracker.challenge != nil && widgetPicture(third) != empty)
    #expect(third.widgetReloads.value > opened)
    #expect(changes == 25)
}
