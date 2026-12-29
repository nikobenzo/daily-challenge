import ChallengeCore
import Foundation
import ReferenceCore
import Testing

// `ChallengeStore`: the history on disk and its queue of unsent entries. The same taps and the
// same server answers go through the store as it was at c419efb and as it is today, each in a
// folder of its own, and after every step both must hold the same history, the same queue, the
// same warning, and the same bytes on disk.

struct StorePair {
    let owner: UUID
    let oldDirectory = temporaryDirectory()
    let newDirectory = temporaryDirectory()
    var old: OldStore
    var new: NewStore

    var oldFile: URL { historyFile(owner, in: oldDirectory) }
    var newFile: URL { historyFile(owner, in: newDirectory) }

    init(owner: UUID) throws {
        self.owner = owner
        old = try OldStore(ownerID: owner, directory: oldDirectory)
        new = try NewStore(ownerID: owner, directory: newDirectory)
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: oldDirectory)
        try? FileManager.default.removeItem(at: newDirectory)
    }

    /// A store names its device, and a challenge it starts or adopts, at random. So one store does
    /// it and the other is given the same file: from there on the two can be compared byte for byte.
    mutating func shareOldFile() throws {
        try? FileManager.default.removeItem(at: newFile)
        try FileManager.default.copyItem(at: oldFile, to: newFile)
        try reload()
    }

    mutating func start(on date: Date, zone: TimeZone, at now: Date) throws {
        try old.start(on: date, timeZone: zone, at: now)
        try shareOldFile()
    }

    mutating func reload() throws {
        old = try OldStore(ownerID: owner, directory: oldDirectory)
        new = try NewStore(ownerID: owner, directory: newDirectory)
    }

    mutating func record(_ entry: ActivitySpec) -> (new: Outcome, old: Outcome) {
        var newNext = new, oldNext = old
        let newOutcome = Outcome { try newNext.record(entry.action.new, on: entry.day, at: entry.recordedAt, id: entry.id) }
        let oldOutcome = Outcome { try oldNext.record(entry.action.old, on: entry.day, at: entry.recordedAt, id: entry.id) }
        new = newNext
        old = oldNext
        return (newOutcome, oldOutcome)
    }

    mutating func merge(_ record: RecordSpec, _ events: [EventSpec]) -> (new: Outcome, old: Outcome) {
        var newNext = new, oldNext = old
        let newEvents = events.map(\.new), oldEvents = events.map(\.old)
        let newOutcome = Outcome { try newNext.merge(record: record.new, events: newEvents) }
        let oldOutcome = Outcome { try oldNext.merge(record: record.old, events: oldEvents) }
        new = newNext
        old = oldNext
        return (newOutcome, oldOutcome)
    }

    /// Nil when both stores hold and have saved the same; else the first thing that differs.
    /// `sameDevice`: false just after each adopted a challenge and named its device itself.
    func difference(sameDevice: Bool = true) -> String? {
        if Canon.json(new.challenge?.allActivities ?? []) != Canon.json(old.challenge?.allActivities ?? []) { return "the history" }
        if Canon.json(new.challenge) != Canon.json(old.challenge) { return "the challenge" }
        if Canon.json(new.record) != Canon.json(old.record) { return "the settings" }
        if new.pendingCount != old.pendingCount { return "how many wait to be sent: \(new.pendingCount), was \(old.pendingCount)" }
        if Canon.json(new.pending) != Canon.json(old.pending) { return "what waits to be sent" }
        if new.hasClockWarning != old.hasClockWarning { return "the clock warning" }
        let fm = FileManager.default
        if fm.fileExists(atPath: newFile.path) != fm.fileExists(atPath: oldFile.path) { return "whether there is a file" }
        guard fm.fileExists(atPath: oldFile.path), sameDevice else { return nil }
        if Canon.history(newFile) != Canon.history(oldFile) { return "the saved file" }
        // A queue of two or more is a set written in no fixed order, by either code.
        if Canon.pendingCount(oldFile) <= 1, (try? Data(contentsOf: newFile)) != (try? Data(contentsOf: oldFile)) { return "the saved bytes" }
        return nil
    }
}

/// The server beside a `StorePair`: every entry it was sent, and what other devices sent it.
struct ServerSpec {
    var rows: [UUID: EventSpec] = [:]

