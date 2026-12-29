import ChallengeCore
import Foundation
import ReferenceCore

// Today's code ("new") and the package as it was at c419efb ("old", Tests/ReferenceCore/README.md)
// are two modules with the same names in them. Everything here describes a history once, in
// neither module's types, and hands the same thing to both.

typealias NewChallenge = ChallengeCore.Challenge
typealias OldChallenge = ReferenceCore.Challenge
typealias NewStore = ChallengeCore.ChallengeStore
typealias OldStore = ReferenceCore.ChallengeStore
typealias NewEvent = ChallengeCore.ChallengeEvent
typealias OldEvent = ReferenceCore.ChallengeEvent
typealias NewRecord = ChallengeCore.ChallengeRecord
typealias OldRecord = ReferenceCore.ChallengeRecord

/// SplitMix64: the same cases on every run and every machine.
struct Random {
    private var state: UInt64
    /// The seed is scrambled first. Left as it is, seed 8 would give seed 7's numbers one draw
    /// late, and forty seeds would be forty views of one sequence.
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

    mutating func int(_ range: ClosedRange<Int>) -> Int {
        range.lowerBound + Int(next() % UInt64(range.upperBound - range.lowerBound + 1))
    }

    mutating func chance(_ probability: Double) -> Bool {
        Double(next() >> 11) / Double(1 << 53) < probability
    }

    mutating func pick<Element>(_ items: [Element]) -> Element { items[int(0...items.count - 1)] }

    mutating func uuid() -> UUID {
        var bytes = [UInt8](repeating: 0, count: 16)
        let high = next(), low = next()
        for index in 0..<8 {
            bytes[index] = UInt8(truncatingIfNeeded: high >> UInt64(8 * index))
            bytes[8 + index] = UInt8(truncatingIfNeeded: low >> UInt64(8 * index))
        }
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    mutating func shuffled<Element>(_ items: [Element]) -> [Element] {
        var result = items
        guard result.count > 1 else { return result }
        for index in stride(from: result.count - 1, to: 0, by: -1) { result.swapAt(index, int(0...index)) }
        return result
    }
}

/// One action, in neither module's type.
enum ActionSpec: Equatable {
    case pour(Int)
    case undo
    case habit(String, Bool)
    case diet(String)
    case defineExtra(UUID, String)
    case archiveExtra(UUID)
    case setExtra(UUID, Bool)
    case setTarget(String, name: String, amount: Int?, unit: String?, icon: String?)
    case setWater(goal: Int, pour: Int)
    case scheduleExtra(UUID, weekdays: [Int]?, every: Int?)

    var new: NewChallenge.Action {
        switch self {
        case .pour(let amount): .pour(amount)
        case .undo: .undoLatestPour
        case .habit(let habit, let done): .setHabit(.init(rawValue: habit)!, completed: done)
        case .diet(let state): .setDiet(.init(rawValue: state)!)
        case .defineExtra(let id, let title): .defineExtra(id: id, title: title)
        case .archiveExtra(let id): .archiveExtra(id: id)
        case .setExtra(let id, let done): .setExtra(id: id, completed: done)
        case .setTarget(let slot, let name, let amount, let unit, let icon):
            .setTarget(.init(rawValue: slot)!, name: name, amount: amount, unit: unit.map { .init(rawValue: $0)! }, icon: icon)
        case .setWater(let goal, let pour): .setWater(goal: goal, pour: pour)
        case .scheduleExtra(let id, let weekdays, let every): .scheduleExtra(id: id, weekdays: weekdays, every: every)
        }
    }

    var old: OldChallenge.Action {
        switch self {
        case .pour(let amount): .pour(amount)
        case .undo: .undoLatestPour
        case .habit(let habit, let done): .setHabit(.init(rawValue: habit)!, completed: done)
        case .diet(let state): .setDiet(.init(rawValue: state)!)
        case .defineExtra(let id, let title): .defineExtra(id: id, title: title)
        case .archiveExtra(let id): .archiveExtra(id: id)
        case .setExtra(let id, let done): .setExtra(id: id, completed: done)
        case .setTarget(let slot, let name, let amount, let unit, let icon):
            .setTarget(.init(rawValue: slot)!, name: name, amount: amount, unit: unit.map { .init(rawValue: $0)! }, icon: icon)
        case .setWater(let goal, let pour): .setWater(goal: goal, pour: pour)
        case .scheduleExtra(let id, let weekdays, let every): .scheduleExtra(id: id, weekdays: weekdays, every: every)
        }
    }

    var isPour: Bool { if case .pour = self { true } else { false } }
}

/// One entry of a history, in neither module's type.
struct ActivitySpec: Equatable {
    var id: UUID
    var day: Date
    var recordedAt: Date
    var action: ActionSpec
    var undone: UUID?
    var deviceID: String?

