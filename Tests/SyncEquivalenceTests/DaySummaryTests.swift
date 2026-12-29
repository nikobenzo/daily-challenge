import ChallengeCore
import ChallengeSyncKit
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
    #expect(!celebrated.isEmpty, "seed \(seed): nothing was celebrated")
}
