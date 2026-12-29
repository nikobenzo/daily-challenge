import Foundation
import Testing

// `TrackerModel`, the coordinator the Mac and the iPhone share: taps, the four requests of a
// sync and what the app is shown. Two worlds, one run by the package as it was at c419efb and
// one by today's code, are taken through the same seeded story: taps, another device's
// entries, syncs that go well and syncs that meet trouble. After every step both must have
// sent the same requests in the same order with the same bodies, publish the same state, and
// hold the same file.

/// What a sync meets.
enum Trouble {
    case none
    /// The n-th request fails, and the server did nothing.
    case down(Int)
    /// The n-th request is carried out and its answer is lost.
    case lostReply(Int)
    /// A tap lands while the model waits for the n-th request.
    case tapDuring(Int, Tap)
    /// The history comes back in another order, cut short, or with a row twice.
    case shuffled(UInt64), short(UInt64), twice
    /// One row of the history is wrong, in the n-th way.
    case badRow(Int)
    /// Rows the transport could not read.
    case skipped(Int)
    /// The settings row is another challenge's, another account's, starts on another day, is
    /// in a zone written another way, or is gone.
    case otherChallenge, otherOwner, laterStart, strangeZone, vanished
    /// The account changes while the model waits for the n-th request.
    case leaveDuring(Int)
    /// The device's clock is days ahead of the server's.
    case clockAhead
}

enum Step {
    case tap(Tap)
    case wait(TimeInterval)
    /// Another device's entry reaches the server.
    case remote(ActivitySpec)
    case sync(force: Bool, Trouble)
    /// Signed out and in again.
    case leaveAndReturn
}

struct Story {
    let owner = UUID(uuidString: "6F1C2A43-0B55-4B5E-9F3D-2C1A7E9B4D10")!
    let other = UUID(uuidString: "0B9A7C1E-52D4-4F0A-8E21-5D3C9A7B6E44")!
    let zone: TimeZone
    let start: Date
    let opening: Date
    /// The server already holds a challenge another device started, with these entries.
    let adopted: (settings: UUID, entries: [ActivitySpec])?
    var steps: [Step] = []
    /// Identifiers for rows a story forges.
    let forged: [UUID]

    init(seed: Int, length: Int = 70) {
        var rng = Random(UInt64(70_000 + seed))
        var maker = HistoryMaker(seed: UInt64(80_000 + seed), zone: seed % 4 == 3 ? newYork : jersey, days: 12)
        zone = maker.calendar.timeZone
        start = maker.start
        opening = maker.day(3).addingTimeInterval(10 * 3_600)
        forged = (0..<4).map { _ in rng.uuid() }
        // Most stories first let both sides agree on the challenge, so that trouble met later
        // passes. The others take their chances, and may end with two challenges for good.
        let settled = seed % 5 != 4
        if seed % 3 == 1 {
            var entries: [ActivitySpec] = []
            for _ in 0..<rng.int(0...30) { entries.append(maker.valid(beside: entries, devices: ["mac", "tablet"])) }
            maker.accept(entries)
            adopted = (rng.uuid(), entries)
            if settled { steps = [.sync(force: true, .none)] }
        } else {
            adopted = nil
            // Setup is refused until the server has been asked, then allowed.
            steps = [.tap(.start), .sync(force: true, .none), .tap(.start)]
            if settled { steps.append(.sync(force: true, .none)) }
        }
        let titles = ["Stretch", "Read a chapter", "Call family", "Tidy desk", " ", "Journal"]
        func tap(_ rng: inout Random) -> Tap {
            switch rng.int(0...29) {
            case 0...7: .glass
            case 8: .water(rng.pick([150, 250, 900, 0, -5]))
            case 9: .custom(rng.pick(["330", " 250 ", "a lot", "0"]))
            case 10, 11: .undo
            case 12...15: .habit(rng.pick(["workout", "walk", "bibleReading"]))
            case 16, 17: .diet(rng.pick(["clean", "clean", "missed", "pending"]))
            case 18: .addExtra(rng.pick(titles), weekdays: nil, every: nil)
            case 19: rng.chance(0.5) ? .addExtra(rng.pick(titles), weekdays: [1, 3, 5], every: nil)
                : .addExtra(rng.pick(titles), weekdays: nil, every: rng.int(1...3))
            case 20, 21: .toggleExtra(rng.int(0...3))
            case 22: .archiveExtra(rng.int(0...3))
            case 23: .renameExtra(rng.int(0...3), rng.pick(titles))
            case 24: .scheduleExtra(rng.int(0...3), weekdays: rng.chance(0.5) ? [2, 4] : nil, every: nil)
            case 25: .waterGoal(rng.pick([1_000, 2_000, 3_000, 9_000]), rng.pick([250, 450]))
            case 26: .target(rng.pick(["walk", "workout", "bibleReading"]), rng.pick(["Yoga", "Run", ""]), rng.pick([nil, 30, 2]))
            case 27: rng.pick([.showDay(1), .showDay(2), .showDay(9), .edit, .today])
            case 28: rng.pick([.refresh, .reload, .dismiss])
            default: .start
            }
        }
        for _ in 0..<length {
            switch rng.int(0...99) {
            case 0..<40: steps.append(.tap(tap(&rng)))
            case 40..<48: steps.append(.wait(rng.pick([1, 30, 61, 600, 3_600, 7_200, 20_000, 86_400])))
            case 48..<58:
                let entry = maker.valid(devices: ["mac", "tablet", "0-old"])
                maker.accept([entry])
                steps.append(.remote(entry))
            case 58..<62:
                // A day finished in one go, so that completing it is seen.
                steps += [.tap(.today), .tap(.waterGoal(1_000, 250))] + (0..<4).map { _ in .tap(.water(250)) }
                steps += ["workout", "walk", "bibleReading"].map { .tap(.habit($0)) } + [.tap(.diet("clean"))]
            case 62..<64: steps.append(.leaveAndReturn)
            default:
                let trouble: Trouble = switch rng.int(0...31) {
                case 0...9: .none
                case 10, 11: .down(rng.int(0...3))
                case 12, 13: .lostReply(rng.int(0...3))
                case 14...17: .tapDuring(rng.int(0...3), rng.pick([.glass, .habit("walk"), .undo, .water(330), .diet("clean")]))
                case 18: .shuffled(rng.next())
                case 19: .short(rng.next())
                case 20: .twice
                case 21...23: .badRow(rng.int(0...9))
                case 24: .skipped(rng.int(1...3))
                case 25: .otherChallenge
                case 26: .otherOwner
                case 27: rng.chance(0.5) ? .laterStart : .strangeZone
                case 28: .vanished
                case 29, 30: .leaveDuring(rng.int(0...3))
                default: .clockAhead
                }
                steps.append(.sync(force: rng.chance(0.75), trouble))
            }
        }
        // And a quiet end: everything sent, everything fetched, twice.
        steps += [.sync(force: true, .none), .sync(force: true, .none)]
    }
}