    var new: NewChallenge.Activity {
        .init(id: id, day: day, recordedAt: recordedAt, action: action.new, undonePourID: undone, deviceID: deviceID)
    }

    var old: OldChallenge.Activity {
        .init(id: id, day: day, recordedAt: recordedAt, action: action.old, undonePourID: undone, deviceID: deviceID)
    }

    init(id: UUID, day: Date, recordedAt: Date, action: ActionSpec, undone: UUID?, deviceID: String?) {
        self.id = id; self.day = day; self.recordedAt = recordedAt
        self.action = action; self.undone = undone; self.deviceID = deviceID
    }

    /// An entry a store made itself, read back.
    init(_ entry: OldChallenge.Activity) {
        let action: ActionSpec = switch entry.action {
        case .pour(let amount): .pour(amount)
        case .undoLatestPour: .undo
        case .setHabit(let habit, let done): .habit(habit.rawValue, done)
        case .setDiet(let state): .diet(state.rawValue)
        case .defineExtra(let id, let title): .defineExtra(id, title)
        case .archiveExtra(let id): .archiveExtra(id)
        case .setExtra(let id, let done): .setExtra(id, done)
        case .setTarget(let slot, let name, let amount, let unit, let icon):
            .setTarget(slot.rawValue, name: name, amount: amount, unit: unit?.rawValue, icon: icon)
        case .setWater(let goal, let pour): .setWater(goal: goal, pour: pour)
        case .scheduleExtra(let id, let weekdays, let every): .scheduleExtra(id, weekdays: weekdays, every: every)
        }
        self.init(id: entry.id, day: entry.day, recordedAt: entry.recordedAt, action: action,
                  undone: entry.undonePourID, deviceID: entry.deviceID)
    }

    init(_ entry: NewChallenge.Activity) {
        let action: ActionSpec = switch entry.action {
        case .pour(let amount): .pour(amount)
        case .undoLatestPour: .undo
        case .setHabit(let habit, let done): .habit(habit.rawValue, done)
        case .setDiet(let state): .diet(state.rawValue)
        case .defineExtra(let id, let title): .defineExtra(id, title)
        case .archiveExtra(let id): .archiveExtra(id)
        case .setExtra(let id, let done): .setExtra(id, done)
        case .setTarget(let slot, let name, let amount, let unit, let icon):
            .setTarget(slot.rawValue, name: name, amount: amount, unit: unit?.rawValue, icon: icon)
        case .setWater(let goal, let pour): .setWater(goal: goal, pour: pour)
        case .scheduleExtra(let id, let weekdays, let every): .scheduleExtra(id, weekdays: weekdays, every: every)
        }
        self.init(id: entry.id, day: entry.day, recordedAt: entry.recordedAt, action: action,
                  undone: entry.undonePourID, deviceID: entry.deviceID)
    }
}

/// What a call did: nothing thrown, or the name of the error's case.
enum Outcome: Equatable, CustomStringConvertible {
    case done
    case threw(String)

    init(_ body: () throws -> Void) {
        do {
            try body()
            self = .done
        } catch {
            self = .threw(String(describing: error))
        }
    }

    var threw: Bool { self != .done }
    var description: String {
        switch self {
        case .done: "done"
        case .threw(let name): "threw \(name)"
        }
    }
}

enum Canon {
    /// The same value gives the same bytes: keys in order, as the store itself writes them.
    static func json(_ value: some Encodable) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? encoder.encode(value)) ?? Data("unencodable".utf8)
    }

    static func text(_ value: some Encodable) -> String { String(decoding: json(value), as: UTF8.self) }

    /// A saved history with its queue of unsent entries put in order. The queue is a set, and a
    /// set is written in whatever order it happens to hold its members, in both modules alike.
    static func history(_ file: URL) -> String? {
        guard let data = try? Data(contentsOf: file),
              var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let pending = object["pendingIDs"] as? [String] { object["pendingIDs"] = pending.sorted() }
        guard let ordered = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted]) else { return nil }
        return String(decoding: ordered, as: UTF8.self)
    }

    static func pendingCount(_ file: URL) -> Int {
        guard let data = try? Data(contentsOf: file),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return 0 }
        return (object["pendingIDs"] as? [String])?.count ?? 0
    }
}

/// Which file a path leads to and its state, as `stat` tells it: a file saved again is another file.
struct FileStamp: Equatable {
    let inode: UInt64
    let size: Int64
    let seconds: Int
    let nanoseconds: Int

    init?(_ file: URL) {
        var status = stat()
        guard stat(file.path, &status) == 0 else { return nil }
        inode = UInt64(status.st_ino)
        size = Int64(status.st_size)
        seconds = status.st_mtimespec.tv_sec
        nanoseconds = status.st_mtimespec.tv_nsec
    }
}

func temporaryDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("sync-equivalence-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

func historyFile(_ owner: UUID, in directory: URL) -> URL {
    directory.appendingPathComponent("challenge-\(owner.uuidString.lowercased()).json")
}

let jersey = TimeZone(identifier: "Europe/Jersey")!
let newYork = TimeZone(identifier: "America/New_York")!

/// A moment as the server writes it: microseconds and an offset, "2026-10-09T14:00:00.482915+00:00".
func serverTime(_ date: Date) -> String {
    let whole = date.timeIntervalSince1970.rounded(.down)
    let micros = Int(((date.timeIntervalSince1970 - whole) * 1_000_000).rounded(.down))
    let stem = Date(timeIntervalSince1970: whole).ISO8601Format().dropLast()
    return "\(stem).\(String(format: "%06d", micros))+00:00"
}

/// One row of the server's `challenge_events`, in neither module's type.
struct EventSpec {
    var activity: ActivitySpec
    var owner: UUID
    var challenge: UUID
    var receivedAt: String?
    /// A row whose own id is not its entry's: only a server (or a forger) can make one.
    var rowID: UUID?

    private func row(_ event: some Encodable) -> Data {
        guard let rowID, var object = try? JSONSerialization.jsonObject(with: Canon.json(event)) as? [String: Any] else { return Canon.json(event) }
        object["id"] = rowID.uuidString
        return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }

    var new: NewEvent {
        let event = NewEvent(ownerID: owner, challengeID: challenge, activity: activity.new, receivedAt: receivedAt)
        return rowID == nil ? event : (try? JSONDecoder().decode(NewEvent.self, from: row(event))) ?? event
    }

    var old: OldEvent {
        let event = OldEvent(ownerID: owner, challengeID: challenge, activity: activity.old, receivedAt: receivedAt)
        return rowID == nil ? event : (try? JSONDecoder().decode(OldEvent.self, from: row(event))) ?? event
    }

    init(activity: ActivitySpec, owner: UUID, challenge: UUID, receivedAt: String?, rowID: UUID? = nil) {
        self.activity = activity; self.owner = owner; self.challenge = challenge
        self.receivedAt = receivedAt; self.rowID = rowID
    }

    /// An event as a model hands it to its transport.
    init(_ event: OldEvent) {
        self.init(activity: ActivitySpec(event.activity), owner: event.ownerID, challenge: event.challengeID, receivedAt: event.receivedAt)
    }

    init(_ event: NewEvent) {
        self.init(activity: ActivitySpec(event.activity), owner: event.ownerID, challenge: event.challengeID, receivedAt: event.receivedAt)
    }
}

/// The server's `challenges` row, in neither module's type: any zone text and any start.
struct RecordSpec {
    var id: UUID
    var owner: UUID
    var start: Double
    var zone: String?

    private var row: Data {
        var object: [String: Any] = ["id": id.uuidString, "owner_id": owner.uuidString, "start_time": start]
        if let zone { object["time_zone"] = zone }
        return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }

    var new: NewRecord { try! JSONDecoder().decode(NewRecord.self, from: row) }
    var old: OldRecord { try! JSONDecoder().decode(OldRecord.self, from: row) }

    init(id: UUID, owner: UUID, start: Double, zone: String?) {
        self.id = id; self.owner = owner; self.start = start; self.zone = zone
    }

    init(_ record: OldRecord) {
        self.init(id: record.id, owner: record.ownerID, start: record.startTime, zone: record.timeZone)
    }

    init(_ record: NewRecord) {
        self.init(id: record.id, owner: record.ownerID, start: record.startTime, zone: record.timeZone)
    }
}

/// A history the size of a lived challenge: each day nine glasses, the three ticks and the diet.
func livedHistory(days: Int, start: Date, extra: Int) -> [ActivitySpec] {
    var entries: [ActivitySpec] = []
    var counter: UInt64 = 0
    func id() -> UUID {
        counter += 1
        var rng = Random(counter)
        return rng.uuid()
    }
    for number in 0..<days {
        let day = jerseyCalendar.date(byAdding: .day, value: number, to: start)!
        var moment = day.addingTimeInterval(7 * 3_600)
        func add(_ action: ActionSpec) {
            moment = moment.addingTimeInterval(1_800.25)
            entries.append(ActivitySpec(id: id(), day: day, recordedAt: moment, action: action, undone: nil, deviceID: "mac"))
        }
        for _ in 0..<9 { add(.pour(450)) }
        for habit in ["workout", "walk", "bibleReading"] { add(.habit(habit, true)) }
        add(.diet("clean"))
        if number < extra { add(.habit("walk", true)) }
    }
    return entries
}

let jerseyCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Jersey")!
    return calendar
}()
