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

/// The app's store, watched at every use. Every transaction used to end by replacing the small
/// file that publishes the account and flushing it and the folder; that flush of the folder is
/// what carries a history saved a moment before to the disk. It may be left out only when there
/// is nothing to carry. So after each use, either the published account was replaced (it is never
/// replaced without its two flushes), or the folder holds exactly the files it held when this
/// accessor last flushed: anything else is a save left without its flush, and fails the test that
/// was running. The folder is read here with `stat`, not through the store.
private final class WatchedStore: TrackerStoreAccess, @unchecked Sendable {
    private let store: PhoneSharedStore
    private let folder: URL
    /// The folder, without the published account, as it was when this accessor last flushed it.
    private var flushed: [String: [Int]]?
    private(set) var uses = 0
    private(set) var flushes = 0
    /// Flushes with nothing to carry: the folder as at the last flush, the same account.
    private(set) var flushesForNothing = 0

    init(_ store: PhoneSharedStore, folder: URL) {
        self.store = store
        self.folder = folder
    }

    private var account: URL { folder.appendingPathComponent("active-account.json") }

    /// Which file each name leads to, born when, with its size and the time it was last written.
    private func listing() -> [String: [Int]] {
        var found: [String: [Int]] = [:]
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name != "shared.lock" {
            var status = stat()
            guard stat(folder.appendingPathComponent(name).path, &status) == 0 else { continue }
            found[name] = [Int(status.st_ino), Int(status.st_size), status.st_mtimespec.tv_sec, status.st_mtimespec.tv_nsec,
                           status.st_birthtimespec.tv_sec, status.st_birthtimespec.tv_nsec]
        }
        return found
    }

    func transaction<Result>(ownerID: UUID, _ operation: (inout ChallengeStore) throws -> Result) throws -> (ChallengeStore, Result) {
        let before = listing(), published = try? Data(contentsOf: account)
        let result = try store.transaction(ownerID: ownerID, operation)
        uses += 1
        var holds = listing()
        let replaced = holds[account.lastPathComponent] != before[account.lastPathComponent]
        holds[account.lastPathComponent] = nil
        if replaced {
            flushes += 1
            if holds == flushed, (try? Data(contentsOf: account)) == published { flushesForNothing += 1 }
            flushed = holds
        } else if holds != flushed {
            let names = Set(holds.keys).union(flushed?.keys ?? [:].keys).filter { holds[$0] != flushed?[$0] }.sorted()
            Issue.record("A use of the store ended without a flush, though these were saved since the last one: \(names)")
        }
        return result
    }

    func activate(ownerID: UUID?) throws -> ChallengeStore? {
        flushed = nil
        let opened = try store.activate(ownerID: ownerID)
        // Opening an account ends with the published account replaced and flushed.
        if ownerID != nil {
            var holds = listing()
            holds[account.lastPathComponent] = nil
            flushed = holds
        }
        return opened
    }

    func observeCompletion(ownerID: UUID, now: Date, localCompletionDay: Date?, localExtrasDay: Date?) throws -> CompletionCelebration? {
        try store.observeCompletion(ownerID: ownerID, now: now, localCompletionDay: localCompletionDay, localExtrasDay: localExtrasDay)
    }

    func removeAccountData(ownerID: UUID) throws {
        flushed = nil
        try store.removeAccountData(ownerID: ownerID)
    }
}

/// One phone on the storage the real app uses, in a folder of its own, counting what it asks of
/// the widgets.
@MainActor private final class Phone {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("smooth-\(UUID().uuidString)")
    let shared: PhoneSharedStore
    /// `shared` as the tracker uses it, watched for a save left without its flush.
    let watch: WatchedStore
    let tracker: TrackerModel
    let widgetReloads = Count()
    /// An earlier state of the history file, for the writer that puts one back.
    var olderHistory: Data?

