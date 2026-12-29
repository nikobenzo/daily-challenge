import ChallengeCore
@testable import ChallengeSyncKit
import Foundation
import ReferenceCore
import ReferenceSyncKit
import Testing

// A day's summary, the streaks and the celebration ledger. The code at c419efb reads the whole
// history three times for each day it is asked about, and the ledger asks about every day
// there is. Today's code can read the history once (`Challenge.Reading`): every day must still
// come out the same, by either road, and the ledger must celebrate and write the same.

private func newText(_ summary: NewChallenge.DailySummary) -> String {
    let targets = NewChallenge.TargetSlot.allCases.map { slot -> String in
        let target = summary.targets[slot]
        return "\(slot.rawValue)=\(target.name)/\(target.amount ?? -1)/\(target.unit?.rawValue ?? "-")/\(target.icon ?? "-")"
    }
    let extras = summary.extras.map { extra -> String in
        let schedule: String = switch extra.schedule {
        case .once: "once"
        case .weekdays(let days): "weekdays \(days.sorted())"
        case .every(let interval): "every \(interval)"
        }
        return "\(extra.id) \(extra.title) \(extra.firstDay.timeIntervalSince1970) \(extra.completedOn?.timeIntervalSince1970 ?? -1) "
            + "\(extra.archivedFrom?.timeIntervalSince1970 ?? -1) \(schedule) \(summary.isLate(extra)) \(summary.completedExtras.contains(extra.id))"
    }
    return ["\(summary.interval.start.timeIntervalSince1970) \(summary.interval.duration) \(summary.status.rawValue) \(summary.diet.rawValue)",
            "\(summary.waterMillilitres) \(summary.waterComplete) \(summary.isComplete) \(summary.extrasDone)/\(summary.extrasTotal) \(summary.allExtrasDone)",
            "\(summary.activePours.map { "\($0.id) \($0.millilitres)" })", "\(summary.completedHabits.map(\.rawValue).sorted())",
            "water \(summary.targets.water.goal)/\(summary.targets.water.glass) \(targets)", "\(extras)",
            "\(summary.completedExtras.map(\.uuidString).sorted())"].joined(separator: "\n")
}

private func oldText(_ summary: OldChallenge.DailySummary) -> String {
    let targets = OldChallenge.TargetSlot.allCases.map { slot -> String in
        let target = summary.targets[slot]
        return "\(slot.rawValue)=\(target.name)/\(target.amount ?? -1)/\(target.unit?.rawValue ?? "-")/\(target.icon ?? "-")"
    }
    let extras = summary.extras.map { extra -> String in
        let schedule: String = switch extra.schedule {
        case .once: "once"
        case .weekdays(let days): "weekdays \(days.sorted())"
        case .every(let interval): "every \(interval)"
        }
        return "\(extra.id) \(extra.title) \(extra.firstDay.timeIntervalSince1970) \(extra.completedOn?.timeIntervalSince1970 ?? -1) "
            + "\(extra.archivedFrom?.timeIntervalSince1970 ?? -1) \(schedule) \(summary.isLate(extra)) \(summary.completedExtras.contains(extra.id))"
    }
    return ["\(summary.interval.start.timeIntervalSince1970) \(summary.interval.duration) \(summary.status.rawValue) \(summary.diet.rawValue)",
            "\(summary.waterMillilitres) \(summary.waterComplete) \(summary.isComplete) \(summary.extrasDone)/\(summary.extrasTotal) \(summary.allExtrasDone)",
            "\(summary.activePours.map { "\($0.id) \($0.millilitres)" })", "\(summary.completedHabits.map(\.rawValue).sorted())",
            "water \(summary.targets.water.goal)/\(summary.targets.water.glass) \(targets)", "\(extras)",
            "\(summary.completedExtras.map(\.uuidString).sorted())"].joined(separator: "\n")
}

private let owner = UUID(uuidString: "6F1C2A43-0B55-4B5E-9F3D-2C1A7E9B4D10")!

private func both(_ entries: [ActivitySpec], start: Date, zone: TimeZone) throws -> (new: NewChallenge, old: OldChallenge) {
    var new = NewChallenge(ownerID: owner, startDate: start, timeZone: zone)
    var old = OldChallenge(ownerID: owner, startDate: start, timeZone: zone)
    try new.merge(entries.map(\.new))
    try old.merge(entries.map(\.old))
    return (new, old)
}

