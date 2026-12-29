import Foundation

// A world is one `TrackerModel` with its own folder, its own reminders and its own server. The
// tests keep two, one built from the package as it was at c419efb and one from today's code,
// and do the same things to both. Nothing in this file names either module: `NewWorld.swift`
// and `OldWorld.swift` are the same glue written once for each.

struct ServerDown: LocalizedError {
    var errorDescription: String? { "The server could not be reached." }
}

@MainActor final class TestClock {
    var now: Date
    init(_ now: Date) { self.now = now }
}

/// Lines something wrote since they were last read.
@MainActor final class Lines {
    private var lines: [String] = []
    func add(_ line: String) { lines.append(line) }
    func take() -> [String] {
        defer { lines = [] }
        return lines
    }
}

/// Each world makes its own identifiers for its device, its challenge and its entries, at
/// random. Naming every identifier by where it first appears ("#0", "#1") leaves two texts equal
/// exactly when the worlds differ in nothing but those random values.
struct Names {
    private var known: [String: String] = [:]
    private nonisolated(unsafe) static let pattern = try! NSRegularExpression(
        pattern: "[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}")

    mutating func neutral(_ text: String) -> String {
        let source = text as NSString
        var result = "", last = 0
        for match in Self.pattern.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            result += source.substring(with: NSRange(location: last, length: match.range.location - last))
            let id = source.substring(with: match.range).uppercased()
            if known[id] == nil { known[id] = "#\(known.count)" }
            result += known[id]!
            last = match.range.location + match.range.length
        }
        return result + source.substring(from: last)
    }
}

/// The server one model talks to. It answers in neither module's types and writes down every
/// request: which, in what order, and with what body.
@MainActor final class ScriptedServer {
    var record: RecordSpec?
    private(set) var rows: [EventSpec] = []
    private(set) var log: [String] = []
    private let clock: TestClock
    /// Requests are counted from `begin()`: 0 is the first one of a sync.
    private var request = 0
    /// These requests fail before the server did anything.
    var down: Set<Int> = []
    /// These requests are carried out, and their answer never arrives.
    var lostReplies: Set<Int> = []
    /// Something that happens while the model waits for this request.
    var during: [Int: () -> Void] = [:]
    /// Rows the transport could not read and left out.
    var skipped = 0
    /// What the events request answers instead of the rows it holds.
    var answer: (([EventSpec]) -> [EventSpec])?
    /// What the settings request answers instead of the row it holds.
    var settings: ((RecordSpec?) -> RecordSpec?)?
    /// How far the server's clock is behind the device's.
    var behind: TimeInterval = 0
    /// Something that happens while the model waits for the history, whichever request that is.
    var duringEvents: (() -> Void)?

    /// Times each stretch the model runs between two waits (`SyncBenchmark.swift`).
    var watch: Stopwatch?

    init(clock: TestClock) { self.clock = clock }

    func begin() {
        request = 0
        down = []; lostReplies = []; during = [:]
        skipped = 0; answer = nil; settings = nil; behind = 0; duringEvents = nil
    }

    private func enter(_ line: String) async throws -> Int {
        let number = request
        request += 1
        log.append(line)
        watch?.stop()
        // The model really waits here: whatever else is due on the main actor runs first.
        await Task.yield()
        during[number]?()
        watch?.start()
        if down.contains(number) { throw ServerDown() }
        return number
    }

    private func leave(_ number: Int) throws {
        if lostReplies.contains(number) { throw ServerDown() }
    }

    func fetchChallenge(owner: UUID) async throws -> RecordSpec? {
        let number = try await enter("fetchChallenge \(owner)")
        try leave(number)
        return settings.map { $0(record) } ?? record
    }

    func insert(_ record: RecordSpec, body: String) async throws {
        let number = try await enter("insertChallenge \(body)")
        if self.record == nil { self.record = record }
        try leave(number)
    }

    func upload(_ events: [EventSpec], owner: UUID, body: String) async throws {
        let number = try await enter("upload for \(owner), \(events.count) entries: \(body)")
        for var event in events where !rows.contains(where: { $0.activity.id == event.activity.id }) {
            event.receivedAt = serverTime(clock.now.addingTimeInterval(0.25 - behind))
            rows.append(event)
        }
        try leave(number)
    }

    func fetchEvents(owner: UUID, challenge: UUID) async throws -> (events: [EventSpec], skipped: Int) {
        let number = try await enter("fetchEvents \(owner) \(challenge)")
        try leave(number)
        let landing = duringEvents
        duringEvents = nil
        landing?()
        let held = rows.filter { $0.owner == owner && $0.challenge == challenge }
        return (answer.map { $0(held) } ?? held, skipped)
    }

    /// Another device's entry reaches the server.
    func add(_ event: EventSpec) { rows.append(event) }

    func takeLog(from index: Int) -> [String] { Array(log[index...]) }
}

/// Processor time the current thread has used, and the longest stretch between `start` and `stop`.
final class Stopwatch {
    private var began: UInt64 = 0
    private(set) var longest: UInt64 = 0
    static var thread: UInt64 { clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) }
    func reset() { longest = 0 }
    func start() { began = Self.thread }
    func stop() { longest = max(longest, Self.thread - began) }
}