    /// Takes what the store would upload and stamps it. `ahead`: the device's clock is, by ten minutes.
    mutating func receive(_ pending: [OldEvent], rng: inout Random, ahead: Bool = false) {
        for event in pending where rows[event.id] == nil {
            let entry = ActivitySpec(event.activity)
            let received = entry.recordedAt.addingTimeInterval(ahead ? -600 : 2.5)
            let text: String = switch rng.int(0...5) {
            case 0: received.ISO8601Format()
            case 1: String(serverTime(received).dropLast(6)) + "Z"
            default: serverTime(received)
            }
            rows[event.id] = EventSpec(activity: entry, owner: event.ownerID, challenge: event.challengeID, receivedAt: text)
        }
    }

    /// The whole history as the server returns it, by id.
    var all: [EventSpec] { rows.values.sorted { $0.activity.id.uuidString < $1.activity.id.uuidString } }
}

@Test(arguments: 0..<40) func theSameTapsAndAnswersLeaveTheSameStoreAndFile(seed: Int) throws {
    let owner = UUID(uuidString: "6F1C2A43-0B55-4B5E-9F3D-2C1A7E9B4D10")!
    var maker = HistoryMaker(seed: UInt64(5_000 + seed), zone: seed % 4 == 0 ? newYork : jersey, days: 7 + seed % 6)
    var pair = try StorePair(owner: owner)
    defer { pair.cleanUp() }
    try pair.start(on: maker.start, zone: maker.calendar.timeZone, at: maker.start.addingTimeInterval(60))
    #expect(pair.difference() == nil)
    let record = RecordSpec(pair.old.record!)
    var server = ServerSpec()
    var merges = 0, quiet = 0, refused = 0, warned = 0
    for step in 0..<90 {
        let label = "seed \(seed) step \(step)"
        switch maker.rng.int(0...11) {
        case 0...4:
            // A tap on this device.
            let entry = maker.valid()
            let outcome = pair.record(entry)
            #expect(outcome.new == outcome.old, "\(label): recording was \(outcome.old), is \(outcome.new)")
            maker.accept((pair.old.challenge?.allActivities ?? []).map(ActivitySpec.init))
        case 5:
            // Another device sent the server something.
            let entry = maker.valid(devices: ["mac", "tablet"])
            server.rows[entry.id] = EventSpec(activity: entry, owner: owner, challenge: record.id,
                                              receivedAt: serverTime(entry.recordedAt.addingTimeInterval(1)))
            maker.accept([entry])
        case 6...8:
            // A sync: what waits is sent, and everything the server holds comes back.
            #expect(Canon.json(pair.new.pending) == Canon.json(pair.old.pending), "\(label): another upload")
            let ahead = maker.rng.chance(0.15)
            server.receive(pair.old.pending, rng: &maker.rng, ahead: ahead)
            var answer = server.all
            if maker.rng.chance(0.3) { answer = maker.rng.shuffled(answer) }
            // A page that came back short: nothing absent is taken as deleted.
            if maker.rng.chance(0.15) { answer = answer.filter { _ in maker.rng.chance(0.7) } }
            if maker.rng.chance(0.15), let twice = answer.first { answer.append(twice) }
            let before = pair.old.pendingCount
            let outcome = pair.merge(record, answer)
            #expect(outcome.new == outcome.old, "\(label): merging was \(outcome.old), is \(outcome.new)")
            // A short page may leave out the pour an undo points at: then both refuse.
            merges += outcome.old == .done ? 1 : 0
            if outcome.old == .done, before == 0 { quiet += 1 }
            if pair.old.hasClockWarning { warned += 1 }
        case 9:
            // An answer that must be refused whole.
            var answer = server.all
            var settings = record
            guard let any = answer.first else { continue }
            switch maker.rng.int(0...9) {
            case 0: answer.append(EventSpec(activity: any.activity, owner: UUID(), challenge: record.id, receivedAt: any.receivedAt))
            case 1: answer.append(EventSpec(activity: any.activity, owner: owner, challenge: UUID(), receivedAt: any.receivedAt))
            case 2: answer.append(EventSpec(activity: any.activity, owner: owner, challenge: record.id, receivedAt: any.receivedAt, rowID: UUID()))
            case 3: answer.append(EventSpec(activity: any.activity, owner: owner, challenge: record.id, receivedAt: nil))
            case 4: answer.append(EventSpec(activity: any.activity, owner: owner, challenge: record.id, receivedAt: maker.rng.pick(["", "yesterday", "2026-13-40T99:00:00Z", "1791460800"])))
            case 5:
                var nameless = maker.valid()
                nameless.deviceID = maker.rng.chance(0.5) ? nil : ""
                answer.append(EventSpec(activity: nameless, owner: owner, challenge: record.id, receivedAt: serverTime(nameless.recordedAt)))
            case 6:
                var changed = any
                changed.activity.recordedAt = changed.activity.recordedAt.addingTimeInterval(1)
                answer.append(changed)
            case 7: settings = RecordSpec(id: UUID(), owner: owner, start: record.start, zone: record.zone)
            case 8: settings = RecordSpec(id: record.id, owner: maker.rng.chance(0.5) ? UUID() : owner, start: record.start + 86_400, zone: record.zone)
            default: settings = RecordSpec(id: record.id, owner: owner, start: record.start, zone: maker.rng.pick(["UTC", "Not/AZone", "Europe/London"]))
            }
            let outcome = pair.merge(settings, maker.rng.shuffled(answer))
            #expect(outcome.old.threw, "\(label): the reference took an answer it should refuse")
            #expect(outcome.new == outcome.old, "\(label): refusing was \(outcome.old), is \(outcome.new)")
            refused += 1
        case 10:
            // The app is opened again: both read their files.
            try pair.reload()
        default:
            // The same answer again, at once: a sync that brings nothing new.
            let outcome = pair.merge(record, server.all)
            #expect(outcome.new == outcome.old, "\(label): merging again was \(outcome.old), is \(outcome.new)")
            if outcome.old == .done, pair.old.pendingCount == 0 { quiet += 1 }
        }
        #expect(pair.difference() == nil, "\(label): \(pair.difference() ?? "")")
    }
    // Every run merged, was refused, and merged an answer that brought nothing new.
    #expect(merges > 3, "seed \(seed)")
    #expect(quiet > 0, "seed \(seed)")
    #expect(refused > 0, "seed \(seed)")
    _ = warned
}