@MainActor private func prepare(_ world: World, for story: Story) {
    world.challengeStart = story.start
    world.zone = story.zone
    if let adopted = story.adopted {
        world.server.record = RecordSpec(id: adopted.settings, owner: story.owner,
                                         start: story.start.timeIntervalSince1970, zone: story.zone.identifier)
        for entry in adopted.entries {
            world.server.add(EventSpec(activity: entry, owner: story.owner, challenge: adopted.settings,
                                       receivedAt: serverTime(entry.recordedAt.addingTimeInterval(2))))
        }
    }
    world.activate(story.owner)
}

@MainActor private func take(_ step: Step, in world: World, story: Story) async {
    let server = world.server
    switch step {
    case .tap(let tap): world.tap(tap)
    case .wait: break
    case .remote(let entry):
        guard let challenge = server.record?.id else { return }
        server.add(EventSpec(activity: entry, owner: story.owner, challenge: challenge,
                             receivedAt: serverTime(entry.recordedAt.addingTimeInterval(1.5))))
    case .leaveAndReturn:
        world.activate(nil)
        world.activate(story.owner)
    case .sync(let force, let trouble):
        server.begin()
        let held = server.record
        // A row to add to the answer, made from the first one the server holds.
        func forgery(_ change: @escaping (inout EventSpec) -> Void) -> ([EventSpec]) -> [EventSpec] {
            { rows in
                guard var copy = rows.first else { return rows }
                change(&copy)
                return rows + [copy]
            }
        }
        func invented(_ action: ActionSpec, day: Date, undone: UUID? = nil) -> ([EventSpec]) -> [EventSpec] {
            { rows in
                guard let challenge = held?.id else { return rows }
                let entry = ActivitySpec(id: story.forged[0], day: day, recordedAt: story.start.addingTimeInterval(90_000),
                                         action: action, undone: undone, deviceID: "tablet")
                return rows + [EventSpec(activity: entry, owner: story.owner, challenge: challenge,
                                         receivedAt: serverTime(entry.recordedAt))]
            }
        }
        switch trouble {
        case .none: break
        case .down(let request): server.down = [request]
        case .lostReply(let request): server.lostReplies = [request]
        case .tapDuring(let request, let tap): server.during[request] = { [unowned world] in world.tap(tap) }
        case .shuffled(let seed): server.answer = { rows in var rng = Random(seed); return rng.shuffled(rows) }
        case .short(let seed): server.answer = { rows in var rng = Random(seed); return rows.filter { _ in rng.chance(0.7) } }
        case .twice: server.answer = { rows in rows + rows.prefix(2) }
        case .skipped(let count): server.skipped = count
        case .badRow(let way):
            switch way {
            case 0: server.answer = forgery { $0.owner = story.other }
            case 1: server.answer = forgery { $0.challenge = story.forged[1] }
            case 2: server.answer = forgery { $0.rowID = story.forged[2] }
            case 3: server.answer = forgery { $0.receivedAt = nil }
            case 4: server.answer = forgery { $0.receivedAt = "yesterday" }
            case 5: server.answer = forgery { $0.activity.id = story.forged[3]; $0.activity.deviceID = "" }
            case 6: server.answer = forgery { $0.activity.recordedAt = $0.activity.recordedAt.addingTimeInterval(1) }
            case 7: server.answer = invented(.undo, day: story.start, undone: story.forged[1])
            case 8: server.answer = invented(.pour(450), day: story.start.addingTimeInterval(-86_400 * 3))
            default: server.answer = invented(.setExtra(story.forged[2], true), day: story.start)
            }
        case .otherChallenge:
            server.settings = { _ in RecordSpec(id: story.forged[1], owner: story.owner, start: story.start.timeIntervalSince1970, zone: story.zone.identifier) }
        case .otherOwner:
            server.settings = { $0.map { RecordSpec(id: $0.id, owner: story.other, start: $0.start, zone: $0.zone) } }
        case .laterStart:
            server.settings = { $0.map { RecordSpec(id: $0.id, owner: $0.owner, start: $0.start + 86_400, zone: $0.zone) } }
        case .strangeZone:
            server.settings = { $0.map { RecordSpec(id: $0.id, owner: $0.owner, start: $0.start, zone: "UTC") } }
        case .vanished: server.settings = { _ in nil }
        case .leaveDuring(let request): server.during[request] = { [unowned world] in world.activate(story.other) }
        case .clockAhead: server.behind = 864_000
        }
        await world.sync(force)
        server.begin()
        if case .leaveDuring = trouble { world.activate(story.owner) }
    }
}