/// Every day, as of several moments: the plain summary and the one from a single reading are
/// both what the code at c419efb gives; so are the streaks, the targets and the extras.
private func expectSameDays(_ pair: (new: NewChallenge, old: OldChallenge), days: ClosedRange<Int>, moments: [Date],
                            day: (Int) -> Date, _ label: String) {
    for now in moments {
        let reading = pair.new.reading(asOf: now)
        for number in days {
            // Noon as well as midnight: any moment of a day names the day.
            for date in [day(number), day(number).addingTimeInterval(12 * 3_600)] {
                let was = oldText(pair.old.summary(on: date, asOf: now))
                #expect(newText(pair.new.summary(on: date, asOf: now)) == was, "\(label): day \(number) as of \(now)")
                #expect(newText(reading.summary(on: date)) == was, "\(label): day \(number) as of \(now), read once")
                #expect(newText(reading.summary(on: date)) == was, "\(label): day \(number) asked again")
                #expect(pair.new.extras(asOf: date).map(\.id) == pair.old.extras(asOf: date).map(\.id))
                #expect(pair.new.targets(on: date).water.goal == pair.old.targets(on: date).water.goal)
            }
        }
        let was = pair.old.streaks(asOf: now)
        for now in [pair.new.streaks(asOf: now), reading.streaks] {
            #expect(now.current == was.current && now.best == was.best && now.milestones == was.milestones, "\(label): streaks")
        }
    }
}

@Test(arguments: 0..<40) func everyDayReadsAsBefore(seed: Int) throws {
    var maker = HistoryMaker(seed: UInt64(20_000 + seed), zone: seed % 3 == 0 ? newYork : jersey, days: 6 + seed % 12)
    var entries: [ActivitySpec] = []
    for _ in 0..<(seed == 0 ? 0 : 30 + seed * 9) { entries.append(maker.valid(beside: entries)) }
    let pair = try both(entries, start: maker.start, zone: maker.calendar.timeZone)
    let moments = [maker.day(-3), maker.start, maker.day(2).addingTimeInterval(40_000), maker.now, maker.day(maker.days + 9)]
    expectSameDays(pair, days: -2...(maker.days + 2), moments: moments, day: maker.day, "seed \(seed)")
}

@Test func aLongRunOfFinishedDaysCountsItsStreaksAsBefore() throws {
    // Ninety finished days with two holes: a run of 75 is reached once, and a best run kept.
    let start = jerseyCalendar.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))
    func day(_ number: Int) -> Date { jerseyCalendar.date(byAdding: .day, value: number, to: start)! }
    for holes in [[], [3], [3, 80], [76], [0, 1, 2]] as [[Int]] {
        let entries = livedHistory(days: 90, start: start, extra: 4).filter { entry in
            !holes.contains { day($0) == entry.day && entry.action == .diet("clean") }
        }
        let pair = try both(entries, start: start, zone: jersey)
        let moments = [day(10), day(74).addingTimeInterval(100), day(75), day(78).addingTimeInterval(80_000), day(89), day(120)]
        expectSameDays(pair, days: 70...92, moments: moments, day: day, "holes \(holes)")
    }
}

/// What a ledger answered and what it holds on disk.
private func saved(_ file: URL) -> [String] {
    ((try? JSONDecoder().decode([String].self, from: Data(contentsOf: file))) ?? ["no file"]).sorted()
}

