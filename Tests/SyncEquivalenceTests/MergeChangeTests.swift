import Foundation
import Testing
@testable import ChallengeCore
@testable import ReferenceCore

// The corners of a merge that only checks what is new: entries that are equal and yet written
// differently, a batch that says nothing new, a history that was never merged, and whether a
// merge reports a change exactly when the saved bytes would differ.

private let owner = UUID(uuidString: "6F1C2A43-0B55-4B5E-9F3D-2C1A7E9B4D10")!

private struct Two {
    var new: NewChallenge
    var old: OldChallenge
    init(start: Date, zone: TimeZone) {
        new = NewChallenge(ownerID: owner, startDate: start, timeZone: zone)
        old = OldChallenge(ownerID: owner, startDate: start, timeZone: zone)
    }

    /// Merges into both. Returns what each did, and whether today's code said the history changed.
    mutating func merge(_ batch: [ActivitySpec]) -> (new: Outcome, old: Outcome, changed: Bool?) {
        var newNext = new, oldNext = old
        var changed: Bool?
        let newBatch = batch.map(\.new), oldBatch = batch.map(\.old)
        let newOutcome = Outcome { changed = try newNext.merging(newBatch) }
        let oldOutcome = Outcome { try oldNext.merge(oldBatch) }
        new = newNext
        old = oldNext
        return (newOutcome, oldOutcome, changed)
    }

    var same: Bool { Canon.json(new) == Canon.json(old) }
}

@Test func equalEntriesWrittenDifferentlyReplaceTheOldOnesAsBefore() {
    // A challenge that began before 2001, so that a day and a moment can be exactly zero
    // (dates count from 2001): zero has a sign, and "+0" equals "-0".
    let gmt = TimeZone(identifier: "GMT")!
    let start = Date(timeIntervalSinceReferenceDate: -86_400 * 2)
    let extra = UUID(uuidString: "0A0B0C0D-0102-0304-0506-0708090A0B0C")!
    func entry(_ number: Int, day: Double, at: Double, _ action: ActionSpec, device: String = "mac") -> ActivitySpec {
        ActivitySpec(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000\(String(format: "%02d", number))")!,
                     day: Date(timeIntervalSinceReferenceDate: day), recordedAt: Date(timeIntervalSinceReferenceDate: at),
                     action: action, undone: nil, deviceID: device)
    }
    // "é" as one character, and as "e" followed by an accent: equal as strings.
    let first = [entry(1, day: 0.0, at: 0.0, .pour(450)), entry(2, day: 0.0, at: 60, .defineExtra(extra, "Caf\u{E9}")),
                 entry(3, day: 0.0, at: 120, .setTarget("walk", name: "Caf\u{E9}", amount: nil, unit: nil, icon: nil), device: "t\u{E9}l"),
                 entry(4, day: 0.0, at: 0.0, .habit("walk", true))]
    let second = [entry(1, day: -0.0, at: -0.0, .pour(450)), entry(2, day: 0.0, at: 60, .defineExtra(extra, "Cafe\u{301}")),
                  entry(3, day: -0.0, at: 120, .setTarget("walk", name: "Cafe\u{301}", amount: nil, unit: nil, icon: nil), device: "te\u{301}l"),
                  entry(4, day: 0.0, at: 0.0, .habit("walk", true))]
    #expect(first[0].new == second[0].new && first[1].new == second[1].new && first[2].new == second[2].new)
    #expect(Canon.json(first.map(\.old)) != Canon.json(second.map(\.old)))
    for batches in [[first, second], [second, first], [first, second, first], [first + second], [second + first],
                    [first, [second[1]]], [first, [second[0], first[0], second[0]]], [[first[0], second[0]] + first]] {
        var two = Two(start: start, zone: gmt)
        for batch in batches {
            let before = Canon.json(two.new)
            let outcome = two.merge(batch)
            #expect(outcome.new == .done && outcome.old == .done)
            #expect(two.same, "the newer spelling was not kept as before")
            #expect(outcome.changed == (Canon.json(two.new) != before), "a change was reported that the bytes do not show, or the reverse")
        }
    }
}

