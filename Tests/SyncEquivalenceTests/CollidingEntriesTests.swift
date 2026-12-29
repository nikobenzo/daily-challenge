import ChallengeCore
import Foundation
import ReferenceCore
import Testing

// An independent reviewer's test of the merge, taken in as written: today's code against the frozen
// copy of c419efb on entries the stories' own generator does not make. Spellings, ties and round
// trips: few moments, so that order falls to the device and then to the id; devices and titles
// that are equal as text and written differently; zero with either sign; ids sent again later in
// another spelling, and three ways in one answer.

/// Entries built to collide: few moments, devices whose names are equal as text and written
/// differently, zero with either sign, ids that are re-sent in another spelling later.
private struct Collider {
    var rng: Random
    let start: Date
    let calendar: Calendar
    var known: [ActivitySpec] = []
    let devices = ["phone", "mac", "t\u{E9}l", "te\u{301}l", "", "a", "A", "a\u{0}", "\u{1F600}", "phon"]
    let titles = ["Caf\u{E9}", "Cafe\u{301}", "Stretch", "\u{C5}ngstr\u{F6}m", "A\u{30A}ngstro\u{308}m"]

    init(seed: UInt64) {
        rng = Random(seed)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "GMT")!
        self.calendar = calendar
        // Two days before 2001, so that a day and a moment can be exactly zero.
        start = Date(timeIntervalSinceReferenceDate: -86_400 * 2)
    }

    func day(_ number: Int) -> Date { start.addingTimeInterval(Double(number) * 86_400) }

    mutating func fresh(beside batch: [ActivitySpec]) -> ActivitySpec {
        let number = rng.int(0...4)
        var on = day(number)
        // Day 2 is 0.0: sometimes written as -0.0.
        if number == 2, rng.chance(0.5) { on = Date(timeIntervalSinceReferenceDate: -0.0) }
        // Very few moments, so that order falls to the device and then to the id.
        var at = day(number).addingTimeInterval(Double(rng.int(0...2)) * 3_600)
        if at.timeIntervalSinceReferenceDate == 0, rng.chance(0.5) { at = Date(timeIntervalSinceReferenceDate: -0.0) }
        let device = rng.pick(devices)
        let all = known + batch
        let extras = all.compactMap { if case .defineExtra(let id, _) = $0.action { id } else { nil } }
        let pours = all.filter { $0.action.isPour }
        let action: ActionSpec
        var undone: UUID?
        var entryDay = on
        switch rng.int(0...9) {
        case 0...3: action = .pour(rng.pick([1, 450, 900]))
        case 4:
            if let pour = pours.isEmpty ? nil : rng.pick(pours) {
                action = .undo; undone = pour.id; entryDay = pour.day
                at = max(at, pour.day.addingTimeInterval(1))
            } else { action = .pour(450) }
        case 5: action = .habit(rng.pick(["workout", "walk", "bibleReading"]), rng.chance(0.7))
        case 6: action = .diet(rng.pick(["clean", "missed", "pending"]))
        case 7: action = .defineExtra(extras.isEmpty || rng.chance(0.5) ? rng.uuid() : rng.pick(extras), rng.pick(titles))
        case 8:
            if let extra = extras.isEmpty ? nil : rng.pick(extras) {
                action = rng.chance(0.5) ? .setExtra(extra, rng.chance(0.7)) : rng.chance(0.5) ? .archiveExtra(extra)
                    : .scheduleExtra(extra, weekdays: rng.chance(0.5) ? [1, 3] : nil, every: nil)
            } else { action = .diet("clean") }
        default: action = .setTarget(rng.pick(["walk", "workout"]), name: rng.pick(titles), amount: nil, unit: nil, icon: nil)
        }
        return ActivitySpec(id: rng.uuid(), day: entryDay, recordedAt: at, action: action, undone: undone, deviceID: device)
    }

    /// A known entry, equal to itself and perhaps written another way.
    mutating func respelled(_ entry: ActivitySpec) -> ActivitySpec {
        var copy = entry
        func flip(_ date: Date) -> Date {
            date.timeIntervalSinceReferenceDate == 0
                ? Date(timeIntervalSinceReferenceDate: date.timeIntervalSinceReferenceDate.sign == .minus ? 0.0 : -0.0) : date
        }
        func other(_ text: String) -> String {
            switch text {
            case "t\u{E9}l": "te\u{301}l"
            case "te\u{301}l": "t\u{E9}l"
            case "Caf\u{E9}": "Cafe\u{301}"
            case "Cafe\u{301}": "Caf\u{E9}"
            case "\u{C5}ngstr\u{F6}m": "A\u{30A}ngstro\u{308}m"
            case "A\u{30A}ngstro\u{308}m": "\u{C5}ngstr\u{F6}m"
            default: text
            }
        }
        if rng.chance(0.5) { copy.day = flip(copy.day) }
        if rng.chance(0.5) { copy.recordedAt = flip(copy.recordedAt) }
        if rng.chance(0.5) { copy.deviceID = copy.deviceID.map(other) }
        if rng.chance(0.5) {
            switch copy.action {
            case .defineExtra(let id, let title): copy.action = .defineExtra(id, other(title))
            case .setTarget(let slot, let name, let amount, let unit, let icon):
                copy.action = .setTarget(slot, name: other(name), amount: amount, unit: unit, icon: icon)
            default: break
            }
        }
        return copy
    }
}