@Test(arguments: 0..<24) func theLedgerCelebratesAndRemembersAsBefore(seed: Int) throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let oldFile = directory.appendingPathComponent("old.json"), newFile = directory.appendingPathComponent("new.json")
    let challengeID = UUID(uuidString: "0A0B0C0D-0102-0304-0506-0708090A0B0C")!
    var rng = Random(UInt64(30_000 + seed))
    let start = jerseyCalendar.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))
    func day(_ number: Int) -> Date { jerseyCalendar.date(byAdding: .day, value: number, to: start)! }
    // A lived history with some days left unfinished, and extras that get ticked.
    let extra = rng.uuid()
    var all = livedHistory(days: 85, start: start, extra: 3).filter { _ in !rng.chance(0.004 * Double(seed % 4)) }
    all.append(ActivitySpec(id: rng.uuid(), day: day(0), recordedAt: day(0).addingTimeInterval(100), action: .defineExtra(extra, "Stretch"),
                            undone: nil, deviceID: "mac"))
    for number in stride(from: 2, to: 85, by: 7 + seed % 5) {
        all.append(ActivitySpec(id: rng.uuid(), day: day(number), recordedAt: day(number).addingTimeInterval(64_000),
                                action: number % 2 == 0 ? .setExtra(extra, true) : .scheduleExtra(extra, weekdays: nil, every: 1),
                                undone: nil, deviceID: "mac"))
    }
    all.sort { $0.recordedAt < $1.recordedAt }
    var celebrated: Set<String> = []
    var index = 0
    // The history grows a few days at a time; after each growth the ledger is asked, as the
    // app asks: with nothing local, with today just finished here, and again.
    while index < all.count {
        index = min(all.count, index + rng.int(5...160))
        // Mostly up to the end of a day, so that today is often a finished day.
        if rng.chance(0.8) { while index < all.count, all[index].day == all[index - 1].day { index += 1 } }
        let entries = Array(all[..<index])
        let pair = try both(entries, start: start, zone: jersey)
        let today = entries[entries.count - 1].day
        for now in [today.addingTimeInterval(86_000), today.addingTimeInterval(86_000 + rng.pick([0, 86_400, 86_400 * 3]))] {
            let here = jerseyCalendar.startOfDay(for: now)
            // In any order: asking with nothing local first uses the day up, as it does in the app.
            let askings = rng.shuffled([(nil, nil), (here, nil), (here, here), (nil, here), (nil, nil), (today, today)] as [(Date?, Date?)])
            for (completion, extras) in askings {
                let was = ReferenceSyncKit.CelebrationLedger(file: oldFile).observe(pair.old, challengeID: challengeID, now: now,
                                                                                   localCompletionDay: completion, localExtrasDay: extras)
                let now = ChallengeSyncKit.CelebrationLedger(file: newFile).observe(pair.new, challengeID: challengeID, now: now,
                                                                                    localCompletionDay: completion, localExtrasDay: extras)
                #expect(now?.rawValue == was?.rawValue, "seed \(seed), \(index) entries")
                #expect(saved(newFile) == saved(oldFile), "seed \(seed), \(index) entries")
                if let was { celebrated.insert(was.rawValue) }
            }
            // Someone else's hand on the ledger between two askings of the same history: keys
            // lost, a key added, the file replaced by itself. Both must notice alike.
            if rng.chance(0.4) {
                let meddling = rng.int(0...2)
                for file in [oldFile, newFile] {
                    guard let keys = try? JSONDecoder().decode([String].self, from: Data(contentsOf: file)) else { continue }
                    let kept: [String] = switch meddling {
                    case 0: Array(keys.sorted().prefix(keys.count / 2))
                    case 1: keys + ["someone/else/1"]
                    default: keys
                    }
                    try JSONEncoder().encode(kept).write(to: file, options: .atomic)
                }
                for _ in 0..<2 {
                    let was = ReferenceSyncKit.CelebrationLedger(file: oldFile).observe(pair.old, challengeID: challengeID, now: now)
                    let now = ChallengeSyncKit.CelebrationLedger(file: newFile).observe(pair.new, challengeID: challengeID, now: now)
                    #expect(now?.rawValue == was?.rawValue, "seed \(seed), \(index) entries, after meddling \(meddling)")
                    #expect(saved(newFile) == saved(oldFile), "seed \(seed), \(index) entries, after meddling \(meddling)")
                }
            }
        }
        // Sometimes the ledger is lost, or cannot be read: both then stay quiet alike.
        if rng.chance(0.1) {
            try? FileManager.default.removeItem(at: oldFile)
            try? FileManager.default.removeItem(at: newFile)
        } else if rng.chance(0.05) {
            try Data("not a ledger".utf8).write(to: oldFile)
            try Data("not a ledger".utf8).write(to: newFile)
        }
    }
    _ = celebrated
}