@Test func aClockAheadWarnsAndTheNextCleanSyncClearsIt() throws {
    let owner = UUID()
    var maker = HistoryMaker(seed: 77, zone: jersey, days: 5)
    var pair = try StorePair(owner: owner)
    defer { pair.cleanUp() }
    try pair.start(on: maker.start, zone: jersey, at: maker.start.addingTimeInterval(60))
    let record = RecordSpec(pair.old.record!)
    var server = ServerSpec()
    #expect(pair.record(maker.valid()).old == .done)
    server.receive(pair.old.pending, rng: &maker.rng, ahead: true)
    #expect(pair.merge(record, server.all).old == .done)
    #expect(pair.old.hasClockWarning)
    #expect(pair.difference() == nil)
    // Nothing new: the warning was about the last upload, so it goes.
    #expect(pair.merge(record, server.all).old == .done)
    #expect(!pair.old.hasClockWarning)
    #expect(pair.difference() == nil)
    #expect(pair.record(maker.valid()).old == .done)
    server.receive(pair.old.pending, rng: &maker.rng)
    #expect(pair.merge(record, server.all).old == .done)
    #expect(pair.difference() == nil)
}

@Test(arguments: 0..<12) func aPhoneWithNoHistoryAdoptsTheServersChallenge(seed: Int) throws {
    let owner = UUID()
    var maker = HistoryMaker(seed: UInt64(9_000 + seed), zone: jersey, days: 9)
    var pair = try StorePair(owner: owner)
    defer { pair.cleanUp() }
    let record = RecordSpec(id: UUID(), owner: owner, start: maker.start.timeIntervalSince1970, zone: "Europe/Jersey")
    var rows: [EventSpec] = []
    var batch: [ActivitySpec] = []
    for _ in 0..<(seed == 0 ? 0 : 40 * seed) { batch.append(maker.valid(beside: batch, devices: ["mac", "tablet"])) }
    rows = batch.map { EventSpec(activity: $0, owner: owner, challenge: record.id, receivedAt: serverTime($0.recordedAt.addingTimeInterval(3))) }
    let outcome = pair.merge(record, maker.rng.shuffled(rows))
    #expect(outcome.new == .done && outcome.old == .done)
    // Each named its device itself: everything but that name is the same.
    #expect(pair.difference(sameDevice: false) == nil, "seed \(seed): \(pair.difference(sameDevice: false) ?? "")")
    #expect(pair.new.pendingCount == 0)
    try pair.shareOldFile()
    #expect(pair.difference() == nil)
    // And from there on the two go on alike.
    maker.accept(batch)
    // (An eleventh extra is refused, by both.)
    let recorded = pair.record(maker.valid())
    #expect(recorded.new == recorded.old)
    #expect(pair.merge(record, rows).old == .done)
    #expect(pair.difference() == nil, "seed \(seed): \(pair.difference() ?? "")")
}

