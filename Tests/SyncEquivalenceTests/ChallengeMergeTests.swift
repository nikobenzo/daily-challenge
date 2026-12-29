import ChallengeCore
import Foundation
import ReferenceCore
import Testing

// `Challenge.merge`: the union of entries, checked and put in order. The code at c419efb checks
// and sorts the whole history at every merge. Whatever today's code does instead, the same
// entries must give the same history, the same refusal and the same error.

private struct Pair {
    var new: NewChallenge
    var old: OldChallenge

    init(owner: UUID, start: Date, zone: TimeZone) {
        new = NewChallenge(ownerID: owner, startDate: start, timeZone: zone)
        old = OldChallenge(ownerID: owner, startDate: start, timeZone: zone)
    }

    /// Merges into both and says what each did.
    mutating func merge(_ batch: [ActivitySpec]) -> (new: Outcome, old: Outcome) {
        let newBatch = batch.map(\.new), oldBatch = batch.map(\.old)
        var newNext = new, oldNext = old
        let newOutcome = Outcome { try newNext.merge(newBatch) }
        let oldOutcome = Outcome { try oldNext.merge(oldBatch) }
        new = newNext
        old = oldNext
        return (newOutcome, oldOutcome)
    }

    var sameHistory: Bool { Canon.json(new.allActivities) == Canon.json(old.allActivities) && Canon.json(new) == Canon.json(old) }
}

/// What the app reads of a day: the same history must give the same day in both.
private func sameDays(_ pair: Pair, maker: HistoryMaker) -> Bool {
    for number in 0..<maker.days {
        let day = maker.day(number)
        let new = pair.new.summary(on: day, asOf: maker.now), old = pair.old.summary(on: day, asOf: maker.now)
        guard new.waterMillilitres == old.waterMillilitres, new.status.rawValue == old.status.rawValue,
              new.diet.rawValue == old.diet.rawValue,
              Set(new.completedHabits.map(\.rawValue)) == Set(old.completedHabits.map(\.rawValue)),
              new.extras.map(\.id) == old.extras.map(\.id), new.extras.map(\.title) == old.extras.map(\.title),
              new.completedExtras == old.completedExtras, new.activePours.map(\.id) == old.activePours.map(\.id),
              new.targets.water.goal == old.targets.water.goal, new.targets.walk.name == old.targets.walk.name else { return false }
    }
    let new = pair.new.streaks(asOf: maker.now), old = pair.old.streaks(asOf: maker.now)
    return new.current == old.current && new.best == old.best && new.milestones == old.milestones
}