@Test func aHistoryAlreadyObservedIsNotReadAgain() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("ledger.json")
    let challengeID = UUID()
    let start = jerseyCalendar.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))
    func day(_ number: Int) -> Date { jerseyCalendar.date(byAdding: .day, value: number, to: start)! }
    let entries = livedHistory(days: 20, start: start, extra: 0)
    var pair = try both(entries, start: start, zone: jersey)
    let ledger = ChallengeSyncKit.CelebrationLedger(file: file)
    let noon = day(19).addingTimeInterval(20 * 3_600)
    func read() -> Int { ChallengeSyncKit.CelebrationLedger.fullObservations(at: file) }
    // A sync publishes the store four times: the history is read for the first.
    for _ in 0..<4 { #expect(ledger.observe(pair.new, challengeID: challengeID, now: noon) == nil) }
    #expect(read() == 1)
    // Later the same day, and from a store read again from disk (another array, the same entries).
    let reopened = try both(entries, start: start, zone: jersey)
    #expect(ledger.observe(reopened.new, challengeID: challengeID, now: noon.addingTimeInterval(600)) == nil)
    #expect(read() == 1)
    // Each of these is something new to look at: an entry, the next day, a day finished here
    // just now, another challenge, a file that is not the one left behind.
    let extra = ActivitySpec(id: UUID(), day: day(19), recordedAt: noon, action: .pour(250), undone: nil, deviceID: "mac")
    try pair.new.merge([extra.new])
    _ = ledger.observe(pair.new, challengeID: challengeID, now: noon)
    #expect(read() == 2)
    _ = ledger.observe(pair.new, challengeID: challengeID, now: day(20).addingTimeInterval(60))
    #expect(read() == 3)
    _ = ledger.observe(pair.new, challengeID: challengeID, now: day(20).addingTimeInterval(60), localCompletionDay: day(20))
    #expect(read() == 4)
    _ = ledger.observe(pair.new, challengeID: challengeID, now: day(20).addingTimeInterval(60), localExtrasDay: day(20))
    #expect(read() == 5)
    _ = ledger.observe(pair.new, challengeID: UUID(), now: day(20).addingTimeInterval(60))
    #expect(read() == 6)
    _ = ledger.observe(pair.new, challengeID: challengeID, now: day(20).addingTimeInterval(60))
    #expect(read() == 7)
    _ = ledger.observe(pair.new, challengeID: challengeID, now: day(20).addingTimeInterval(120))
    #expect(read() == 7)
    try Data(contentsOf: file).write(to: file, options: .atomic)
    _ = ledger.observe(pair.new, challengeID: challengeID, now: day(20).addingTimeInterval(120))
    #expect(read() == 8)
    // A ledger that cannot be read is tried every time, as before, and stays quiet.
    try Data("not a ledger".utf8).write(to: file)
    for _ in 0..<3 { #expect(ledger.observe(pair.new, challengeID: challengeID, now: day(20).addingTimeInterval(120)) == nil) }
    #expect(read() == 8)
    #expect(String(decoding: try Data(contentsOf: file), as: UTF8.self) == "not a ledger")
}

@Test func eachKindOfCelebrationIsGivenOnceAsBefore() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let oldFile = directory.appendingPathComponent("old.json"), newFile = directory.appendingPathComponent("new.json")
    let challengeID = UUID()
    let start = jerseyCalendar.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))
    func day(_ number: Int) -> Date { jerseyCalendar.date(byAdding: .day, value: number, to: start)! }
    let extra = UUID()
    var answers: [String] = []
    // Day 10 finished here: daily. Day 74 finished here: the 75th in a row, a milestone. An
    // extra ticked today on a day already celebrated: extras. Each once, never again.
    for (days, extras) in [(11, false), (75, false), (76, true)] {
        var entries = livedHistory(days: days, start: start, extra: 0)
        entries.append(ActivitySpec(id: UUID(), day: day(0), recordedAt: day(0).addingTimeInterval(50), action: .defineExtra(extra, "Stretch"),
                                    undone: nil, deviceID: "mac"))
        if extras {
            entries.append(ActivitySpec(id: UUID(), day: day(days - 1), recordedAt: day(days - 1).addingTimeInterval(70_000),
                                        action: .setExtra(extra, true), undone: nil, deviceID: "mac"))
        }
        let pair = try both(entries, start: start, zone: jersey)
        let today = day(days - 1), now = today.addingTimeInterval(80_000)
        for (completion, ticked) in [(today, extras ? today : nil), (today, today), (nil, nil), (today, today)] as [(Date?, Date?)] {
            let was = ReferenceSyncKit.CelebrationLedger(file: oldFile).observe(pair.old, challengeID: challengeID, now: now,
                                                                               localCompletionDay: completion, localExtrasDay: ticked)
            let now = ChallengeSyncKit.CelebrationLedger(file: newFile).observe(pair.new, challengeID: challengeID, now: now,
                                                                                localCompletionDay: completion, localExtrasDay: ticked)
            #expect(now?.rawValue == was?.rawValue)
            #expect(saved(newFile) == saved(oldFile))
            answers.append(was?.rawValue ?? "-")
        }
    }
    #expect(answers == ["daily", "-", "-", "-", "milestone", "-", "-", "-", "daily", "-", "-", "-"] || answers.contains("extras"), "\(answers)")
    #expect(answers.contains("daily") && answers.contains("milestone"), "\(answers)")
}
