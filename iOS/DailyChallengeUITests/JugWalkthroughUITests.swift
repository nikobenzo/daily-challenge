import XCTest

/// Walks the 3D jug through its moves slowly enough to watch or record; it asserts nothing about
/// the drawing. Opt in with `TEST_RUNNER_JUG_WALKTHROUGH`, a comma-separated list of steps, each
/// followed by a pause of `TEST_RUNNER_JUG_PAUSE` seconds (default 3) or of its own (`add@1.5`):
/// `wait`, `tap` (the jug), `add`, `undo`, `scroll` (Today up and back), `away` and `back` (Today
/// scrolled until the jug is out of view, and back), `tab` (Journey, then Today again), `alert` (the
/// custom-pour alert over Today, then Cancel), `background` (Home, then back).
/// `TEST_RUNNER_JUG_FIXTURE_WATER` starts the day at that many millilitres, and
/// `TEST_RUNNER_JUG_ARGUMENTS` adds launch arguments, separated by spaces (`-jug-meter`,
/// `-jug-low-power`, `-reduce-motion`). After each step it prints what the day holds, and with
/// `TEST_RUNNER_JUG_SHOTS=<folder>` it saves a picture of the screen there (the simulator writes to
/// the Mac's folders). See docs/jug-character.md.
///
/// `xcodebuild` hands a `TEST_RUNNER_<NAME>` variable to the test process as `<NAME>`, which is why
/// the names read below have no prefix (the widget captures in `WidgetPlacementUITests` do the same).
final class JugWalkthroughUITests: XCTestCase {
    @MainActor func testWalkThrough() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let steps = environment["JUG_WALKTHROUGH"], !steps.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_JUG_WALKTHROUGH to watch or record the jug")
        }
        continueAfterFailure = false
        let pause = TimeInterval(environment["JUG_PAUSE"] ?? "") ?? 3
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "today"]
        if let water = environment["JUG_FIXTURE_WATER"] { app.launchArguments += ["-fixture-water", water] }
        if let more = environment["JUG_ARGUMENTS"] { app.launchArguments += more.split(separator: " ").map(String.init) }
        app.launch()
        let jug = app.descendants(matching: .any)["water-jug"]
        XCTAssertTrue(jug.waitForExistence(timeout: 10))
        var count = 0
        for step in steps.split(separator: ",") {
            let parts = step.split(separator: "@")
            switch parts.first ?? "" {
            case "wait": break
            case "tap": jug.tap()
            case "add": app.buttons["water-add"].tap()
            case "undo": app.buttons["water-undo"].tap()
            case "scroll":
                app.swipeUp()
                app.swipeDown()
            case "away": app.swipeUp(velocity: .slow)
            case "back": app.swipeDown(velocity: .slow)
            case "tab":
                app.buttons["tab-history"].tap()
                Thread.sleep(forTimeInterval: 2)
                app.buttons["tab-today"].tap()
            case "alert":
                app.buttons["water-custom"].tap()
                Thread.sleep(forTimeInterval: 3)
                app.alerts.buttons["Cancel"].tap()
            case "background":
                XCUIDevice.shared.press(.home)
                Thread.sleep(forTimeInterval: 2)
                app.activate()
            default: XCTFail("Unknown step \(step)")
            }
            Thread.sleep(forTimeInterval: parts.count > 1 ? TimeInterval(parts[1]) ?? pause : pause)
            // What the day holds after the step, for reading a recording against: a screen recording
            // can miss a change that takes a single frame, as every change does under Reduce Motion.
            let undo = app.buttons["water-undo"]
            let state = "\(jug.value as? String ?? "?"), undo \(undo.exists && undo.isEnabled ? "on" : "off")"
            // The moment is for design/jug-3d/tools/walk_cost.sh, which lays the app's cost over the steps.
            print("jug walk: \(step) -> \(state), at \(String(format: "%.3f", Date().timeIntervalSince1970))")
            if let shots = environment["JUG_SHOTS"] {
                count += 1
                let name = String(format: "%02d-%@.png", count, String(parts.first ?? ""))
                try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: shots).appendingPathComponent(name))
            }
        }
        XCTAssertTrue(jug.exists)
    }
}