// MARK: Nothing new, nothing written

/// A pair with a few entries, all sent and acknowledged: the state most syncs find.
private func settledPair(seed: UInt64, entries: Int = 12) throws -> (pair: StorePair, record: RecordSpec, server: ServerSpec, maker: HistoryMaker) {
    var maker = HistoryMaker(seed: seed, zone: jersey, days: 6)
    var pair = try StorePair(owner: UUID())
    try pair.start(on: maker.start, zone: jersey, at: maker.start.addingTimeInterval(60))
    let record = RecordSpec(pair.old.record!)
    var server = ServerSpec()
    for _ in 0..<entries {
        _ = pair.record(maker.valid())
        maker.accept((pair.old.challenge?.allActivities ?? []).map(ActivitySpec.init))
    }
    server.receive(pair.old.pending, rng: &maker.rng)
    #expect(pair.merge(record, server.all).old == .done)
    #expect(pair.old.pendingCount == 0 && pair.difference() == nil)
    return (pair, record, server, maker)
}

@Test func aSyncThatBringsNothingLeavesTheFileAlone() throws {
    var (pair, record, server, maker) = try settledPair(seed: 301)
    defer { pair.cleanUp() }
    for round in 0..<6 {
        let oldBefore = FileStamp(pair.oldFile), newBefore = FileStamp(pair.newFile)
        #expect(pair.merge(record, maker.rng.shuffled(server.all)).new == .done)
        // The code at c419efb wrote the file again, with the same bytes.
        #expect(FileStamp(pair.oldFile) != oldBefore, "round \(round)")
        #expect(FileStamp(pair.newFile) == newBefore, "round \(round): the file was written though nothing changed")
        #expect(pair.difference() == nil, "round \(round): \(pair.difference() ?? "")")
        // Reopened, the history has only been read: the first sync compares it with its
        // file, finds the same bytes, and again writes nothing.
        if round % 2 == 1 { try pair.reload() }
    }
    // A subset, a row twice: still nothing new.
    let before = FileStamp(pair.newFile)
    #expect(pair.merge(record, Array(server.all.prefix(5)) + Array(server.all.prefix(2))).new == .done)
    #expect(pair.merge(record, []).new == .done)
    #expect(FileStamp(pair.newFile) == before)
    #expect(pair.difference() == nil)
}

@Test func whatASyncChangesIsStillSaved() throws {
    var (pair, record, server, maker) = try settledPair(seed: 302)
    defer { pair.cleanUp() }
    func expectSaved(_ what: String, _ body: (inout StorePair) -> Void) {
        let before = FileStamp(pair.newFile)
        body(&pair)
        #expect(FileStamp(pair.newFile) != before, "\(what): not saved")
        #expect(pair.difference() == nil, "\(what): \(pair.difference() ?? "")")
    }
    // An upload acknowledged.
    expectSaved("an acknowledgement") { pair in
        _ = pair.record(maker.valid())
        maker.accept((pair.old.challenge?.allActivities ?? []).map(ActivitySpec.init))
        server.receive(pair.old.pending, rng: &maker.rng)
        #expect(pair.merge(record, server.all).old == .done)
        #expect(pair.new.pendingCount == 0)
    }
    // Another device's entry.
    expectSaved("an entry from elsewhere") { pair in
        let entry = maker.valid(devices: ["mac"])
        server.rows[entry.id] = EventSpec(activity: entry, owner: pair.owner, challenge: record.id, receivedAt: serverTime(entry.recordedAt))
        #expect(pair.merge(record, server.all).old == .done)
    }
    // A clock warning raised by an acknowledgement, then cleared by the next sync, which
    // brings no entry and still has something to save.
    expectSaved("a clock warning raised") { pair in
        _ = pair.record(maker.valid())
        server.receive(pair.old.pending, rng: &maker.rng, ahead: true)
        #expect(pair.merge(record, server.all).old == .done)
        #expect(pair.new.hasClockWarning)
    }
    expectSaved("a clock warning cleared") { pair in
        #expect(pair.merge(record, server.all).old == .done)
        #expect(!pair.new.hasClockWarning)
    }
    // And then, at last, nothing.
    let before = FileStamp(pair.newFile)
    #expect(pair.merge(record, server.all).old == .done)
    #expect(FileStamp(pair.newFile) == before)
}

