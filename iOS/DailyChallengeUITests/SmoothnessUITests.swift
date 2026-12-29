import notify
import XCTest

/// Drives the app through the steps that are measured, and writes what each cost. It asserts
/// nothing about speed: `iOS/scripts/perf-measure.sh` runs it against an optimised build and
/// compares the figures (docs/ios-performance.md). Opt in with `SMOOTH_DIR`, the folder the
/// results go to.
///
/// The app is launched with `-perf-probe`, so it counts what it does and, when asked, writes the
/// counts with the processor time it has used (`PerfProbe`). Each step is measured as the
/// difference between two such readings. Taps and swipes go to screen positions looked up before
/// the step and are sent through the home screen's process, because every look at one of the app's
/// own elements costs the app's main thread tens of milliseconds, which would be counted as the tap's.
///
/// - `SMOOTH_FIXTURE`: the fixture (default `todayLived`), `SMOOTH_ARGUMENTS`: more launch
///   arguments, separated by spaces, `SMOOTH_DAY`: the fixture's day number (default 60).
/// - `SMOOTH_STEPS`: what to do, separated by commas (default: the whole round).
///   `idle:8` waits 8 seconds; `tick:10` taps the Walk row 10 times; `glass:10` pours and undoes
///   in turn; `scroll:8` swipes up and down in turn; `bottom` and `top` scroll to an end;
///   `tab-today`, `tab-journey`, `tab-me` switch tabs; `switch:10` goes round the tabs;
///   `extras`, `guide`, `day`, `goals` open and close a sheet; `background:8` leaves for 8 seconds.
final class SmoothnessUITests: XCTestCase {
    private static let wholeRound = "idle:8,tick:10,glass:10,scroll:8,bottom,idle:8,top,extras,"
        + "tab-journey,idle:8,scroll:8,guide,day,tab-me,idle:8,scroll:6,goals,tab-today,switch:9,background:8"

    private var app: XCUIApplication!
    /// Touches are placed on the screen through SpringBoard, so placing them asks nothing of the app.
    private var screen: XCUIApplication!
    private var window = CGRect.zero
    private var probeFile = URL(fileURLWithPath: "/dev/null")
    private var lastSequence = 0
    private var tab = "today"
    private var results: [[String: Any]] = []
    private var positions: [String: CGPoint] = [:]

    @MainActor func testMeasure() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let directory = environment["SMOOTH_DIR"], !directory.isEmpty else {
            throw XCTSkip("Set SMOOTH_DIR to measure (docs/ios-performance.md)")
        }
        continueAfterFailure = false
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        probeFile = folder.appendingPathComponent("probe.json")
        try? FileManager.default.removeItem(at: probeFile)
        let day = environment["SMOOTH_DAY"] ?? "60"

