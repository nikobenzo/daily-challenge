import Foundation

/// Makes entries for a challenge: ones the rules accept, given everything accepted so far, and
/// ones that break exactly one rule. Seeded, so a failing case can be run again.
struct HistoryMaker {
    var rng: Random
    let calendar: Calendar
    let start: Date
    /// The challenge has run this many days; entries fall on any of them.
    let days: Int
    /// Everything both challenges hold: what a new entry may point at.
    private(set) var known: [ActivitySpec] = []
    private(set) var ids: Set<UUID> = []
    var devices = ["phone", "mac", "0-old", "tablet"]
    /// Entries from before devices had names carry none.
    var unnamedShare = 0.0

    init(seed: UInt64, zone: TimeZone, days: Int) {
        rng = Random(seed)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        self.calendar = calendar
        // Late October 2026: the clocks go back inside the run, in both zones used.
        start = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_792_000_000))
        self.days = days
    }

    func day(_ number: Int) -> Date { calendar.date(byAdding: .day, value: number, to: start)! }

    /// The last moment anything may be recorded: the end of the run.
    var now: Date { day(days).addingTimeInterval(-1) }

    mutating func accept(_ entries: [ActivitySpec]) {
        for entry in entries where !ids.contains(entry.id) {
            ids.insert(entry.id)
            known.append(entry)
        }
    }

    private var extras: [UUID] {
        known.compactMap { if case .defineExtra(let id, _) = $0.action { id } else { nil } }
    }

    private mutating func moment(on day: Date) -> Date {
        // Mostly the same day; sometimes entered days later, as a correction is.
        let later = rng.chance(0.15) ? Double(rng.int(1...5)) * 86_400 : 0
        // Whole seconds often, so that two entries do share a moment and the order has to fall
        // back on the device and then the entry's own id.
        let seconds = rng.chance(0.5) ? Double(rng.int(0...3) * 3_600) : Double(rng.int(0...86_000)) + Double(rng.int(0...999)) / 1_000
        let found = day.addingTimeInterval(seconds + later)
        return calendar.startOfDay(for: found) >= day ? found : day.addingTimeInterval(3_600 * 12)
    }

    /// An entry the rules accept beside `known` and `batch`.
    mutating func valid(beside batch: [ActivitySpec] = [], devices pool: [String]? = nil) -> ActivitySpec {
        let on = day(rng.int(0...days - 1))
        let all = known + batch
        let device: String? = rng.chance(unnamedShare) ? nil : rng.pick(pool ?? devices)
        func entry(_ action: ActionSpec, undone: UUID? = nil, on day: Date? = nil, rng: inout Random, at: Date) -> ActivitySpec {
            ActivitySpec(id: rng.uuid(), day: day ?? on, recordedAt: at, action: action, undone: undone, deviceID: device)
        }
        let titles = ["Stretch", "Read a chapter", "Call family", "Tidy desk", "Journal", "Go outside"]
        let defined = extras + batch.compactMap { if case .defineExtra(let id, _) = $0.action { id } else { nil } }
        switch rng.int(0...13) {
        case 0...4:
            let at = moment(on: on)
            return entry(.pour(rng.pick([150, 250, 330, 450, 450, 450, 500, 900, 1_800])), rng: &rng, at: at)
        case 5:
            // Any pour may be undone, also one already undone: two devices undoing one pour.
            let pours = all.filter { $0.action.isPour }
            guard !pours.isEmpty else {
                let at = moment(on: on)
                return entry(.pour(450), rng: &rng, at: at)
            }
            let pour = rng.pick(pours)
            let at = moment(on: pour.day)
            return entry(.undo, undone: pour.id, on: pour.day, rng: &rng, at: at)
        case 6, 7:
            let at = moment(on: on)
            return entry(.habit(rng.pick(["workout", "walk", "bibleReading"]), rng.chance(0.8)), rng: &rng, at: at)
        case 8:
            let at = moment(on: on)
            return entry(.diet(rng.pick(["pending", "clean", "clean", "missed"])), rng: &rng, at: at)
        case 9:
            let at = moment(on: on)
            // A new extra, or a new name for one there is.
            let id = defined.isEmpty || rng.chance(0.7) ? rng.uuid() : rng.pick(defined)
            return entry(.defineExtra(id, rng.pick(titles)), rng: &rng, at: at)
        case 10:
            let at = moment(on: on)
            guard !defined.isEmpty else { return entry(.defineExtra(rng.uuid(), rng.pick(titles)), rng: &rng, at: at) }
            let id = rng.pick(defined)
            switch rng.int(0...3) {
            case 0: return entry(.archiveExtra(id), rng: &rng, at: at)
            case 1:
                let rule: ActionSpec = rng.chance(0.5) ? .scheduleExtra(id, weekdays: [1, 3, 5], every: nil)
                    : rng.chance(0.5) ? .scheduleExtra(id, weekdays: nil, every: rng.int(1...30)) : .scheduleExtra(id, weekdays: nil, every: nil)
                return entry(rule, rng: &rng, at: at)
            default: return entry(.setExtra(id, rng.chance(0.8)), rng: &rng, at: at)
            }
        case 11:
            let at = moment(on: on)
            let slot = rng.pick(["workout", "walk", "diet", "bibleReading"])
            if slot == "diet" || rng.chance(0.3) {
                return entry(.setTarget(slot, name: rng.pick(["No sugar", "Yoga", "Run"]), amount: nil, unit: nil, icon: rng.chance(0.5) ? "yoga" : nil), rng: &rng, at: at)
            }
            return entry(.setTarget(slot, name: rng.pick(["Yoga", "Run", "Swim"]), amount: rng.int(5...300), unit: "minutes", icon: nil), rng: &rng, at: at)
        case 12:
            let at = moment(on: on)
            return entry(.setWater(goal: rng.pick([2_000, 3_000, 4_000, 5_000]), pour: rng.pick([250, 330, 450])), rng: &rng, at: at)
        default:
            let at = moment(on: on)
            return entry(.pour(rng.int(1...2_000)), rng: &rng, at: at)
        }
    }

    /// Entries that break one rule, with the error the rule gives. `nil`: nothing to break yet.
    mutating func broken(beside batch: [ActivitySpec] = []) -> (entries: [ActivitySpec], error: String)? {
        let on = day(rng.int(0...days - 1))
        let at = on.addingTimeInterval(12 * 3_600)
        let device = rng.pick(devices)
        func entry(_ action: ActionSpec, undone: UUID? = nil, day: Date? = nil, at moment: Date? = nil, rng: inout Random) -> ActivitySpec {
            ActivitySpec(id: rng.uuid(), day: day ?? on, recordedAt: moment ?? at, action: action, undone: undone, deviceID: device)
        }
        let all = known + batch
        let pours = all.filter { $0.action.isPour }
        let others = all.filter { !$0.action.isPour }
        switch rng.int(0...23) {
        case 0:
            // An id used before, with something else under it.
            guard var copy = known.isEmpty ? nil : rng.pick(known) else { return nil }
            copy.recordedAt = copy.recordedAt.addingTimeInterval(1)
            return ([copy], "conflictingActivity")
        case 1: return ([entry(.pour(450), day: on.addingTimeInterval(3_600), rng: &rng)], "dateOutsideChallenge")
        case 2: return ([entry(.pour(450), day: day(-1), at: day(-1).addingTimeInterval(60), rng: &rng)], "dateOutsideChallenge")
        case 3: return ([entry(.pour(450), day: day(3), at: day(2).addingTimeInterval(60), rng: &rng)], "dateOutsideChallenge")
        case 4: return ([entry(.pour(450), day: Date(timeIntervalSince1970: .infinity), rng: &rng)], "dateOutsideChallenge")
        case 5: return ([entry(.pour(450), at: Date(timeIntervalSince1970: .nan), rng: &rng)], "dateOutsideChallenge")
        case 6: return ([entry(.pour(rng.pick([0, -1, -450])), rng: &rng)], "invalidWaterAmount")
        case 7: return ([entry(.pour(450), undone: rng.uuid(), rng: &rng)], "invalidWaterAmount")
        case 8: return ([entry(.undo, rng: &rng)], "conflictingActivity")
        case 9: return ([entry(.undo, undone: rng.uuid(), rng: &rng)], "conflictingActivity")
        case 10:
            guard !others.isEmpty else { return nil }
            let target = rng.pick(others)
            return ([entry(.undo, undone: target.id, day: target.day, at: target.day.addingTimeInterval(7_200), rng: &rng)], "conflictingActivity")
        case 11:
            guard let pour = pours.first(where: { $0.day != on }) else { return nil }
            return ([entry(.undo, undone: pour.id, rng: &rng)], "conflictingActivity")
        case 12: return ([entry(.habit("walk", true), undone: rng.uuid(), rng: &rng)], "conflictingActivity")
        case 13: return ([entry(.diet("clean"), undone: rng.uuid(), rng: &rng)], "conflictingActivity")
        case 14: return ([entry(.defineExtra(rng.uuid(), rng.pick(["", " padded ", String(repeating: "x", count: 41), "two\nlines"])), rng: &rng)], "invalidExtraTitle")
        case 15: return ([entry(.defineExtra(rng.uuid(), "Stretch"), undone: rng.uuid(), rng: &rng)], "conflictingActivity")
        case 16: return ([entry(rng.chance(0.5) ? .archiveExtra(rng.uuid()) : .setExtra(rng.uuid(), true), rng: &rng)], "unknownExtra")
        case 17: return ([entry(.scheduleExtra(rng.uuid(), weekdays: [1], every: nil), rng: &rng)], "unknownExtra")
        case 18:
            let rule: ActionSpec = rng.pick([.scheduleExtra(rng.uuid(), weekdays: [], every: nil), .scheduleExtra(rng.uuid(), weekdays: [8], every: nil),
                                             .scheduleExtra(rng.uuid(), weekdays: [1, 1], every: nil), .scheduleExtra(rng.uuid(), weekdays: nil, every: 31),
                                             .scheduleExtra(rng.uuid(), weekdays: [1], every: 2)])
            return ([entry(rule, rng: &rng)], "invalidSchedule")
        case 19:
            let target: ActionSpec = rng.pick([.setTarget("walk", name: String(repeating: "y", count: 21), amount: nil, unit: nil, icon: nil),
                                               .setTarget("walk", name: "Yoga", amount: 30, unit: nil, icon: nil),
                                               .setTarget("diet", name: "No sugar", amount: 30, unit: "minutes", icon: nil),
                                               .setTarget("walk", name: "Yoga", amount: 4, unit: "minutes", icon: nil),
                                               .setTarget("walk", name: "Yoga", amount: nil, unit: nil, icon: "Not-An-Icon")])
            return ([entry(target, rng: &rng)], "invalidTarget")
        case 20: return ([entry(rng.pick([.setWater(goal: 500, pour: 250), .setWater(goal: 3_000, pour: 10), .setWater(goal: 1_000, pour: 1_000 + 1)]), rng: &rng)], "invalidTarget")
        case 21: return ([entry(.setWater(goal: 3_000, pour: 250), undone: rng.uuid(), rng: &rng)], "conflictingActivity")
        case 22:
            // More water in a day than a number holds.
            return ([entry(.pour(Int.max / 2 + 1), rng: &rng), entry(.pour(Int.max / 2 + 1), rng: &rng)], "invalidWaterAmount")
        default:
            guard !extras.isEmpty else { return nil }
            return ([entry(.setExtra(rng.pick(extras), true), undone: rng.uuid(), rng: &rng)], "conflictingActivity")
        }
    }
}