/// What a person does in the app, in neither module's type.
enum Tap {
    case start
    case glass, water(Int), custom(String), undo
    case habit(String), diet(String)
    case addExtra(String, weekdays: [Int]?, every: Int?)
    /// By place in the day's list, since each world names its extras itself.
    case toggleExtra(Int), archiveExtra(Int), renameExtra(Int, String)
    case scheduleExtra(Int, weekdays: [Int]?, every: Int?)
    case waterGoal(Int, Int), target(String, String, Int?)
    /// A day this many days back, then the right to correct it, then back to today.
    case showDay(Int), edit, today
    case refresh, reload, dismiss
}

enum AccessKind: CaseIterable {
    /// The model keeps its own store, as the Mac app does.
    case none
    /// Every transaction reads the file again.
    case fresh
    /// The file is read again only when it is no longer the file last seen, as the iPhone does.
    case remembering
}

@MainActor final class World {
    let directory = temporaryDirectory()
    let owner: UUID
    let server: ScriptedServer
    let centre = Lines()
    var names = Names()
    private var reported = 0
    private var pendingReminders = "none"
    /// What the last tap answered: the reason nothing was saved, if it gave one.
    var answers: [String] = []
    var challengeStart = Date(timeIntervalSince1970: 0)
    var zone = jersey
    /// What this world has shown so far, for checking that the stories met what they set out to.
    private(set) var seen: Set<String> = []

    var activate: (UUID?) -> Void = { _ in }
    var tap: (Tap) -> Void = { _ in }
    var sync: (Bool) async -> Void = { _ in }
    var settle: () async -> Void = {}
    var state: () -> [String] = { [] }
    /// Today's code reads the fetched entries' receipt times on another thread before it merges
    /// them: one more wait, after the history has arrived. `whilePreparing` happens during it.
    var prepares = false
    var whilePreparing: (() -> Void)?
    /// How often the views were told the store had changed.
    var publications: () -> Int = { 0 }

    /// Something that happens after the history has been fetched and before it is merged: for
    /// the code at c419efb that is the end of the fetch, for today's the preparation.
    func betweenFetchAndMerge(_ body: (() -> Void)?) {
        if prepares { whilePreparing = body } else { server.duringEvents = body }
    }

    init(owner: UUID, clock: TestClock) {
        self.owner = owner
        server = ScriptedServer(clock: clock)
    }

    func cleanUp() { try? FileManager.default.removeItem(at: directory) }

    var file: URL { historyFile(owner, in: directory) }

    /// Everything a person, the server or the disk could tell of this world since the last
    /// report, with every identifier named by where it first appears.
    func report() -> String {
        var lines = server.takeLog(from: reported)
        reported = server.log.count
        lines.append("server holds \(server.rows.count) entries")
        lines += answers
        answers = []
        lines += state()
        // What the notification centre is left holding. How many times it was told to forget
        // everything on the way there depends on when the reminders' own task happens to run
        // between two waits of a sync, in the code at c419efb as well; where it ends does not.
        for line in centre.take() { pendingReminders = line == "reminders cancelled" ? "none" : line }
        lines.append("notification centre: \(pendingReminders)")
        for line in lines where ["sync error: ", "celebration: ", "clock warning: ", "skipped: ", "error: ", "answered: ", "sync state: "]
            .contains(where: line.hasPrefix) {
            seen.insert(String(line.prefix(48)))
        }
        var text = names.neutral(lines.joined(separator: "\n"))
        text += "\n" + saved()
        return text
    }

    private func saved() -> String {
        var lines: [String] = []
        let fm = FileManager.default
        let found = ((try? fm.contentsOfDirectory(atPath: directory.path)) ?? []).map { names.neutral($0) }.sorted()
        lines.append("files: \(found)")
        if let data = try? Data(contentsOf: file),
           var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let waiting = (object.removeValue(forKey: "pendingIDs") as? [String]) ?? []
            if let rest = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted]) {
                lines.append(names.neutral(String(decoding: rest, as: UTF8.self)))
            }
            // A set, written in no order: every member has a name by now.
            lines.append("waiting on disk: \(waiting.map { names.neutral($0) }.sorted())")
        } else {
            lines.append("no history on disk")
        }
        let ledger = directory.appendingPathComponent("celebrations-\(owner.uuidString).json")
        if let data = try? Data(contentsOf: ledger), let seen = try? JSONDecoder().decode([String].self, from: data) {
            lines.append("celebrated: \(seen.map { names.neutral($0) }.sorted())")
        }
        return lines.joined(separator: "\n")
    }
}

/// Where two reports first part, for a failure a person can read.
func firstDifference(_ old: String, _ new: String) -> String {
    let before = old.split(separator: "\n", omittingEmptySubsequences: false)
    let after = new.split(separator: "\n", omittingEmptySubsequences: false)
    for index in 0..<max(before.count, after.count) {
        let was = index < before.count ? String(before[index]) : "(nothing)"
        let now = index < after.count ? String(after[index]) : "(nothing)"
        if was != now { return "line \(index): was «\(was)», is «\(now)»" }
    }
    return "no difference"
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