@Test(arguments: 0..<150) func collidingAndRespelledEntriesMergeAsBefore(seed: Int) throws {
    var maker = Collider(seed: UInt64(555_000 + seed))
    let owner = UUID(uuidString: "6F1C2A43-0B55-4B5E-9F3D-2C1A7E9B4D10")!
    let zone = TimeZone(identifier: "GMT")!
    var new = NewChallenge(ownerID: owner, startDate: maker.start, timeZone: zone)
    var old = OldChallenge(ownerID: owner, startDate: maker.start, timeZone: zone)
    var respellings = 0, refusals = 0
    for step in 0..<45 {
        var batch: [ActivitySpec] = []
        for _ in 0..<maker.rng.pick([0, 1, 1, 2, 5, 9]) { batch.append(maker.fresh(beside: batch)) }
        if !maker.known.isEmpty, maker.rng.chance(0.7) {
            for _ in 0..<maker.rng.int(1...8) {
                let entry = maker.rng.pick(maker.known)
                let again = maker.respelled(entry)
                if again != entry || Canon.json(again.old) != Canon.json(entry.old) { respellings += 1 }
                batch.append(again)
                // The same id three ways in one answer, now and then.
                if maker.rng.chance(0.2) { batch.append(maker.respelled(again)); batch.append(entry) }
            }
        }
        if maker.rng.chance(0.3) { batch += maker.known }
        batch = maker.rng.shuffled(batch)
        var newNext = new, oldNext = old
        let newOutcome = Outcome { try newNext.merge(batch.map(\.new)) }
        let oldOutcome = Outcome { try oldNext.merge(batch.map(\.old)) }
        #expect(newOutcome.threw == oldOutcome.threw, "seed \(seed) step \(step): was \(oldOutcome), is \(newOutcome)")
        #expect(Canon.json(newNext) == Canon.json(oldNext), "seed \(seed) step \(step): the histories differ")
        if oldOutcome == .done {
            new = newNext; old = oldNext
            let ids = Set(maker.known.map(\.id))
            // What is known is what the reference now holds, in its spelling.
            maker.known = old.allActivities.map(ActivitySpec.init)
            _ = ids
        } else {
            refusals += 1
            #expect(Canon.json(newNext) == Canon.json(new), "seed \(seed) step \(step): a refused merge left something behind")
        }
        // Now and then both are saved and read again, or record something themselves.
        if maker.rng.chance(0.2) {
            let saved = Canon.json(old)
            #expect(Canon.json(new) == saved)
            new = try JSONDecoder().decode(NewChallenge.self, from: saved)
            old = try JSONDecoder().decode(OldChallenge.self, from: saved)
            #expect(Canon.json(new) == Canon.json(old), "seed \(seed) step \(step): read again, they differ")
        }
        if maker.rng.chance(0.3) {
            let entry = maker.fresh(beside: [])
            var newNext = new, oldNext = old
            let device = entry.deviceID
            let newOutcome = Outcome { _ = try newNext.record(entry.action.new, on: entry.day, at: entry.recordedAt, id: entry.id, deviceID: device) }
            let oldOutcome = Outcome { _ = try oldNext.record(entry.action.old, on: entry.day, at: entry.recordedAt, id: entry.id, deviceID: device) }
            #expect(newOutcome == oldOutcome, "seed \(seed) step \(step): recording was \(oldOutcome), is \(newOutcome)")
            #expect(Canon.json(newNext) == Canon.json(oldNext), "seed \(seed) step \(step): after recording, the histories differ")
            new = newNext; old = oldNext
            maker.known = old.allActivities.map(ActivitySpec.init)
        }
    }
    #expect(respellings > 10, "seed \(seed): \(respellings) respellings")
    _ = refusals
}
