import Foundation
import Testing

// How much of the main thread a sync and a tick take, in the package's code alone: no views, no
// widgets, a server that answers at once. Both worlds are measured in the same run, so every
// figure has its "before" (the code at c419efb) beside it. Not a test of speed: it asserts
// nothing about time, and only runs when asked.
//
//     DC_BENCH=1 swift test -c release -Xswiftc -enable-testing --filter mainThreadCostOfASync

/// A history the size of a lived challenge: each day nine glasses, the three ticks and the diet.
private func livedHistory(days: Int, start: Date, extra: Int) -> [ActivitySpec] {
    var entries: [ActivitySpec] = []
    var counter: UInt64 = 0
    func id() -> UUID {
        counter += 1
        var rng = Random(counter)
        return rng.uuid()
    }
    for number in 0..<days {
        let day = Calendar.jersey.date(byAdding: .day, value: number, to: start)!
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

private extension Calendar {
    static var jersey: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Jersey")!
        return calendar
    }
}

private struct Cost {
    var main: [Double] = []
    var longest: [Double] = []
    var process: [Double] = []
    static func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
    var text: String {
        String(format: "main %7.2f ms   longest stretch %7.2f ms   all threads %7.2f ms",
               Self.median(main), Self.median(longest), Self.median(process))
    }
}

@MainActor private func measure(_ cost: inout Cost, in world: World, _ body: () async -> Void) async {
    let watch = Stopwatch()
    world.server.watch = watch
    let process = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
    let thread = Stopwatch.thread
    watch.start()
    await body()
    watch.stop()
    cost.main.append(Double(Stopwatch.thread - thread) / 1_000_000)
    cost.process.append(Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - process) / 1_000_000)
    cost.longest.append(Double(watch.longest) / 1_000_000)
    world.server.watch = nil
}

@Test @MainActor func mainThreadCostOfASync() async throws {
    guard ProcessInfo.processInfo.environment["DC_BENCH"] != nil else { return }
    let owner = UUID(uuidString: "6F1C2A43-0B55-4B5E-9F3D-2C1A7E9B4D10")!
    let start = Calendar.jersey.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))
    var report: [String] = []
    for (days, extra) in [(60, 5), (120, 10)] {
        let entries = livedHistory(days: days, start: start, extra: extra)
        for access in [AccessKind.remembering, .none] {
            // One file, made once by the code at c419efb, opened by both.
            let seedDirectory = temporaryDirectory()
            var seed = try OldStore(ownerID: owner, directory: seedDirectory)
            try seed.start(on: start, timeZone: jersey, at: start.addingTimeInterval(60))
            let settings = RecordSpec(seed.record!)
            let rows = entries.map {
                EventSpec(activity: $0, owner: owner, challenge: settings.id, receivedAt: serverTime($0.recordedAt.addingTimeInterval(2.5)))
            }
            try seed.merge(record: settings.old, events: rows.map(\.old))
            let clock = TestClock(Calendar.jersey.date(byAdding: .day, value: days, to: start)!.addingTimeInterval(10 * 3_600))
            let worlds = [("before", makeOldWorld(owner: owner, clock: clock, access: access)),
                          ("after ", makeNewWorld(owner: owner, clock: clock, access: access))]
            for (name, world) in worlds {
                try FileManager.default.copyItem(at: historyFile(owner, in: seedDirectory), to: world.file)
                world.server.record = settings
                rows.forEach(world.server.add)
                world.activate(owner)
                var first = Cost(), quiet = Cost(), tick = Cost(), after = Cost()
                // The first sync after the app opens, then syncs that bring nothing new.
                await measure(&first, in: world) { await world.sync(true) }
                for _ in 0..<25 { await measure(&quiet, in: world) { await world.sync(true) } }
                // A glass, and the sync that follows it.
                for _ in 0..<25 {
                    clock.now = clock.now.addingTimeInterval(61)
                    await measure(&tick, in: world) { world.tap(.glass) }
                    await measure(&after, in: world) { await world.sync(true) }
                }
                await world.settle()
                let title = "\(entries.count) entries, \(access == .none ? "store kept by the model (Mac)" : "store behind an accessor (iPhone)"), \(name)"
                report.append("\(title): first sync       \(first.text)")
                report.append("\(title): quiet sync       \(quiet.text)")
                report.append("\(title): a glass          \(tick.text)")
                report.append("\(title): sync after glass \(after.text)")
                world.cleanUp()
            }
            // Back to the opening hour for the next pair: both saw the same clock throughout.
            try? FileManager.default.removeItem(at: seedDirectory)
        }
    }
    print("BENCH " + report.joined(separator: "\nBENCH "))
}