        screen = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app = XCUIApplication()
        app.launchArguments = ["-fixture", environment["SMOOTH_FIXTURE"] ?? "todayLived", "-perf-probe", probeFile.path]
            + (environment["SMOOTH_ARGUMENTS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["water-total"].waitForExistence(timeout: 30))
        // The model, the first sync and the fixture's own scroll to the top settle.
        Thread.sleep(forTimeInterval: 6)
        for (name, identifier) in [("walk", "ring-walk"), ("add", "water-add"), ("undo", "water-undo"),
                                   ("tab-today", "tab-today"), ("tab-journey", "tab-history"), ("tab-me", "tab-account")] {
            positions[name] = centre(app.buttons[identifier])
        }
        window = app.windows.firstMatch.frame
        Thread.sleep(forTimeInterval: 2)

        for step in (environment["SMOOTH_STEPS"] ?? Self.wholeRound).split(separator: ",") {
            let parts = step.split(separator: ":")
            let count = parts.count > 1 ? Int(parts[1]) ?? 1 : 1
            try run(String(parts[0]), count: count, day: day)
        }
        let data = try JSONSerialization.data(withJSONObject: results, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: folder.appendingPathComponent("results.json"), options: .atomic)
    }

    // MARK: What one tick does

    /// One tick, in the app as a person has it after a look at Journey (which stays alive behind
    /// the other tabs): the tick is saved and uploaded once, the widgets are asked to reload once,
    /// and the path behind Today is not drawn again, though the sync that follows a tick hands the
    /// app its history four times. Counts only; nothing here is timed.
    @MainActor func testATickSyncsOnceReloadsTheWidgetsOnceAndLeavesThePathAlone() throws {
        continueAfterFailure = false
        probeFile = FileManager.default.temporaryDirectory.appendingPathComponent("smooth-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: probeFile) }
        app = XCUIApplication()
        app.launchArguments = ["-fixture", "todayStreak", "-fixture-store", "shared", "-fixture-sync", "synced", "-jug-still",
                               "-perf-probe", probeFile.path]
        app.launch()
        XCTAssertTrue(app.buttons["ring-walk"].waitForExistence(timeout: 30))
        app.buttons["tab-history"].tap()
        XCTAssertTrue(app.buttons["journey-day-12"].waitForExistence(timeout: 10))
        app.buttons["tab-today"].tap()
        XCTAssertTrue(app.buttons["ring-walk"].waitForExistence(timeout: 10))
        // The first sync (it uploads the fixture's history) is over when nothing waits to upload.
        let uploaded = { (reading: [String: Any]) in (reading["counts"] as? [String: Int])?["sync.uploadedEntries"] ?? 0 }
        var before = reading()
        for _ in 0..<40 where uploaded(before) == 0 {
            Thread.sleep(forTimeInterval: 0.25)
            before = reading()
        }
        Thread.sleep(forTimeInterval: 1.5)
        before = reading()

        app.buttons["ring-walk"].tap()
        var after = reading()
        for _ in 0..<40 where uploaded(after) == uploaded(before) {
            Thread.sleep(forTimeInterval: 0.25)
            after = reading()
        }
        // The rest of that sync: the history fetched back and merged.
        Thread.sleep(forTimeInterval: 1.5)
        after = reading()

        let then = before["counts"] as? [String: Int] ?? [:], now = after["counts"] as? [String: Int] ?? [:]
        let count = { (name: String) in (now[name] ?? 0) - (then[name] ?? 0) }
        XCTAssertEqual(count("sync.uploadedEntries"), 1, "the tick is one entry, uploaded once")
        XCTAssertEqual(count("sync.attempt"), 1, "one tick asks for one sync")
        XCTAssertEqual(count("widgets.reload"), 1, "the widgets reload for the tick, not for each step of its sync")
        XCTAssertLessThanOrEqual(count("JourneyStep"), 1, "at most today's step is drawn again")
        XCTAssertLessThanOrEqual(count("JourneyMap"), 1)
        XCTAssertLessThanOrEqual(count("JourneyBadgeShelf"), 1)
        print("SMOOTH-COUNTS \(now.keys.sorted().map { "\($0)=\(count($0))" }.joined(separator: " "))")
    }

    // MARK: Steps

    @MainActor private func run(_ step: String, count: Int, day: String) throws {
        switch step {
        case "idle":
            measure("idle", actions: 0) { Thread.sleep(forTimeInterval: TimeInterval(count)) }
        case "tick":
            measure("tick", actions: count) {
                for _ in 0..<count { tap("walk"); Thread.sleep(forTimeInterval: 1.5) }
            }
        case "glass":
            measure("glass", actions: count) {
                for index in 0..<count { tap(index.isMultiple(of: 2) ? "add" : "undo"); Thread.sleep(forTimeInterval: 1.5) }
            }
        case "scroll":
            measure("scroll", actions: count) {
                for index in 0..<count { swipe(up: index.isMultiple(of: 2)); Thread.sleep(forTimeInterval: 1.2) }
            }
        case "bottom", "top":
            measure(step, actions: 3) {
                for _ in 0..<3 { swipe(up: step == "bottom"); Thread.sleep(forTimeInterval: 0.9) }
            }
        case "tab-today", "tab-journey", "tab-me":
            let name = String(step.dropFirst(4))
            let first = !visited.contains(name)
            visited.insert(name)
            measure(first ? "first show" : "show", on: name, actions: 1) { tap(step); Thread.sleep(forTimeInterval: 2.5) }
            tab = name
        case "switch":
            let order = ["tab-journey", "tab-me", "tab-today"]
            measure("switch tabs", on: "all", actions: count) {
                for index in 0..<count { tap(order[index % 3]); Thread.sleep(forTimeInterval: 1) }
            }
            tab = String(order[(count - 1) % 3].dropFirst(4))
        case "extras":
            // The Extras row is under the five goals: find it where it now is.
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Extras'")).firstMatch
            guard row.waitForExistence(timeout: 3) else { return }
            sheet("extras", at: centre(row))
        case "guide":
            sheet("guide", at: centre(app.buttons["journey-guide-button"]))
        case "day":
            let today = app.buttons["journey-day-\(day)"]
            guard today.waitForExistence(timeout: 3), today.isHittable else { return }
            sheet("day", at: centre(today))
        case "goals":
            let row = app.buttons["account-goals"]
            guard row.waitForExistence(timeout: 3), row.isHittable else { return }
            sheet("goals", at: centre(row))
        case "background":
            measure("away \(count) s and back", actions: 1) {
                XCUIDevice.shared.press(.home)
                Thread.sleep(forTimeInterval: TimeInterval(count))
                app.activate()
                Thread.sleep(forTimeInterval: 2.5)
            }
        default:
            XCTFail("Unknown step \(step)")
        }
    }

    private var visited: Set<String> = ["today"]

    /// Opens a sheet with a tap, waits, and closes it with a swipe down; each half is measured.
    @MainActor private func sheet(_ name: String, at point: CGPoint) {
        Thread.sleep(forTimeInterval: 1)
        measure("open \(name)", actions: 1) { tap(at: point); Thread.sleep(forTimeInterval: 2.5) }
        measure("close \(name)", actions: 1) {
            drag(from: CGPoint(x: window.midX, y: window.height * 0.2), to: CGPoint(x: window.midX, y: window.height * 0.95))
            Thread.sleep(forTimeInterval: 2)
        }
    }

    // MARK: Touches, by position

    @MainActor private func centre(_ element: XCUIElement) -> CGPoint {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(element)")
        let frame = element.frame
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    @MainActor private func tap(_ name: String) {
        guard let point = positions[name] else { return XCTFail("No position for \(name)") }
        tap(at: point)
    }

    @MainActor private func tap(at point: CGPoint) {
        screen.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()
    }

    @MainActor private func swipe(up: Bool) {
        let high = CGPoint(x: window.midX, y: window.height * 0.3), low = CGPoint(x: window.midX, y: window.height * 0.7)
        drag(from: up ? low : high, to: up ? high : low)
    }

    @MainActor private func drag(from start: CGPoint, to end: CGPoint) {
        let origin = screen.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: start.x, dy: start.y))
            .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: end.x, dy: end.y)),
                   withVelocity: 1_600, thenHoldForDuration: 0)
    }

    // MARK: Readings

    /// One step: the app's reading before and after, and the difference.
    @MainActor private func measure(_ name: String, on place: String? = nil, actions: Int, _ body: () -> Void) {
        let before = reading()
        let started = Date()
        body()
        let seconds = Date().timeIntervalSince(started)
        let after = reading()
        var record: [String: Any] = ["step": "\(place ?? tab): \(name)", "actions": actions, "seconds": seconds]
        for key in ["cpuMain", "cpuProcess"] {
            record[key] = (after[key] as? Double ?? 0) - (before[key] as? Double ?? 0)
        }
        for key in ["passes", "over8ms", "over17ms", "over50ms", "over100ms", "over250ms"] {
            record[key] = (after[key] as? Int ?? 0) - (before[key] as? Int ?? 0)
        }
        record["longestPassCPU"] = after["longestPassCPU"] ?? 0
        record["longestPassWall"] = after["longestPassWall"] ?? 0
        record["footprint"] = after["footprint"] ?? 0
        let countsBefore = before["counts"] as? [String: Int] ?? [:], countsAfter = after["counts"] as? [String: Int] ?? [:]
        record["counts"] = countsAfter.reduce(into: [String: Int]()) { changed, entry in
            let difference = entry.value - (countsBefore[entry.key] ?? 0)
            if difference != 0 { changed[entry.key] = difference }
        }
        if results.isEmpty { record["marks"] = after["marks"] ?? [:] }
        results.append(record)
    }

    /// Asks the app to write its reading, and waits for it.
    @MainActor private func reading() -> [String: Any] {
        notify_post("app.daily-challenge.ios.perf.dump")
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if let data = try? Data(contentsOf: probeFile),
               let reading = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let sequence = reading["seq"] as? Int, sequence > lastSequence {
                lastSequence = sequence
                return reading
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        XCTFail("The app did not answer the probe")
        return [:]
    }
}