    init(owner: UUID) {
        shared = PhoneSharedStore(root: directory.appendingPathComponent("group"))
        watch = WatchedStore(shared, folder: directory.appendingPathComponent("group"))
        tracker = TrackerModel(directory: directory, clock: { PhoneFixtures.now }, access: watch)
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

// MARK: Nothing new, nothing written

/// Which file each name in the phone's shared folder leads to, with its size and the time it was
/// last written. (Not the time its permissions were last set: they are set again in every use.)
@MainActor private func files(_ phone: Phone) throws -> [String: [Int]] {
    var found: [String: [Int]] = [:]
    for file in try FileManager.default.contentsOfDirectory(at: phone.group, includingPropertiesForKeys: nil) {
        var status = stat()
        #expect(stat(file.path, &status) == 0)
        found[file.lastPathComponent] = [Int(status.st_ino), Int(status.st_size), status.st_mtimespec.tv_sec, status.st_mtimespec.tv_nsec]
    }
    return found
}

@Test @MainActor func aSyncThatBringsNothingWritesNoFileOnThePhone() async throws {
    let phone = Phone(owner: UUID()); defer { phone.remove() }
    phone.tracker.startChallenge(on: PhoneFixtures.now, timeZone: PhoneFixtures.zone)
    phone.tracker.addWater()
    phone.tracker.toggle(.walk)
    phone.tracker.configureSync(server())
    await phone.tracker.sync(force: true)
    #expect(phone.tracker.syncError == nil && phone.tracker.store?.pendingCount == 0)
    let history = phone.file.lastPathComponent, account = "active-account.json"
    let published = try #require(PhoneSharedStore(root: phone.group).readActive()?.0)
    let settled = try files(phone)
    #expect(settled[history] != nil && settled[account] != nil)
    let reads = phone.shared.historyReads

    // Syncs that bring nothing, a return to the app, the clock moving on: four uses of the store
    // for each sync, and not one file is written or replaced; the history, the published account
    // and the celebrations all stand as they stood.
    for _ in 0..<3 { await phone.tracker.sync(force: true) }
    phone.tracker.reload()
    phone.tracker.refresh()
    #expect(phone.tracker.syncError == nil)
    #expect(try files(phone) == settled)
    #expect(phone.shared.historyReads == reads)

    // A glass is saved in the tap that pours it: the history is another file at once. And, as
    // after every save before this work, the published account is put in place again behind it,
    // saying what it said: that write ends with the flush of the folder, which is what carries
    // the glass to the disk. Nothing else in the folder is touched.
    phone.tracker.addWater()
    let poured = try files(phone)
    #expect(poured[history] != settled[history] && poured[account] != settled[account])
    #expect(poured.filter { $0.key != history && $0.key != account } == settled.filter { $0.key != history && $0.key != account })
    // The sync that uploads it saves once more (the glass is no longer waiting), flushed the same
    // way, and then nothing.
    await phone.tracker.sync(force: true)
    let uploaded = try files(phone)
    #expect(uploaded[history] != poured[history] && uploaded[account] != poured[account])
    await phone.tracker.sync(force: true)
    #expect(try files(phone) == uploaded)
    // What the widgets read is what was published, and their buttons still belong to it.
    #expect(try PhoneSharedStore(root: phone.group).readActive()?.0 == published)

    // The account is written when it changes: signing out, and signing in (a new generation).
    phone.tracker.activate(ownerID: nil)
    #expect(try files(phone)[account] != settled[account])
    #expect(try PhoneSharedStore(root: phone.group).readActive()?.0 == nil)
    phone.tracker.activate(ownerID: published.ownerID)
    let again = try #require(PhoneSharedStore(root: phone.group).readActive()?.0)
    #expect(again.generation != published.generation && again.challengeID == published.challengeID)
}

@Test @MainActor func aSaveIsFlushedInTheUseOfTheStoreThatMadeItAndNothingIsFlushedForNothing() async throws {
    let phone = Phone(owner: UUID()); defer { phone.remove() }
    var lines: [String] = []
    /// How often the app used the store during `action`, and how many of those uses flushed.
    func during(_ name: String, _ action: () async throws -> Void) async rethrows -> [Int] {
        let uses = phone.watch.uses, flushes = phone.watch.flushes
        try await action()
        let counted = [phone.watch.uses - uses, phone.watch.flushes - flushes]
        lines.append("\(name): \(counted[0]) uses, \(counted[1]) flushed")
        return counted
    }
    func saves(_ name: String, _ action: () async throws -> Void) async rethrows {
        let counted = try await during(name, action)
        #expect(counted == [1, 1], "\(name): one use of the store, flushed in that use")
    }
    func sync(_ name: String) async -> [Int] {
        let counted = await during(name) { await phone.tracker.sync(force: true) }
        #expect(phone.tracker.syncError == nil && phone.tracker.store?.pendingCount == 0, "\(name)")
        return counted
    }

    // Each save the app makes is one use of the store, flushed in that same use: in the tap.
    await saves("starting a challenge") { phone.tracker.startChallenge(on: PhoneFixtures.now, timeZone: PhoneFixtures.zone) }
    await saves("a tick") { phone.tracker.toggle(.walk) }
    await saves("a glass") { phone.tracker.addWater() }
    await saves("taking the glass back") { phone.tracker.undoWater() }
    await saves("an extra added") { _ = phone.tracker.addExtra("Call home") }
    let extra = try #require(phone.tracker.activeExtras.first?.id)
    await saves("the extra ticked") { phone.tracker.toggleExtra(extra) }
    var targets = phone.tracker.todayTargets
    targets.water = Challenge.WaterTarget(goal: 3_500, glass: 300)
    await saves("a new goal") { _ = phone.tracker.setTargets(targets) }
    #expect(phone.tracker.errorMessage == nil)
    // Looking again saves nothing and flushes nothing.
    let looked = await during("reading the history again") { phone.tracker.reload(); phone.tracker.refresh() }
    #expect(looked[1] == 0)

    phone.tracker.configureSync(server())
    // The first sync uploads all of it: the uses that save are flushed, the others are not.
    let first = await sync("the first sync, which uploads everything")
    #expect(first == [4, 1])
    // A sync that brings nothing: four uses of the store, nothing saved, nothing flushed.
    for round in 1...3 {
        let quiet = await sync("a sync that brings nothing (\(round))")
        #expect(quiet == [4, 0])
    }
    // A tick, and the sync that uploads it.
    await saves("a tick, later") { phone.tracker.toggle(.workout) }
    let upload = await sync("the sync that uploads that tick")
    #expect(upload == [4, 1])
    let settled = await sync("the sync after it")
    #expect(settled == [4, 0])

    // A widget's button saves in the widgets' process, which never flushed on its own: the app's
    // next use of the store carries it to the disk, as before, whatever that use is. (Two flushes
    // in this sync: its first use carries the widget's glass, and the use that marks the glass as
    // uploaded saves again.)
    #expect(try phone.write(.widgetPour, extra: extra).count == 1)
    let afterWidget = await sync("the sync after a widget's glass")
    #expect(afterWidget == [4, 2])
    let afterThat = await sync("the sync after that")
    #expect(afterThat == [4, 0])
    // The same for anything else that lands in the folder: here a file of someone else's.
    try Data("{}".utf8).write(to: phone.group.appendingPathComponent("someone-elses.json"), options: .atomic)
    let afterFile = await sync("the sync after another file appeared in the folder")
    #expect(afterFile == [4, 1])
    let last = await sync("the sync after that one")
    #expect(last == [4, 0])

    // Not once was a flush spent on a folder that held what it held at the last one.
    #expect(phone.watch.flushesForNothing == 0)
    print("SMOOTH-FLUSH " + lines.joined(separator: " | "))
}

@Test @MainActor func startingAChallengePublishesItForTheWidgetsAtOnce() throws {
    // The one transaction that changes the published account: the challenge it names.
    let phone = Phone(owner: UUID()); defer { phone.remove() }
    let empty = try #require(PhoneSharedStore(root: phone.group).readActive()?.0)
    #expect(empty.challengeID == nil)
    phone.tracker.startChallenge(on: PhoneFixtures.now, timeZone: PhoneFixtures.zone)
    let started = try #require(PhoneSharedStore(root: phone.group).readActive()?.0)
    #expect(started.challengeID == phone.tracker.store?.record?.id && started.challengeID != nil)
    #expect(started.generation == empty.generation)
    // A widget button works on it straight away.
    let recorder = WidgetActionRecorder(store: PhoneSharedStore(root: phone.group), clock: { PhoneFixtures.now })
    let binding = WidgetActionBinding(generation: started.generation, challengeID: try #require(started.challengeID))
    guard case .recorded = try recorder.perform(WidgetActionRequest(.pour, binding: binding)) else {
        Issue.record("the widget's glass was not saved")
        return
    }
    phone.tracker.reload()
    #expect(phone.tracker.summary?.waterMillilitres == 450)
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
    var appSaves = 0, otherSaves = 0, syncs = 0, uses = 0, flushes = 0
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
        uses += phone.watch.uses
        flushes += phone.watch.flushes
    }
    // The stories did what they are about.
    #expect(appSaves > 600 && otherSaves > 400 && syncs > 50)
    // Every use of the store in them was watched (`WatchedStore`): none ended with something
    // saved and not flushed; and not every use flushed, or nothing would have been spared.
    #expect(flushes > 0 && flushes < uses)
    print("SMOOTH-WRITERS \(appSaves) saves by the app, \(syncs) of them syncs, among \(otherSaves) by other writers; "
        + "the app used the store \(uses) times and \(flushes) of them flushed")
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

// MARK: The day changes
//
// Journey's parts are drawn again only when what they are given compares different. Midnight
// changes what most of them show, with no new entry and no tap: here the day changes while the
// app is open, and while it is away, and every compared part that then says something else is
// shown to compare different, with Today following too.

@MainActor private final class MovingClock {
    var now: Date
    init(_ now: Date) { self.now = now }
}

/// The parts of Journey that are compared by what they show, as the screen makes them for one moment.
@MainActor private struct JourneyParts {
    let snapshot: JourneySnapshot
    let standing: JourneyStanding
    let map: JourneyMap
    let week: JourneyWeekCard
    let badges: JourneyBadgeShelf
    let headers: [JourneyStageHeader]
    /// By day number.
    let steps: [Int: JourneyStep]
    let marks: [Int: JourneyBadgePlan.Mark]

    init(_ snapshot: JourneySnapshot, dates: ChallengeDates) {
        self.snapshot = snapshot
        let progress = snapshot.progress
        standing = JourneyStanding(progress: progress, showBadges: {}, showGuide: {})
        map = JourneyMap(progress: progress, jug: snapshot.jug, open: { _ in })
        week = JourneyWeekCard(recap: snapshot.week)
        badges = JourneyBadgeShelf(progress: progress, dates: dates, open: { _ in })
        // As `JourneyMap` and `JourneyMapRow` make them.
        let metrics = JourneyMapMetrics.forTextSize(.large)
        let layout = JourneyMapLayout(days: progress.days.count, columns: metrics.columns)
        let plan = JourneyBadgePlan(progress)
        headers = layout.sections.map {
            JourneyStageHeader(section: $0, progress: progress, metrics: metrics, linkStage: .spark, link: nil)
        }
        var steps: [Int: JourneyStep] = [:]
        for section in layout.sections {
            for row in section.rows {
                for column in 0..<metrics.columns {
                    guard let number = row.day(inColumn: column, columns: metrics.columns),
                          progress.days.indices.contains(number - 1) else { continue }
                    let day = progress.days[number - 1]
                    steps[number] = JourneyStep(day: day, mark: plan.marks[number], stage: section.stage, metrics: metrics,
                                                jug: day.isToday ? snapshot.jug : nil, open: {})
                }
            }
        }
        self.steps = steps
        marks = plan.marks
    }

    /// What a step says: its day, its state and its badge.
    func says(_ number: Int) -> String {
        steps[number].map { JourneyWords.stepLabel($0.day, mark: $0.mark) + ($0.jug.map { ", \($0)" } ?? "") } ?? ""
    }
}

@Test @MainActor func midnightAndDaysAwayAreSeenByEveryComparedPartOfJourneyAndByToday() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("smooth-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let calendar = Challenge.calendar(for: PhoneFixtures.zone)
    let midnight = try #require(calendar.dateInterval(of: .day, for: PhoneFixtures.now)?.end)
    // Half a minute before midnight on day 12 of a challenge, with some of the day done.
    let clock = MovingClock(midnight.addingTimeInterval(-30))
    let shared = PhoneSharedStore(root: directory.appendingPathComponent("group"))
    let tracker = TrackerModel(directory: directory, clock: { clock.now }, access: shared)
    let owner = UUID()
    tracker.activate(ownerID: owner)
    tracker.startChallenge(on: try #require(calendar.date(byAdding: .day, value: -11, to: clock.now)), timeZone: PhoneFixtures.zone)
    tracker.addWater()
    tracker.toggle(.walk)
    #expect(tracker.dayNumber == 12)
    let app = PhoneApp(auth: AuthModel(fixtureOwnerID: owner), tracker: tracker, reminders: nil,
                       defaults: try #require(UserDefaults(suiteName: "smooth-\(UUID().uuidString)")), schedulesRefresh: false)
    let cache = JourneySnapshotCache()
    func parts() throws -> JourneyParts { JourneyParts(try #require(cache.snapshot(tracker)), dates: tracker.dates) }
    func today() throws -> String {
        TodayWords.spokenDay(try #require(tracker.challenge?.progress(asOf: tracker.now)), startsIn: 0)
    }

    /// Every compared part that shows something else compares different.
    func expectDrawnAgain(_ old: JourneyParts, _ new: JourneyParts, from: Int, to: Int) {
        #expect(old.standing != new.standing && old.map != new.map && old.week != new.week && old.badges != new.badges)
        #expect(zip(old.headers, new.headers).allSatisfy { $0 != $1 })
        // The step that was today and the step that is today now are other steps ...
        #expect(old.steps[from] != new.steps[from] && old.steps[to] != new.steps[to])
        #expect(old.says(from).contains("today") && !new.says(from).contains("today"))
        #expect(!old.says(to).contains("today") && new.says(to).contains("today"))
        // ... and so is every step that says something else now (a badge a day nearer, a day missed).
        var changed = 0
        for number in old.steps.keys.sorted() {
            if old.says(number) != new.says(number) {
                changed += 1
                #expect(old.steps[number] != new.steps[number], "day \(number) says something else and would not be drawn again")
            }
        }
        #expect(changed >= 2)
    }

    let before = try parts()
    #expect(try today().hasPrefix("Day 12 of 75"))
    #expect(before.snapshot.progress.day == 12)
    #expect(before.says(12).hasPrefix("Day 12, today, 1 of 5 done") && before.says(12).hasSuffix("JugFill1"), "\(before.says(12))")

    // Twenty seconds on, the same day: the tracker moves its clock, and nothing compares different.
    clock.now += 20
    tracker.refresh()
    let same = try parts()
    #expect(before.standing == same.standing && before.map == same.map && before.week == same.week && before.badges == same.badges)
    #expect(zip(before.headers, same.headers).allSatisfy { $0 == $1 })
    #expect(before.steps.keys.allSatisfy { before.steps[$0] == same.steps[$0] })

    // Midnight goes by with the app open. Until the app looks at its clock nothing moves; the
    // root view looks at least every half minute, and at midnight itself.
    clock.now = midnight.addingTimeInterval(30)
    #expect(tracker.dayNumber == 12)
    tracker.refresh()
    let after = try parts()
    #expect(after.snapshot.progress.day == 13)
    expectDrawnAgain(same, after, from: 12, to: 13)
    #expect(after.says(12).hasPrefix("Day 12, missed"), "\(after.says(12))")
    #expect(after.says(13).hasPrefix("Day 13, today, 0 of 5 done") && after.says(13).hasSuffix("JugFill0"), "\(after.says(13))")
    // Today is the new day: its number, its date and an empty day's water and marks.
    #expect(try today() == "Day 13 of 75, 0 of 5 done")
    #expect(tracker.dayNumber == 13 && tracker.selectedDay == tracker.today && tracker.today == midnight)
    #expect(tracker.summary?.waterMillilitres == 0 && tracker.summary?.completedHabits.isEmpty == true)
    #expect(tracker.canEdit)

    // The app is away for three days and comes back.
    clock.now += 3 * 86_400
    #expect(tracker.dayNumber == 13)
    app.becameActive()
    let back = try parts()
    #expect(back.snapshot.progress.day == 16)
    expectDrawnAgain(after, back, from: 13, to: 16)
    #expect(try today() == "Day 16 of 75, 0 of 5 done")
    #expect(tracker.dayNumber == 16 && tracker.selectedDay == tracker.today)
    #expect(tracker.summary?.waterMillilitres == 0)
    // A tick on the new day lands on the new day.
    tracker.toggle(.walk)
    let ticked = try parts().says(16)
    #expect(ticked.hasPrefix("Day 16, today, 1 of 5 done") && ticked.hasSuffix("JugFill0"), "\(ticked)")
    #expect(tracker.challenge?.summary(on: clock.now, asOf: clock.now).completedHabits == [.walk])
}

// MARK: Another writer during a sync's waits, and the first launch
//
// Two tests by an independent reviewer of the sync and storage changes, taken in as written.
//
// Another writer saves while a sync is waiting: after the settings were fetched, after the upload,
// and after the history arrived (where a sync with enough receipt times to read now waits for them). The real
// `PhoneSharedStore`, watched by `WatchedStore`, with a history large enough for the receipt
// times really to be read on another thread.

/// A server that lets something happen as each request of a sync returns.
@MainActor private final class MeddledServer: ChallengeTransport {
    let inner: FixtureServer
    var after: [String: () -> Void] = [:]
    private(set) var uploads: [[UUID]] = []
    init(_ inner: FixtureServer) { self.inner = inner }
    private func fire(_ name: String) { let body = after[name]; after[name] = nil; body?() }
    func fetchChallenge(ownerID: UUID) async throws -> ChallengeRecord? {
        let answer = try await inner.fetchChallenge(ownerID: ownerID); fire("settings"); return answer
    }
    func insertChallenge(_ record: ChallengeRecord) async throws { try await inner.insertChallenge(record) }
    func upload(_ events: [ChallengeEvent], ownerID: UUID) async throws {
        uploads.append(events.map(\.id))
        try await inner.upload(events, ownerID: ownerID); fire("upload")
    }
    func fetchEvents(ownerID: UUID, challengeID: UUID) async throws -> RemoteEvents {
        let answer = try await inner.fetchEvents(ownerID: ownerID, challengeID: challengeID); fire("history"); return answer
    }
}

@Test @MainActor func anotherWriterSavingAtAnyWaitOfASyncIsKeptFlushedAndSent() async throws {
    var cases = 0
    for wait in ["settings", "upload", "history"] {
        for writer in [OtherWriter.widgetPour, .widgetTick, .widgetDiet, .widgetExtra, .secondAccessor] {
            for elsewhere in [0, 45] {
                let comment = Comment(rawValue: "\(writer.rawValue) after \(wait), \(elsewhere) entries from elsewhere")
                let phone = Phone(owner: UUID()); defer { phone.remove() }
                let fixture = server()
                let remote = MeddledServer(fixture)
                let extra = phone.liveADay()
                phone.tracker.configureSync(remote)
                await phone.tracker.sync(force: true)
                #expect(phone.tracker.syncError == nil && phone.tracker.store?.pendingCount == 0, comment)
                // Entries another device sent: their receipt times have never been read here.
                if elsewhere > 0 {
                    let owner = try #require(phone.tracker.ownerID), record = try #require(phone.tracker.store?.record)
                    let day = try #require(phone.tracker.challenge?.startDate)
                    let others = (0..<elsewhere).map { number in
                        ChallengeEvent(ownerID: owner, challengeID: record.id,
                                       activity: Challenge.Activity(id: UUID(), day: day,
                                                                    recordedAt: PhoneFixtures.now.addingTimeInterval(Double(number) + 0.123),
                                                                    action: .pour(10 + number), undonePourID: nil, deviceID: "other-device"))
                    }
                    try await fixture.upload(others, ownerID: owner)
                }
                // A glass poured in the app waits to be sent.
                let base = try onDisk(phone).count
                phone.tracker.addWater(123)
                #expect(phone.tracker.store?.pendingCount == 1, comment)
                let mine = try #require(phone.tracker.store?.pending.first?.id)
                var theirs: Set<UUID> = []
                remote.after[wait] = { theirs = (try? phone.write(writer, extra: extra)) ?? [] }
                let usesBefore = phone.watch.uses
                await phone.tracker.sync(force: true)
                #expect(phone.tracker.syncError == nil, comment)
                #expect(theirs.count == 1, comment)
                #expect(phone.watch.uses - usesBefore == 4, comment)
                let disk = try onDisk(phone)
                // Both the app's glass and the other writer's entry are in the file and on the screen.
                #expect(disk[mine] != nil && theirs.allSatisfy { disk[$0] != nil }, comment)
                #expect(phone.inMemory == disk, comment)
                #expect(disk.count == base + 1 + 1 + elsewhere, "\(disk.count) entries: \(comment)")
                // The app's glass went up. The other writer's entry went up too if it was saved
                // before the app read what waits; else it still waits, in memory and in the file.
                #expect(fixture.events[mine] != nil, comment)
                let sentInTime = wait == "settings"
                #expect(theirs.allSatisfy { (fixture.events[$0] != nil) == sentInTime }, comment)
                #expect(phone.tracker.store?.pendingCount == (sentInTime ? 0 : 1), comment)
                let waiting = Set((try ChallengeStore(ownerID: try #require(phone.tracker.ownerID), directory: phone.group)).pending.map(\.id))
                #expect(waiting == (sentInTime ? [] : theirs), comment)
                // The next sync sends it, once, and then nothing waits anywhere.
                await phone.tracker.sync(force: true)
                #expect(phone.tracker.syncError == nil && phone.tracker.store?.pendingCount == 0, comment)
                #expect(theirs.allSatisfy { fixture.events[$0] != nil }, comment)
                #expect(remote.uploads.flatMap { $0 }.filter { theirs.contains($0) }.count == 1, comment)
                #expect(remote.uploads.flatMap { $0 }.filter { $0 == mine }.count == 1, comment)
                #expect(try onDisk(phone) == disk, comment)
                #expect(phone.inMemory == disk, comment)
                cases += 1
            }
        }
    }
    #expect(cases == 30)
}

/// First launch: nothing exists yet, not even the folder above the group folder.
@Test @MainActor func firstLaunchCreatesAndProtectsWhatItAlwaysDid() throws {
    let phone = Phone(owner: UUID()); defer { phone.remove() }
    let fm = FileManager.default
    #expect(phone.tracker.errorMessage == nil && phone.tracker.store != nil)
    func mode(_ url: URL) throws -> Int { try #require(try fm.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int) }
    #expect(try mode(phone.group) == 0o700)
    #expect(fm.fileExists(atPath: phone.group.appendingPathComponent("shared.lock").path))
    #expect(fm.fileExists(atPath: phone.group.appendingPathComponent("active-account.json").path))
    #expect(fm.fileExists(atPath: phone.group.appendingPathComponent("relocation-complete.json").path))
    phone.tracker.startChallenge(on: PhoneFixtures.now, timeZone: PhoneFixtures.zone)
    phone.tracker.addWater()
    #expect(phone.tracker.errorMessage == nil)
    for name in try fm.contentsOfDirectory(atPath: phone.group.path) where name != "shared.lock" {
        #expect(try mode(phone.group.appendingPathComponent(name)) == 0o600, "\(name)")
    }
    // A second launch (a new accessor and tracker on the same folder) reads what the first saved.
    let again = PhoneSharedStore(root: phone.group)
    let tracker = TrackerModel(directory: phone.directory, clock: { PhoneFixtures.now }, access: again)
    tracker.activate(ownerID: phone.tracker.ownerID)
    #expect(tracker.summary?.waterMillilitres == 450 && tracker.store?.pendingCount == 2)
}