@Test(arguments: 0..<60) func theSameEntriesGiveTheSameHistory(seed: Int) {
    var maker = HistoryMaker(seed: UInt64(seed), zone: seed % 3 == 0 ? newYork : jersey, days: 6 + seed % 9)
    // Some runs hold entries from before devices had names, some a device named "".
    if seed % 5 == 4 { maker.unnamedShare = 0.2 }
    // Never both in one run: an entry with no device and one from a device named "" at the same
    // moment have no order between them in the code at c419efb either.
    if seed % 7 == 6, maker.unnamedShare == 0 { maker.devices.append("") }
    var pair = Pair(owner: UUID(uuidString: "6F1C2A43-0B55-4B5E-9F3D-2C1A7E9B4D10")!, start: maker.start, zone: maker.calendar.timeZone)
    var accepted = 0, refused = 0, repeated = 0
    for step in 0..<70 {
        var batch: [ActivitySpec] = []
        // New entries, a few or a day's worth.
        for _ in 0..<maker.rng.pick([0, 0, 1, 1, 1, 2, 3, 6, 13]) { batch.append(maker.valid(beside: batch)) }
        // Entries both already hold, as a server sends the whole history back: some, or all.
        if maker.rng.chance(0.6), !maker.known.isEmpty {
            let again = maker.rng.chance(0.5) ? maker.known : maker.known.filter { _ in maker.rng.chance(0.3) }
            batch += again
            if batch.count == again.count { repeated += 1 }
        }
        // The same entry twice in one answer.
        if maker.rng.chance(0.2), let twice = batch.first { batch.append(twice) }
        var expected: String?
        var kinds = 0
        if maker.rng.chance(0.3), let broken = maker.broken(beside: batch) {
            batch += broken.entries
            expected = broken.error
            kinds = 1
            // Sometimes a second thing is wrong too: then which error is given is not fixed, only that one is.
            if maker.rng.chance(0.15), let more = maker.broken(beside: batch) {
                batch += more.entries
                kinds = 2
            }
        }
        batch = maker.rng.shuffled(batch)
        let outcome = pair.merge(batch)
        #expect(outcome.new.threw == outcome.old.threw, "seed \(seed) step \(step): was \(outcome.old), is \(outcome.new)")
        if kinds == 1 {
            #expect(outcome.old == .threw(expected!), "seed \(seed) step \(step): the reference gave \(outcome.old), not \(expected!)")
            #expect(outcome.new == outcome.old, "seed \(seed) step \(step): was \(outcome.old), is \(outcome.new)")
        }
        if kinds == 0 { #expect(outcome.old == .done, "seed \(seed) step \(step): a valid batch was refused, \(outcome.old)") }
        if outcome.old == .done {
            maker.accept(batch)
            accepted += 1
        } else {
            refused += 1
        }
        #expect(pair.sameHistory, "seed \(seed) step \(step): the histories differ")
        #expect(pair.new.allActivities.count == maker.known.count)
    }
    #expect(sameDays(pair, maker: maker), "seed \(seed): a day reads differently")
    // The run did what it is here for.
    #expect(accepted > 30)
    #expect(refused > 5)
    #expect(repeated > 0)
}

@Test func anEmptyHistoryAndAnEmptyAnswer() {
    let maker = HistoryMaker(seed: 99, zone: jersey, days: 8)
    var pair = Pair(owner: UUID(), start: maker.start, zone: jersey)
    let nothing = pair.merge([])
    #expect(nothing.new == .done && nothing.old == .done)
    #expect(pair.sameHistory)
    #expect(pair.new.allActivities.isEmpty)
}

@Test(arguments: 0..<20) func aHistorySavedAndReadAgainMergesAsBefore(seed: Int) throws {
    // What is read from disk has been through `merge` once; the next merges build on that.
    var maker = HistoryMaker(seed: UInt64(1_000 + seed), zone: jersey, days: 10)
    var pair = Pair(owner: UUID(uuidString: "6F1C2A43-0B55-4B5E-9F3D-2C1A7E9B4D10")!, start: maker.start, zone: jersey)
    for round in 0..<6 {
        var batch: [ActivitySpec] = []
        for _ in 0..<13 { batch.append(maker.valid(beside: batch)) }
        let outcome = pair.merge(maker.rng.shuffled(batch))
        #expect(outcome.new == .done && outcome.old == .done)
        maker.accept(batch)
        let saved = Canon.json(pair.old)
        #expect(Canon.json(pair.new) == saved, "seed \(seed) round \(round)")
        pair.new = try JSONDecoder().decode(NewChallenge.self, from: saved)
        pair.old = try JSONDecoder().decode(OldChallenge.self, from: saved)
        #expect(pair.sameHistory)
    }
    #expect(sameDays(pair, maker: maker))
}

@Test func entriesArriveInAnyOrderAndGiveOneHistory() {
    var maker = HistoryMaker(seed: 7, zone: jersey, days: 12)
    var batch: [ActivitySpec] = []
    for _ in 0..<200 { batch.append(maker.valid(beside: batch)) }
    var first: Data?
    for order in 0..<12 {
        var pair = Pair(owner: UUID(uuidString: "6F1C2A43-0B55-4B5E-9F3D-2C1A7E9B4D10")!, start: maker.start, zone: jersey)
        var rng = Random(UInt64(order))
        // All at once, or in pieces of any size, each piece possible on its own only if what it
        // points at came before: so the pieces are whole batches in a shuffled order.
        let shuffled = rng.shuffled(batch)
        if order % 2 == 0 {
            let outcome = pair.merge(shuffled)
            #expect(outcome.new == .done && outcome.old == .done)
        } else {
            // Entries that point at others (an undo at its pour, a tick at its extra) wait for them.
            var waiting = shuffled
            var held: [ActivitySpec] = []
            while !waiting.isEmpty {
                let size = min(waiting.count, rng.int(1...40))
                let piece = held + waiting.prefix(size)
                waiting.removeFirst(size)
                let outcome = pair.merge(piece)
                #expect(outcome.new.threw == outcome.old.threw, "order \(order)")
                held = outcome.old == .done ? [] : piece
            }
            if !held.isEmpty {
                let outcome = pair.merge(held)
                #expect(outcome.new == .done && outcome.old == .done)
            }
        }
        #expect(pair.sameHistory)
        let history = Canon.json(pair.new.allActivities)
        if let first { #expect(history == first, "order \(order) gave another history") } else { first = history }
    }
}