@Test(arguments: 0..<40) func aMergeSaysItChangedSomethingExactlyWhenTheBytesDiffer(seed: Int) {
    var maker = HistoryMaker(seed: UInt64(40_000 + seed), zone: seed % 3 == 0 ? newYork : jersey, days: 5 + seed % 9)
    if seed % 6 == 5 { maker.unnamedShare = 0.3 }
    var two = Two(start: maker.start, zone: maker.calendar.timeZone)
    var quiet = 0, loud = 0
    for _ in 0..<60 {
        var batch: [ActivitySpec] = []
        if maker.rng.chance(0.5) {
            for _ in 0..<maker.rng.int(1...12) { batch.append(maker.valid(beside: batch)) }
        }
        // Mostly with entries already there, sometimes only those: a sync that brings nothing new.
        if !maker.known.isEmpty, maker.rng.chance(0.8) {
            batch += maker.rng.chance(0.5) ? maker.known : (0..<maker.rng.int(1...9)).map { _ in maker.rng.pick(maker.known) }
        }
        if maker.rng.chance(0.15), let broken = maker.broken(beside: batch) { batch += broken.entries }
        batch = maker.rng.shuffled(batch)
        let before = Canon.json(two.new)
        let outcome = two.merge(batch)
        #expect(outcome.new.threw == outcome.old.threw, "seed \(seed)")
        #expect(two.same, "seed \(seed)")
        if outcome.old == .done {
            maker.accept(batch)
            let differs = Canon.json(two.new) != before
            // "Changed" may be said of a merge that changed nothing (the save that follows is
            // then the one the code at c419efb made too). It is never withheld from one that did.
            if differs { #expect(outcome.changed == true, "seed \(seed): a change went unreported") }
            // With every entry named by a device, the answer is exact.
            if maker.unnamedShare == 0 { #expect(outcome.changed == differs, "seed \(seed)") }
            if differs { loud += 1 } else { quiet += 1 }
        } else {
            #expect(Canon.json(two.new) == before, "seed \(seed): a refused merge left something behind")
        }
    }
    #expect(quiet > 3 && loud > 3, "seed \(seed): \(quiet) quiet, \(loud) loud")
}

@Test func aBadMomentSentTwiceIsRefusedAsBefore() {
    // "Not a number" is not equal to itself: sent twice in one batch it is a reused id with
    // other content, sent once it is a date outside the challenge.
    var maker = HistoryMaker(seed: 5, zone: jersey, days: 5)
    let bad = ActivitySpec(id: maker.rng.uuid(), day: maker.start, recordedAt: Date(timeIntervalSince1970: .nan), action: .pour(450),
                           undone: nil, deviceID: "mac")
    for batch in [[bad], [bad, bad], [maker.valid(), bad, bad]] {
        var two = Two(start: maker.start, zone: jersey)
        #expect(two.merge([maker.valid()]).old == .done)
        let outcome = two.merge(batch)
        #expect(outcome.old.threw)
        #expect(outcome.new == outcome.old, "was \(outcome.old), is \(outcome.new)")
        #expect(two.same)
    }
}

@Test func aHistoryRecordedWithoutDevicesKeepsTheOldWayThroughout() throws {
    // Entries recorded with no device are appended in the order made, not sorted: a merge after
    // them must sort and check everything, as it did.
    var maker = HistoryMaker(seed: 11, zone: jersey, days: 6)
    var two = Two(start: maker.start, zone: jersey)
    for step in 0..<40 {
        if step % 3 == 0 {
            let entry = maker.valid()
            // Later moments first, so that the order made is not the sorted order.
            let at = maker.day(5).addingTimeInterval(Double(40 - step) * 60)
            let newOutcome = Outcome { try two.new.record(entry.action.new, on: entry.day, at: at, id: entry.id) }
            let oldOutcome = Outcome { try two.old.record(entry.action.old, on: entry.day, at: at, id: entry.id) }
            #expect(newOutcome == oldOutcome)
            maker.accept(two.old.allActivities.map(ActivitySpec.init))
        } else {
            let batch = (0..<maker.rng.int(1...5)).map { _ in maker.valid() } + (maker.known.isEmpty ? [] : [maker.rng.pick(maker.known)])
            let outcome = two.merge(batch)
            #expect(outcome.new == outcome.old)
            if outcome.old == .done { maker.accept(batch) }
        }
        #expect(two.same, "step \(step)")
        #expect(two.new.allActivities.map(\.id) == two.old.allActivities.map(\.id), "step \(step): another order")
    }
}
