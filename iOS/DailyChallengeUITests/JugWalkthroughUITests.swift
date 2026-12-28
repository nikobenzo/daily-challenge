import XCTest

/// Walks the 3D jug through its moves slowly enough to watch or record; it asserts nothing about
/// the drawing. Opt in with `TEST_RUNNER_JUG_WALKTHROUGH`, a comma-separated list of steps, each
/// followed by a pause of `TEST_RUNNER_JUG_PAUSE` seconds (default 3):
/// `wait`, `tap` (the jug), `add`, `undo`, `scroll` (Today up and back), `background` (Home, then back).
/// `TEST_RUNNER_JUG_FIXTURE_WATER` starts the day at that many millilitres. See docs/jug-character.md.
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
        app.launch()
        let jug = app.descendants(matching: .any)["water-jug"]
        XCTAssertTrue(jug.waitForExistence(timeout: 10))
        for step in steps.split(separator: ",") {
            switch step {
            case "wait": break
            case "tap": jug.tap()
            case "add": app.buttons["water-add"].tap()
            case "undo": app.buttons["water-undo"].tap()
            case "scroll":
                app.swipeUp()
                app.swipeDown()
            case "background":
                XCUIDevice.shared.press(.home)
                Thread.sleep(forTimeInterval: 2)
                app.activate()
            default: XCTFail("Unknown step \(step)")
            }
            Thread.sleep(forTimeInterval: pause)
        }
        XCTAssertTrue(jug.exists)
    }
}
