import XCTest

/// Walks the first-run welcome on its Debug fixtures (`-fixture welcome`, docs/ios-welcome.md):
/// no account, Keychain, network or notification prompt.
final class WelcomeUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch(_ extra: [String] = [], fixture: String = "welcome") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", fixture] + extra
        app.launch()
        return app
    }

    @MainActor private func headline(_ app: XCUIApplication) -> XCUIElement { app.staticTexts["welcome-headline"] }
    @MainActor private func step(_ app: XCUIApplication) -> XCUIElement { app.staticTexts["welcome-step"] }
    @MainActor private func primary(_ app: XCUIApplication) -> XCUIElement { app.buttons["welcome-primary"] }

    /// Waits until the scene with this step marker shows.
    @MainActor private func expectStep(_ number: Int, _ app: XCUIApplication, replay: Bool = false,
                                       file: StaticString = #filePath, line: UInt = #line) {
        let text = replay ? "Replay · step \(number) of 6" : "Step \(number) of 6"
        let shown = NSPredicate(format: "label == %@", text)
        let marker = app.staticTexts.matching(identifier: "welcome-step").matching(shown).firstMatch
        XCTAssertTrue(marker.waitForExistence(timeout: 15), "Expected \(text)", file: file, line: line)
    }

    // MARK: A new person

    /// Scenes 1 to 5 by taps only, Back keeping every choice, the account step, a relaunch in the
    /// middle of it, and then the real hand-over: the challenge starts with the choices and the
    /// two glasses are on Today.
    @MainActor func testANewPersonPlaysTheScenesMakesAnAccountAndDayOneBegins() {
        let suite = "welcome-ui-\(UUID().uuidString)"
        var app = launch(["-welcome-suite", suite])
        XCTAssertTrue(headline(app).waitForExistence(timeout: 8))
        XCTAssertEqual(headline(app).label, "Hello.")
        XCTAssertEqual(step(app).label, "Step 1 of 6")
        XCTAssertEqual(app.staticTexts["welcome-sentence"].label, "75 days.\nFive small wins a day.")
        XCTAssertEqual(primary(app).label, "Let's go")
        XCTAssertTrue(app.buttons["welcome-have-account"].exists)
        XCTAssertFalse(app.buttons["welcome-back"].exists)
        // Nothing is typed anywhere in the scenes.
        XCTAssertEqual(app.textFields.count + app.secureTextFields.count, 0)

        // Scene 2: three glasses, one taken back.
        primary(app).tap()
        expectStep(2, app)
        XCTAssertEqual(headline(app).label, "Pour your first glass.")
        let water = app.descendants(matching: .any)["welcome-water"]
        XCTAssertEqual(water.label, "0 of 4,000 millilitres today")
        XCTAssertFalse(app.buttons["welcome-unpour"].isEnabled)
        app.buttons["welcome-pour"].tap()
        app.buttons["welcome-pour"].tap()
        app.buttons["welcome-pour"].tap()
        XCTAssertEqual(water.label, "1,350 of 4,000 millilitres today")
        app.buttons["welcome-unpour"].tap()
        XCTAssertEqual(water.label, "900 of 4,000 millilitres today")
        XCTAssertEqual(app.staticTexts["welcome-glass-caption"].label, "One tap is one glass, 450 ml")
        XCTAssertEqual(primary(app).label, "Next")

        // Scene 3: water is fixed, the walk becomes yoga.
        primary(app).tap()
        expectStep(3, app)
        XCTAssertEqual(headline(app).label, "Pick your five.")
        XCTAssertEqual(app.buttons["welcome-ring-0"].label, "Water, 4,000 millilitres a day")
        app.buttons["welcome-ring-0"].tap()
        XCTAssertFalse(app.buttons["welcome-pick-Yoga"].exists)
        app.buttons["welcome-ring-2"].tap()
        XCTAssertTrue(app.buttons["welcome-pick-Walk"].isSelected)
        app.buttons["welcome-pick-Yoga"].tap()
        XCTAssertTrue(app.buttons["welcome-pick-Yoga"].isSelected)
        XCTAssertTrue(app.buttons["welcome-ring-2"].label.hasPrefix("Yoga"))
        XCTAssertEqual(app.staticTexts["welcome-goal-detail"].label, "Yoga, 30 min a day. You tick it yourself when it's done.")
        XCTAssertEqual(primary(app).label, "These are my five")

        // Scene 4: the reminders are offered, and "Not now" asks for nothing.
        primary(app).tap()
        expectStep(4, app)
        XCTAssertEqual(headline(app).label, "When is your day?")
        XCTAssertEqual(primary(app).label, "Turn on water reminders")
        XCTAssertTrue(app.staticTexts["welcome-reminder-plan"].label.contains("A water reminder every 90 minutes"))
        app.buttons["welcome-hours-early"].tap()
        XCTAssertTrue(app.buttons["welcome-hours-early"].isSelected)
        app.buttons["welcome-not-now"].tap()

        // Scene 5.
        expectStep(5, app)
        XCTAssertEqual(headline(app).label, "Your 75 days.")
        XCTAssertEqual(app.staticTexts["welcome-sentence"].label, "Finish all five each day to light the next step on the path.")
        XCTAssertTrue(app.descendants(matching: .any)["welcome-path"].exists)
        XCTAssertTrue(app.buttons["welcome-start-day"].label.contains("Day 1 is today"))
        XCTAssertTrue(app.buttons["welcome-zone"].label.contains("Where you live"))
        XCTAssertEqual(primary(app).label, "Start day 1")

        // Back, all the way to the glasses: every choice is as it was.
        app.buttons["welcome-back"].tap()
        expectStep(4, app)
        XCTAssertTrue(app.buttons["welcome-hours-early"].isSelected)
        XCTAssertEqual(primary(app).label, "Turn on water reminders")
        app.buttons["welcome-back"].tap()
        expectStep(3, app)
        XCTAssertTrue(app.buttons["welcome-ring-2"].label.hasPrefix("Yoga"))
        app.buttons["welcome-back"].tap()
        expectStep(2, app)
        XCTAssertEqual(water.label, "900 of 4,000 millilitres today")
        primary(app).tap()
        expectStep(3, app)
        primary(app).tap()
        expectStep(4, app)
        app.buttons["welcome-not-now"].tap()
        expectStep(5, app)

        // The account step: the existing create-account form, with one sentence saying why.
        primary(app).tap()
        XCTAssertTrue(app.staticTexts["auth-title"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["auth-title"].label, "Create account")
        let intro = app.descendants(matching: .any)["welcome-account-intro"]
        XCTAssertTrue(intro.exists)
        XCTAssertEqual(intro.label, "Your account keeps your streak safe and shares it with your Mac.")
        // Back from it returns to scene 5 with the choices kept.
        app.buttons["welcome-account-back"].tap()
        expectStep(5, app)
        XCTAssertEqual(primary(app).label, "Start day 1")
        primary(app).tap()
        XCTAssertTrue(app.staticTexts["auth-title"].waitForExistence(timeout: 5))

        // The app is closed for the mail app and opened again: still the account step.
        app.terminate()
        app = launch(["-welcome-suite", suite])
        XCTAssertTrue(app.staticTexts["auth-title"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["auth-title"].label, "Create account")
        XCTAssertTrue(app.descendants(matching: .any)["welcome-account-intro"].exists)
        app.buttons["welcome-account-back"].tap()
        expectStep(5, app)
        app.buttons["welcome-back"].tap()
        app.buttons["welcome-back"].tap()
        expectStep(3, app)
        XCTAssertTrue(app.buttons["welcome-ring-2"].label.hasPrefix("Yoga"))
        // Going Back withdrew consent to start. Return to the account step before signing in.
        primary(app).tap()
        expectStep(4, app)
        app.buttons["welcome-not-now"].tap()
        expectStep(5, app)
        primary(app).tap()
        XCTAssertTrue(app.staticTexts["auth-title"].waitForExistence(timeout: 8))
        app.terminate()

        // The account exists and has no challenge: the choices start it, without the setup form.
        app = launch(["-welcome-suite", suite, "-welcome-signed-in"])
        XCTAssertTrue(headline(app).waitForExistence(timeout: 8))
        XCTAssertEqual(headline(app).label, "Day 1 has begun.")
        XCTAssertEqual(step(app).label, "Step 6 of 6")
        XCTAssertEqual(app.staticTexts["welcome-sentence"].label, "Your first 2 glasses are already counted for today: 900 ml.")
        XCTAssertEqual(app.staticTexts["welcome-finale-note"].label, "Poured too many? The minus button on Today takes a glass back.")
        XCTAssertFalse(app.buttons["welcome-back"].exists)
        XCTAssertFalse(app.buttons["setup-start-challenge"].exists)
        XCTAssertEqual(primary(app).label, "Go to Today")
        primary(app).tap()
        let leftTheWelcome = Date()

        // Today: the two glasses are there, undoable, and the walk is yoga.
        let ring = app.descendants(matching: .any)["ring-water"]
        XCTAssertTrue(ring.waitForExistence(timeout: 5))
        XCTAssertEqual(ring.value as? String, "900 of 4,000 millilitres")
        XCTAssertFalse(headline(app).exists)
        XCTAssertTrue(app.buttons["ring-walk"].label.contains("Yoga"))
        // The welcome's last scene folds away over Today (`WelcomeRoot`), and until that hand-over has
        // quite finished, nearly two seconds after the tap, a touch on Today is not taken. Today is
        // already in the accessibility tree by then, so nothing here can be waited for but the time.
        Thread.sleep(forTimeInterval: max(0, 2.5 - Date().timeIntervalSince(leftTheWelcome)))
        app.buttons["water-undo"].tap()
        XCTAssertEqual(ring.value as? String, "450 of 4,000 millilitres")
        app.terminate()

        // The welcome is over for this iPhone: the next launch is not interrupted.
        app = launch(["-welcome-suite", suite, "-welcome-signed-in"])
        XCTAssertTrue(app.buttons["setup-start-challenge"].waitForExistence(timeout: 8))
        XCTAssertFalse(headline(app).exists)
    }

    @MainActor func testRelaunchWhileWaitingForEmailRestoresTheCodeScreenAndTheGlasses() {
        let suite = "welcome-ui-\(UUID().uuidString)"
        var app = launch(["-welcome-account", "confirm", "-welcome-suite", suite, "-welcome-glasses", "3"])
        XCTAssertTrue(app.staticTexts["auth-title"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["auth-title"].label, "Enter the code")
        app.terminate()

        app = launch(["-welcome-suite", suite])
        XCTAssertTrue(app.staticTexts["auth-title"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["auth-title"].label, "Enter the code")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "sam@example.com")).firstMatch.exists)
        app.terminate()

        app = launch(["-welcome-suite", suite, "-welcome-signed-in"])
        expectStep(6, app)
        XCTAssertTrue(app.staticTexts["welcome-sentence"].label.contains("1,350 ml"))
    }

    // MARK: Someone who already has an account

    @MainActor func testIAlreadyHaveAnAccountGoesStraightToSignIn() {
        let app = launch()
        XCTAssertTrue(app.buttons["welcome-have-account"].waitForExistence(timeout: 8))
        app.buttons["welcome-have-account"].tap()
        XCTAssertTrue(app.staticTexts["auth-title"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["auth-title"].label, "Sign in")
        // No promise of "day 1 begins" for someone who only signs in.
        XCTAssertFalse(app.descendants(matching: .any)["welcome-account-intro"].exists)
        app.buttons["welcome-account-back"].tap()
        XCTAssertTrue(headline(app).waitForExistence(timeout: 5))
        XCTAssertEqual(headline(app).label, "Hello.")
    }

    @MainActor func testAnAccountThatAlreadyHasAChallengeIsWelcomedBackAndNothingIsAdded() {
        let app = launch(["-welcome-existing"])
        XCTAssertTrue(headline(app).waitForExistence(timeout: 8))
        XCTAssertEqual(headline(app).label, "Welcome back.")
        XCTAssertEqual(app.staticTexts["welcome-sentence"].label,
                       "Your challenge is on day 12. This account already had it, so it carries on as it was.")
        XCTAssertEqual(app.staticTexts["welcome-finale-note"].label,
                       "The choices you just made were not needed, and nothing was added to your challenge.")
        primary(app).tap()
        let ring = app.descendants(matching: .any)["ring-water"]
        XCTAssertTrue(ring.waitForExistence(timeout: 5))
        // The fixture challenge's own water and goals: the welcome's two glasses and yoga are not there.
        XCTAssertEqual(ring.value as? String, "2,250 of 4,000 millilitres")
        XCTAssertTrue(app.buttons["ring-walk"].label.contains("Walk"))
    }

    @MainActor func testTheServerCheckComesBeforeDayOneAndCanBeLeft() {
        let app = launch(["-welcome-checking", "failed"])
        XCTAssertTrue(app.staticTexts["Checking your account"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["welcome-check-again"].waitForExistence(timeout: 5))
        // Nothing has started and the setup form is not offered while the check has not succeeded.
        XCTAssertFalse(headline(app).exists)
        XCTAssertFalse(app.buttons["setup-start-challenge"].exists)
        app.buttons["welcome-set-up-by-hand"].tap()
        XCTAssertTrue(app.staticTexts["Checking for your existing challenge"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Checking your account"].exists)
    }

    // MARK: Reminders and day 1

    @MainActor func testWaterRemindersTurnOnOnlyOnYesAndCanBeTurnedOffAgain() {
        var app = launch(["-welcome-scene", "4"])
        XCTAssertTrue(primary(app).waitForExistence(timeout: 8))
        XCTAssertEqual(primary(app).label, "Turn on water reminders")
        let plan = app.staticTexts["welcome-reminder-plan"]
        XCTAssertFalse(plan.label.contains("Water reminders are on."))
        primary(app).tap()
        // Allowed by the fixture: on to scene 5; back on scene 4 they are on, in the words of the setting.
        expectStep(5, app)
        app.buttons["welcome-back"].tap()
        expectStep(4, app)
        XCTAssertEqual(primary(app).label, "Next")
        XCTAssertTrue(plan.label.hasPrefix("Water reminders are on. A water reminder every 90 minutes"))
        XCTAssertFalse(app.buttons["welcome-not-now"].exists)
        app.buttons["welcome-reminders-off"].tap()
        XCTAssertEqual(primary(app).label, "Turn on water reminders")
        XCTAssertTrue(app.buttons["welcome-not-now"].exists)
        app.terminate()

        // iOS refused: the scene says so plainly and offers nothing it cannot do.
        app = launch(["-welcome-scene", "4", "-welcome-reminders", "denied"])
        let blocked = app.descendants(matching: .any)["welcome-reminders-blocked"]
        XCTAssertTrue(blocked.waitForExistence(timeout: 8))
        XCTAssertTrue(blocked.label.contains("no reminder can arrive"))
        XCTAssertEqual(primary(app).label, "Next")
    }

    @MainActor func testDayOneCanBeAnEarlierDayAndTodayAgain() {
        let app = launch(["-welcome-scene", "5", "-welcome-earlier", "3"])
        let day = app.buttons["welcome-start-day"]
        XCTAssertTrue(day.waitForExistence(timeout: 8))
        XCTAssertTrue(day.label.contains("Day 1 was Tuesday 6 October"), day.label)
        XCTAssertTrue(day.label.contains("Today is day 4"), day.label)
        XCTAssertEqual(primary(app).label, "Start on day 4")
        day.tap()
        XCTAssertTrue(app.descendants(matching: .any)["welcome-start-picker"].waitForExistence(timeout: 5))
        app.buttons["welcome-start-today"].tap()
        XCTAssertTrue(app.staticTexts["welcome-start-summary"].label.hasPrefix("Day 1 is today"))
        app.buttons["welcome-start-done"].tap()
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        XCTAssertTrue(day.label.contains("Day 1 is today"), day.label)
        XCTAssertEqual(primary(app).label, "Start day 1")
        // Where you live opens the existing city list.
        app.buttons["welcome-zone"].tap()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 5))
    }

    // MARK: Replay

    /// "Play the welcome again" in Me walks all six scenes and leaves water, goals and reminders alone.
    @MainActor func testPlayingTheWelcomeAgainFromMeChangesNothing() {
        let app = launch(fixture: "account")
        let replay = app.buttons["account-welcome-replay"]
        XCTAssertTrue(replay.waitForExistence(timeout: 8))
        // The custom tab bar can cover the row even when XCTest says it is hittable.
        if replay.frame.maxY > app.buttons["tab-account"].frame.minY || !replay.isHittable { app.swipeUp() }
        XCTAssertTrue(replay.isHittable)
        replay.tap()
        expectStep(1, app, replay: true)
        XCTAssertEqual(headline(app).label, "Hello.")
        XCTAssertFalse(app.buttons["welcome-have-account"].exists)
        XCTAssertTrue(app.staticTexts["welcome-note"].label.contains("Nothing you tap here changes anything"))
        primary(app).tap()
        expectStep(2, app, replay: true)
        app.buttons["welcome-pour"].tap()
        app.buttons["welcome-pour"].tap()
        app.buttons["welcome-pour"].tap()
        XCTAssertEqual(app.descendants(matching: .any)["welcome-water"].label, "1,350 of 4,000 millilitres today")
        primary(app).tap()
        expectStep(3, app, replay: true)
        app.buttons["welcome-pick-Run"].tap()
        primary(app).tap()
        // Scene 4 only shows the reminders: no permission is asked for and none is changed.
        expectStep(4, app, replay: true)
        XCTAssertEqual(primary(app).label, "Next")
        XCTAssertFalse(app.buttons["welcome-not-now"].exists)
        XCTAssertFalse(app.buttons["welcome-reminders-off"].exists)
        primary(app).tap()
        expectStep(5, app, replay: true)
        XCTAssertEqual(primary(app).label, "Next")
        primary(app).tap()
        expectStep(6, app, replay: true)
        XCTAssertEqual(headline(app).label, "That was the welcome.")
        XCTAssertTrue(app.staticTexts["welcome-sentence"].label.contains("No water was logged"))
        XCTAssertEqual(primary(app).label, "Done")
        primary(app).tap()

        // Back in Me; Today is as it was.
        XCTAssertTrue(replay.waitForExistence(timeout: 5))
        XCTAssertFalse(headline(app).exists)
        app.buttons["tab-today"].tap()
        let ring = app.descendants(matching: .any)["ring-water"]
        XCTAssertTrue(ring.waitForExistence(timeout: 5))
        XCTAssertEqual(ring.value as? String, "2,250 of 4,000 millilitres")
        XCTAssertTrue(app.buttons["ring-workout"].label.contains("Workout"))

        // The replay can also be closed part-way.
        app.buttons["tab-account"].tap()
        // The custom tab bar can cover the row even when XCTest says it is hittable.
        if replay.frame.maxY > app.buttons["tab-account"].frame.minY || !replay.isHittable { app.swipeUp() }
        XCTAssertTrue(replay.isHittable)
        replay.tap()
        expectStep(1, app, replay: true)
        app.buttons["welcome-close"].tap()
        XCTAssertTrue(replay.waitForExistence(timeout: 5))
        XCTAssertFalse(headline(app).exists)
    }

    // MARK: Large text

    /// Every scene at an accessibility text size: the headline is there and the primary button
    /// can be tapped where it always is.
    @MainActor func testEverySceneKeepsItsPrimaryButtonAtAnAccessibilityTextSize() {
        let app = launch(["-welcome-replay", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        var bottom: CGFloat?
        for scene in 1...6 {
            expectStep(scene, app, replay: true)
            XCTAssertTrue(headline(app).exists, "scene \(scene)")
            XCTAssertTrue(primary(app).isHittable, "scene \(scene)")
            // The same place on every scene.
            if let bottom { XCTAssertEqual(primary(app).frame.maxY, bottom, accuracy: 1, "scene \(scene)") }
            bottom = primary(app).frame.maxY
            if scene == 3 {
                // The goal choices may need more than one screen. Reach the last preset
                // and select it without moving the navigation buttons.
                let last = app.buttons["welcome-pick-HIIT"]
                for _ in 0..<4 where !last.isHittable || last.frame.maxY > primary(app).frame.minY {
                    app.swipeUp()
                }
                XCTAssertTrue(last.isHittable)
                last.tap()
                XCTAssertTrue(last.isSelected)
                let detail = app.staticTexts.matching(identifier: "welcome-goal-detail")
                    .matching(NSPredicate(format: "label BEGINSWITH %@", "HIIT, 20 min a day.")).firstMatch
                XCTAssertTrue(detail.waitForExistence(timeout: 5))
                XCTAssertTrue(primary(app).isHittable)
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "Welcome goals at Accessibility Large"
                shot.lifetime = .keepAlways
                add(shot)
            }
            if scene < 6 { primary(app).tap() }
        }
    }
}