/// Takes both worlds through a story and compares them after every step.
@MainActor func tell(_ story: Story, access: AccessKind, label: String) async -> (old: World, new: World) {
    let clock = TestClock(story.opening)
    let old = makeOldWorld(owner: story.owner, clock: clock, access: access)
    let new = makeNewWorld(owner: story.owner, clock: clock, access: access)
    prepare(old, for: story)
    prepare(new, for: story)
    func compare(_ moment: String) async {
        await old.settle()
        await new.settle()
        let was = old.report(), now = new.report()
        #expect(was == now, "\(label), \(moment): \(firstDifference(was, now))")
    }
    await compare("at the start")
    for (index, step) in story.steps.enumerated() {
        if case .wait(let seconds) = step { clock.now = clock.now.addingTimeInterval(seconds) }
        await take(step, in: old, story: story)
        await take(step, in: new, story: story)
        await compare("after step \(index) (\(step))")
    }
    return (old, new)
}

/// One test over every story, so that it can also say what the stories met between them.
/// `DC_STORY_SEED=7 swift test --filter theSameStories` tells one story alone.
@Test @MainActor func theSameStoriesLeaveTheSameRequestsStateAndFiles() async {
    let only = ProcessInfo.processInfo.environment["DC_STORY_SEED"].flatMap(Int.init)
    var seen: Set<String> = []
    var requests = 0
    var quietSyncs = 0
    for seed in only.map({ $0...$0 }) ?? 0...44 {
        let story = Story(seed: seed)
        let access = AccessKind.allCases[seed % 3]
        let worlds = await tell(story, access: access, label: "seed \(seed), \(access)")
        seen.formUnion(worlds.old.seen)
        requests += worlds.old.server.log.count
        // Every story ends with two quiet syncs. One more: where the code at c419efb wrote the
        // file again (so the sync went through and merged), today's code leaves it alone.
        let before = (old: FileStamp(worlds.old.file), new: FileStamp(worlds.new.file))
        await worlds.old.sync(true)
        await worlds.new.sync(true)
        await worlds.old.settle()
        await worlds.new.settle()
        if before.old != nil, FileStamp(worlds.old.file) != before.old {
            quietSyncs += 1
            #expect(FileStamp(worlds.new.file) == before.new, "seed \(seed): a sync that brought nothing wrote the file")
        }
        let was = worlds.old.report(), now = worlds.new.report()
        #expect(was == now, "seed \(seed), after one more quiet sync: \(firstDifference(was, now))")
        #expect(worlds.old.server.log.count > 20, "seed \(seed) made few requests")
        worlds.old.cleanUp()
        worlds.new.cleanUp()
    }
    if ProcessInfo.processInfo.environment["DC_STORY_SEEN"] != nil { print("requests \(requests)\n" + seen.sorted().joined(separator: "\n")) }
    guard only == nil else { return }
    #expect(requests > 3_000)
    #expect(quietSyncs > 30, "only \(quietSyncs) stories ended in a sync that merged")
    // Between them the stories met every refusal, every state and a finished day.
    for expected in ["sync error: The server could not be reached.", "sync error: Different challenges were found",
                     "sync error: A challenge sync record is invalid", "sync error: The sync session or record belongs",
                     "sync error: An activity ID was reused", "sync error: Only days from the challenge start",
                     "sync error: That extra doesn't exist", "celebration: daily", "clock warning: true",
                     "skipped: 1", "skipped: 3", "sync state: synced", "sync state: savedLocally", "sync state: unavailable",
                     "sync state: awaitingCheck", "error: Check the server before setup", "error: Could not save.",
                     "answered: saved", "answered: An extra's name must be", "answered: A goal needs a name"] {
        #expect(seen.contains { $0.hasPrefix(expected) }, "no story met «\(expected)»")
    }
}