@Test func theSettingsStopWaitingAtTheFirstSyncAsBefore() throws {
    // Just started: no entry is waiting, but the settings are. The first merge has no entry
    // to add and must still save that the settings arrived.
    var pair = try StorePair(owner: UUID())
    defer { pair.cleanUp() }
    let start = HistoryMaker(seed: 1, zone: jersey, days: 3).start
    try pair.start(on: start, zone: jersey, at: start.addingTimeInterval(60))
    #expect(pair.new.pendingCount == 1)
    let record = RecordSpec(pair.old.record!)
    let before = FileStamp(pair.newFile)
    #expect(pair.merge(record, []).new == .done)
    #expect(pair.new.pendingCount == 0)
    #expect(FileStamp(pair.newFile) != before)
    #expect(pair.difference() == nil)
    let after = FileStamp(pair.newFile)
    #expect(pair.merge(record, []).new == .done)
    #expect(FileStamp(pair.newFile) == after)
}

@Test func aFileSomeoneElseTouchedIsSavedOverAsBefore() throws {
    // The store believes the file holds what it last wrote. When the file is no longer that
    // file, a sync that brings nothing must still save, as it always did: whatever is there
    // then is replaced by what this store holds.
    for meddling in 0..<6 {
        var (pair, record, server, maker) = try settledPair(seed: UInt64(310 + meddling))
        defer { pair.cleanUp() }
        let earlier = try (Data(contentsOf: pair.oldFile), Data(contentsOf: pair.newFile))
        _ = pair.record(maker.valid())
        server.receive(pair.old.pending, rng: &maker.rng)
        #expect(pair.merge(record, server.all).old == .done)
        if meddling == 5 { try pair.reload() }
        for file in [pair.oldFile, pair.newFile] {
            let fm = FileManager.default
            switch meddling {
            case 0: try Data(contentsOf: file).write(to: file, options: .atomic)        // the same bytes, another file
            case 1: try (file == pair.oldFile ? earlier.0 : earlier.1).write(to: file, options: .atomic)  // an older history
            case 2: try fm.removeItem(at: file)                                          // gone
            case 3: try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)  // readable by others
            case 4: try Data("{}".utf8).write(to: file, options: .atomic)                 // not a history at all
            default: try fm.setAttributes([.posixPermissions: 0o640], ofItemAtPath: file.path)  // read, not written, by this store
            }
        }
        #expect(pair.merge(record, server.all).new == .done, "meddling \(meddling)")
        #expect(pair.difference() == nil, "meddling \(meddling): \(pair.difference() ?? "")")
        for file in [pair.oldFile, pair.newFile] {
            let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
            #expect(permissions == 0o600, "meddling \(meddling)")
        }
        #expect(try Data(contentsOf: pair.newFile) == Data(contentsOf: pair.oldFile), "meddling \(meddling)")
    }
}

@Test func anOlderFileGainsItsZoneAtTheFirstSyncAsBefore() throws {
    // A file from before each challenge chose its timezone has none written; it is read as
    // Jersey and the zone is written on the next save. The first sync is that save, even
    // when it brings nothing.
    var (pair, record, server, _) = try settledPair(seed: 320)
    defer { pair.cleanUp() }
    for file in [pair.oldFile, pair.newFile] {
        var object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        var challenge = try #require(object["challenge"] as? [String: Any])
        var settings = try #require(object["record"] as? [String: Any])
        challenge.removeValue(forKey: "timeZone")
        settings.removeValue(forKey: "time_zone")
        object["challenge"] = challenge
        object["record"] = settings
        try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
    try pair.reload()
    #expect(!String(decoding: try Data(contentsOf: pair.newFile), as: UTF8.self).contains("timeZone"))
    #expect(pair.merge(record, server.all).new == .done)
    #expect(String(decoding: try Data(contentsOf: pair.newFile), as: UTF8.self).contains("\"timeZone\" : \"Europe\\/Jersey\""))
    #expect(pair.difference() == nil)
    #expect(try Data(contentsOf: pair.newFile) == Data(contentsOf: pair.oldFile))
    let after = FileStamp(pair.newFile)
    #expect(pair.merge(record, server.all).new == .done)
    #expect(FileStamp(pair.newFile) == after)
}
