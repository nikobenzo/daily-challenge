import XCTest

/// Drives the real app on Debug fixtures (`-fixture`): no account, Keychain or network.
final class TodayScreenUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch(_ fixture: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", fixture] + extra
        app.launch()
        return app
    }

    @MainActor func testSharedStorageTodayAndRecoveryPresentation() {
        let app = launch("sharedToday")
        let water = app.descendants(matching: .any)["ring-water"]
        XCTAssertTrue(water.waitForExistence(timeout: 5))
        XCTAssertEqual(water.value as? String, "2,250 of 4,000 millilitres")
        app.buttons["water-add"].tap()
        XCTAssertEqual(water.value as? String, "2,700 of 4,000 millilitres")
        app.terminate()
        let recovery = launch("storageRecovery")
        XCTAssertTrue(recovery.staticTexts["History unavailable"].waitForExistence(timeout: 5))
        XCTAssertTrue(recovery.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Storage recovery is needed")).firstMatch.exists)
        XCTAssertFalse(recovery.buttons["Start challenge"].exists)
        XCTAssertTrue(recovery.buttons["Try again"].exists)
    }

    @MainActor func testTodayShowsTheFiveRowsJugAndStreak() {
        let app = launch("todayStreak")
        for ring in ["ring-water", "ring-workout", "ring-walk", "ring-diet", "ring-bibleReading"] {
            XCTAssertTrue(app.descendants(matching: .any)[ring].waitForExistence(timeout: 5), ring)
        }
        XCTAssertEqual(app.descendants(matching: .any)["ring-water"].value as? String, "3,150 of 4,000 millilitres")
        XCTAssertTrue(app.descendants(matching: .any)["water-jug"].exists)
        XCTAssertEqual(app.descendants(matching: .any)["streak-current"].label, "Current streak: 11 days. Goal: 75 days.")
        XCTAssertEqual(app.descendants(matching: .any)["today-day"].label, "Day 12 of 75, 2 of 5 done")
        XCTAssertEqual(app.staticTexts["today-next-up"].label, "Next up: Water · 2 glasses to go")
        XCTAssertEqual(app.staticTexts["today-date"].label, "Friday 9 October")
        assertTheHeaderIsOnlyTheDayTheDateAndTheWeek(app)
        // The week is one button, and it opens Journey, where the badges and drops are.
        let week = app.buttons["today-week"]
        XCTAssertEqual(week.label, "This week, days 8 to 14. 4 finished. Today is day 12, 2 of 5 done. "
            + "Your 14-day badge can be earned on day 14.")
        week.tap()
        XCTAssertTrue(app.buttons["journey-navigation"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["sync-status"].exists)
    }

    /// Today has no sync state, no drops or level line and no badge sentence (docs/ios-today.md).
    @MainActor private func assertTheHeaderIsOnlyTheDayTheDateAndTheWeek(_ app: XCUIApplication, _ fixture: String = "",
                                                                         file: StaticString = #filePath, line: UInt = #line) {
        for identifier in ["today-day", "streak-current", "today-date", "today-week"] {
            XCTAssertTrue(app.descendants(matching: .any)[identifier].exists, "\(fixture) \(identifier)", file: file, line: line)
        }
        for identifier in ["sync-status", "sync-now", "today-drops", "today-badge-line", "today-start-line", "today-sync-problem"] {
            XCTAssertFalse(app.descendants(matching: .any)[identifier].exists, "\(fixture) \(identifier)", file: file, line: line)
        }
        let progressWords = NSPredicate(format: "label CONTAINS[c] 'drops' OR label CONTAINS[c] 'level' OR label CONTAINS[c] 'badge'"
            + " OR label CONTAINS[c] 'behind you' OR label CONTAINS[c] 'sync'")
        let found = app.staticTexts.matching(progressWords).allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(found, [], fixture, file: file, line: line)
    }

    @MainActor func testOrdinaryDaysShowNoDropsLevelBadgeOrSyncLine() {
        // An empty day, a finished one, the day a badge is earned, past day 75 with every badge,
        // and past day 75 with no streak: the cases that each had a badge sentence of their own.
        for (fixture, day) in [("todayEmpty", "Day 12 of 75, 0 of 5 done"), ("todayDone", "Day 12 of 75, complete"),
                               ("todayBadge", "Day 14 of 75, 4 of 5 done"), ("todayAfter75", "Day 78, 1 of 5 done"),
                               ("todayDay82", "Day 82, 2 of 5 done")] {
            let app = launch(fixture, ["-after-miss-away", "-fixture-sync", "synced"])
            XCTAssertTrue(app.descendants(matching: .any)["today-day"].waitForExistence(timeout: 10), fixture)
            XCTAssertEqual(app.descendants(matching: .any)["today-day"].label, day)
            assertTheHeaderIsOnlyTheDayTheDateAndTheWeek(app, fixture)
            app.terminate()
        }
    }

    @MainActor func testBeforeTheStartOneLineSaysWhenDayOneIs() {
        let app = launch("todayBeforeStart")
        let line = app.staticTexts["today-start-line"]
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        XCTAssertEqual(line.label, "Day 1 is Monday 12 October.")
        XCTAssertEqual(app.descendants(matching: .any)["today-day"].label, "Starts in 3 days")
        XCTAssertEqual(app.staticTexts["today-date"].label, "Friday 9 October")
        // No streak before day 1: "No streak yet" would mean nothing.
        XCTAssertFalse(app.descendants(matching: .any)["streak-current"].exists)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'streak'")).count, 0)
        XCTAssertFalse(app.descendants(matching: .any)["sync-status"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["today-drops"].exists)
    }

    /// The complaint this screen answers: a tick or a glass set the header moving. With a server
    /// that takes every change, nothing in the header may move, appear or change.
    @MainActor func testTheHeaderStandsStillWhileAGlassAndATickSync() {
        let app = launch("todayStreak", ["-fixture-sync", "synced"])
        let add = app.buttons["water-add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        // The jug stands under the header: if anything above it grew or shrank, it would move.
        let parts = ["today-day", "streak-current", "today-date", "today-week", "water-jug"]
        func picture() -> [String] {
            parts.map { part in
                let element = app.descendants(matching: .any)[part]
                // The day's spoken label counts the goals done; what is drawn in the header and
                // where it stands may not change.
                let words = part == "today-date" || part == "streak-current" ? element.label : ""
                return "\(part) \(element.frame) \(words)"
            }
        }
        let still = picture()
        assertTheHeaderIsOnlyTheDayTheDateAndTheWeek(app)
        for change in [{ add.tap() }, { app.buttons["ring-walk"].tap() }] {
            change()
            // The fixture server answers in a third of a second: watch across the whole sync.
            for _ in 0..<6 {
                XCTAssertEqual(picture(), still)
                XCTAssertFalse(app.descendants(matching: .any)["sync-status"].exists)
                XCTAssertFalse(app.descendants(matching: .any)["today-sync-problem"].exists)
            }
        }
        XCTAssertEqual(app.descendants(matching: .any)["ring-water"].value as? String, "3,600 of 4,000 millilitres")
        XCTAssertEqual(app.buttons["ring-walk"].value as? String, "Complete")
        assertTheHeaderIsOnlyTheDayTheDateAndTheWeek(app)
        // Both changes did sync: Me would say "2 changes waiting" if they had not.
        app.buttons["tab-account"].tap()
        let status = app.descendants(matching: .any)["sync-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        let synced = NSPredicate(format: "label BEGINSWITH 'Sync: Synced at '")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: synced, object: status)], timeout: 5), .completed,
                       status.label)
    }

    @MainActor func testALastingSyncProblemIsOneSteadyLineThatGoesWhenSyncWorks() {
        // The fixture server refuses the first attempt and its retry, then answers.
        let app = launch("todayStreak", ["-fixture-sync", "recovering"])
        let line = app.staticTexts["today-sync-problem"]
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        XCTAssertEqual(line.label, "Can't sync. Your entries are safe.")
        let retry = app.buttons["today-sync-retry"]
        XCTAssertEqual(retry.label, "Try again")
        XCTAssertFalse(app.descendants(matching: .any)["sync-status"].exists)
        // Logging on does not move or reword it.
        let frame = line.frame
        app.buttons["water-add"].tap()
        app.buttons["ring-walk"].tap()
        XCTAssertEqual(line.label, "Can't sync. Your entries are safe.")
        XCTAssertEqual(line.frame, frame)
        retry.tap()
        XCTAssertTrue(line.waitForNonExistence(timeout: 5))
        XCTAssertFalse(retry.exists)
        XCTAssertEqual(app.descendants(matching: .any)["ring-water"].value as? String, "3,600 of 4,000 millilitres")
        app.buttons["tab-account"].tap()
        let status = app.descendants(matching: .any)["sync-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertTrue(status.label.hasPrefix("Sync: Synced at "), status.label)
    }

    @MainActor func testMeIsWhereTheSyncStateLivesAndSyncNowSyncs() {
        // Three changes wait with no sync running; "Sync now" sends them.
        var app = launch("todayStreak", ["-fixture-tab", "me", "-fixture-sync", "waiting"])
        var status = app.descendants(matching: .any)["sync-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertTrue(status.wait(for: \.label, toEqual: "Sync: 3 changes waiting", timeout: 5), status.label)
        app.buttons["sync-now"].tap()
        let synced = NSPredicate(format: "label BEGINSWITH 'Sync: Synced at '")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: synced, object: status)], timeout: 5), .completed)
        XCTAssertFalse(app.descendants(matching: .any)["sync-detail"].exists)
        // The same explanation as in Journey opens from here.
        app.buttons["account-guide"].tap()
        XCTAssertTrue(app.staticTexts["progress-guide-title"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["progress-guide-drops"].label.contains("You have 112."))
        app.terminate()

        // A server that cannot be reached.
        app = launch("todayStreak", ["-fixture-tab", "me", "-fixture-sync", "failing"])
        status = app.descendants(matching: .any)["sync-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertTrue(status.wait(for: \.label, toEqual: "Sync: Can't sync", timeout: 5), status.label)
        XCTAssertTrue(app.staticTexts["sync-detail"].label.contains("saved on this iPhone and will sync when the connection is back"))
        XCTAssertTrue(app.buttons["sync-now"].exists)
        app.terminate()

        // A sync that does not come back.
        app = launch("todayStreak", ["-fixture-tab", "me", "-fixture-sync", "syncing"])
        status = app.descendants(matching: .any)["sync-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertTrue(status.wait(for: \.label, toEqual: "Sync: Syncing", timeout: 5), status.label)
        app.terminate()

        // The server received this phone's entries before they were written: its clock is ahead.
        app = launch("todayStreak", ["-fixture-tab", "me", "-fixture-sync", "clock"])
        XCTAssertTrue(app.staticTexts["sync-clock"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["sync-clock"].label.contains("clock looks ahead of the server"))
        app.buttons["tab-today"].tap()
        XCTAssertTrue(app.staticTexts["today-sync-problem"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["today-sync-problem"].label, "This iPhone's clock looks ahead. Check Date & Time in Settings.")
        app.terminate()

        // Without a server the phone saves locally by design: no alarm and nothing to press.
        app = launch("account")
        status = app.descendants(matching: .any)["sync-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertEqual(status.label, "Sync: Saved on this iPhone only")
        XCTAssertFalse(app.buttons["sync-now"].exists)
        app.buttons["tab-today"].tap()
        XCTAssertTrue(app.buttons["water-add"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["today-sync-problem"].exists)
    }

    @MainActor func testTheJugTakesATapAndFollowsTheWater() {
        let app = launch("today")
        let jug = app.descendants(matching: .any)["water-jug"]
        XCTAssertTrue(jug.waitForExistence(timeout: 5))
        XCTAssertEqual(jug.label, "Four-litre water jug")
        XCTAssertEqual(jug.value as? String, "2,250 of 4,000 millilitres")
        // A tap is a wave: nothing is logged.
        jug.tap()
        XCTAssertEqual(app.descendants(matching: .any)["ring-water"].value as? String, "2,250 of 4,000 millilitres")
        app.buttons["water-add"].tap()
        XCTAssertEqual(jug.value as? String, "2,700 of 4,000 millilitres")
        jug.tap()
        app.buttons["water-undo"].tap()
        XCTAssertEqual(jug.value as? String, "2,250 of 4,000 millilitres")
        XCTAssertTrue(jug.isHittable)
    }

    @MainActor func testLastRowsCanScrollClearOfTheTabBar() {
        let app = launch("todayStreak")
        let best = app.staticTexts["streak-best"]
        XCTAssertTrue(best.waitForExistence(timeout: 8))
        app.swipeUp()
        XCTAssertLessThan(best.frame.maxY, app.buttons["tab-today"].frame.minY)

        app.buttons["tab-account"].tap()
        let version = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Version")).firstMatch
        XCTAssertTrue(version.waitForExistence(timeout: 5))
        app.swipeUp()
        XCTAssertLessThan(version.frame.maxY, app.buttons["tab-account"].frame.minY)
    }

    @MainActor func testAnEmptyDayFillsFromTheFirstGlassAndEmptiesAgain() {
        let app = launch("today", ["-fixture-water", "0"])
        let jug = app.descendants(matching: .any)["water-jug"]
        XCTAssertTrue(jug.waitForExistence(timeout: 5))
        XCTAssertEqual(jug.value as? String, "0 of 4,000 millilitres")
        XCTAssertFalse(app.buttons["water-undo"].isEnabled)
        app.buttons["water-add"].tap()
        XCTAssertEqual(jug.value as? String, "450 of 4,000 millilitres")
        app.buttons["water-undo"].tap()
        XCTAssertEqual(jug.value as? String, "0 of 4,000 millilitres")
        app.buttons["water-add"].tap()
        XCTAssertEqual(app.descendants(matching: .any)["ring-water"].value as? String, "450 of 4,000 millilitres")
    }

    @MainActor func testPouringUndoingAndCompletingAHabit() {
        let app = launch("today")
        let water = app.descendants(matching: .any)["ring-water"]
        XCTAssertTrue(water.waitForExistence(timeout: 5))
        app.buttons["water-add"].tap()
        XCTAssertEqual(water.value as? String, "2,700 of 4,000 millilitres")
        app.buttons["water-undo"].tap()
        XCTAssertEqual(water.value as? String, "2,250 of 4,000 millilitres")

        let walk = app.buttons["ring-walk"]
        XCTAssertEqual(walk.value as? String, "Not complete")
        walk.tap()
        XCTAssertEqual(walk.value as? String, "Complete")
        walk.tap()
        XCTAssertEqual(walk.value as? String, "Not complete")
    }

    @MainActor func testLastTickShowsDayDoneOnceAndReplayClosesWithATap() {
        let app = launch("todayAlmost", ["-fixture-scroll-to", "today-goals", "-day-ending", "0"])
        let reading = app.buttons["ring-bibleReading"]
        XCTAssertTrue(reading.waitForExistence(timeout: 10))
        reading.tap()
        let close = app.buttons["day-done-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        let headline = app.descendants(matching: .any)["day-done-headline"]
        XCTAssertTrue(headline.label.hasPrefix("Day 12 is done. 12-day streak"))
        XCTAssertEqual(app.staticTexts["day-done-next"].label, "2 more days to your 14-day badge")
        close.tap()
        let replay = app.buttons["day-done-replay"]
        XCTAssertTrue(replay.waitForExistence(timeout: 5))
        reading.tap()
        XCTAssertFalse(replay.exists)
        reading.tap()
        XCTAssertFalse(close.waitForExistence(timeout: 2))
        replay.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertTrue(headline.waitForExistence(timeout: 5))
        headline.tap()
        XCTAssertTrue(replay.waitForExistence(timeout: 5))
    }

    @MainActor func testReducedMotionBadgeHasAnAccessibleCloseAtTheLargestTextSize() {
        let app = launch("todayBadge", ["-day-done", "-reduce-motion", "-UIPreferredContentSizeCategoryName",
                                        "UICTContentSizeCategoryAccessibilityXXXL"])
        let close = app.buttons["day-done-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        XCTAssertTrue(close.isHittable)
        XCTAssertEqual(app.staticTexts["day-done-earned"].label, "Your 14-day badge")
        close.tap()
        XCTAssertTrue(app.buttons["day-done-replay"].waitForExistence(timeout: 5))
    }

    @MainActor func testDietAnswersAndTakingBackEitherAnswer() {
        let app = launch("todayEmpty", ["-fixture-scroll-to", "today-goals"])
        let no = app.buttons["diet-no"]
        let yes = app.buttons["diet-yes"]
        let diet = app.buttons["ring-diet"]
        XCTAssertTrue(no.waitForExistence(timeout: 10))
        XCTAssertEqual(no.label, "Not today")
        XCTAssertEqual(yes.label, "Yes, I ate well")
        no.tap()
        XCTAssertEqual(diet.value as? String, "Not today")
        app.buttons["diet-change"].tap()
        XCTAssertEqual(diet.value as? String, "Not yet answered")
        yes.tap()
        XCTAssertEqual(diet.value as? String, "Yes, I ate well")
        diet.tap()
        XCTAssertTrue(yes.exists && no.exists)
    }

    @MainActor func testTheNoteAfterAMissCanBePutAway() {
        let app = launch("todayAfterMiss")
        let dismiss = app.buttons["today-after-miss-dismiss"]
        XCTAssertTrue(dismiss.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Day 11 slipped.")).firstMatch.exists)
        dismiss.tap()
        XCTAssertFalse(dismiss.exists)
        XCTAssertTrue(app.buttons["water-add"].isHittable)
    }

    @MainActor func testHistoryNeedsTheEditUnlockBeforeALateEntry() {
        let app = launch("history")
        let edit = app.buttons["history-edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["water-add"].isEnabled)
        edit.tap()
        XCTAssertTrue(app.descendants(matching: .any)["history-editing"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["water-add"].isEnabled)
    }

    @MainActor func testAccountShowsTheSignedInEmailAndReminders() {
        let app = launch("account")
        let email = app.staticTexts["account-email"].firstMatch
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        XCTAssertTrue(email.label.hasPrefix("sam@example.com"), email.label)
        XCTAssertTrue(app.staticTexts["reminders-status"].firstMatch.label.contains("on this iPhone"))
        XCTAssertTrue(app.buttons["account-sign-out"].exists)
    }

    @MainActor func testSignInIsTheSignedOutScreen() {
        let app = launch("signIn")
        XCTAssertTrue(app.staticTexts["auth-title"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["auth-title"].label, "Sign in")
        app.buttons["auth-create-account"].tap()
        XCTAssertEqual(app.staticTexts["auth-title"].label, "Create account")
    }

    @MainActor func testTodayStaysUsableAtAnAccessibilityTextSize() {
        let app = launch("today", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        XCTAssertTrue(app.buttons["ring-walk"].waitForExistence(timeout: 5))
        app.buttons["ring-walk"].tap()
        XCTAssertEqual(app.buttons["ring-walk"].value as? String, "Complete")
        app.swipeUp()
        XCTAssertTrue(app.buttons["water-add"].exists)
    }
}

/// Extras use the same fixture-only launch path as the rest of the phone suite.
final class PhoneExtrasUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch(_ fixture: String, large: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", fixture]
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"] }
        app.launch()
        return app
    }

    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable, element.debugDescription)
    }

    @MainActor func testEmptyTodayAndAccountOpenTheSameManagementSheet() {
        let app = launch("today")
        let empty = app.buttons["extras-empty"]
        XCTAssertTrue(empty.waitForExistence(timeout: 5))
        reveal(empty, in: app); empty.tap()
        XCTAssertTrue(app.textFields["extras-new-title"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["extras-active-count"].label, "0/10 extras")
        app.buttons["Done"].tap()
        app.buttons["tab-account"].tap()
        let account = app.buttons["account-extras"]
        reveal(account, in: app); account.tap()
        XCTAssertTrue(app.textFields["extras-new-title"].waitForExistence(timeout: 5))
    }

    @MainActor func testAddRenameAndArchiveRequireConfirmation() {
        let app = launch("today")
        let empty = app.buttons["extras-empty"]
        XCTAssertTrue(empty.waitForExistence(timeout: 5)); reveal(empty, in: app); empty.tap()
        let field = app.textFields["extras-new-title"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap(); field.typeText("Stretch")
        app.buttons["extras-add"].tap()
        app.buttons["Rename Stretch"].tap()
        let rename = app.textFields["extras-rename-title"]
        rename.tap(); rename.typeText(" gently")
        app.buttons["Save name"].tap()
        app.buttons["Archive Stretch gently"].tap()
        XCTAssertTrue(app.staticTexts["It disappears from today on and can't be restored. Earlier days keep their ticks."].waitForExistence(timeout: 5))
        app.alerts["Archive extra?"].buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Archive Stretch gently"].exists)
        app.buttons["Archive Stretch gently"].tap()
        app.alerts["Archive extra?"].buttons["Archive Stretch gently"].tap()
        XCTAssertEqual(app.staticTexts["extras-active-count"].label, "0/10 extras")
    }

    @MainActor func testCapAndInvalidTitlesAreExplained() {
        let app = launch("extrasCap")
        let manage = app.buttons["extras-manage"]
        XCTAssertTrue(manage.waitForExistence(timeout: 5)); reveal(manage, in: app); manage.tap()
        XCTAssertTrue(app.staticTexts["extras-cap"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["extras-active-count"].label, "10/10 extras")
        XCTAssertFalse(app.textFields["extras-new-title"].exists)
        app.buttons["Done"].tap()
        app.terminate()
        let emptyApp = launch("today")
        let empty = emptyApp.buttons["extras-empty"]
        XCTAssertTrue(empty.waitForExistence(timeout: 5)); reveal(empty, in: emptyApp); empty.tap()
        XCTAssertFalse(emptyApp.buttons["extras-add"].isEnabled)
        let field = emptyApp.textFields["extras-new-title"]
        field.tap(); field.typeText(String(repeating: "a", count: 41))
        XCTAssertFalse(emptyApp.buttons["extras-add"].isEnabled)
        XCTAssertTrue(emptyApp.staticTexts["Use a name of 1 to 40 characters on one line."].exists)
    }

    @MainActor func testHistoricalExtrasAreLockedUntilEditAndRelockOnSelection() {
        let app = launch("historyExtras")
        let stretch = app.buttons.matching(NSPredicate(format: "label == %@", "Stretch")).firstMatch
        XCTAssertTrue(stretch.waitForExistence(timeout: 5)); reveal(stretch, in: app)
        XCTAssertFalse(stretch.isEnabled)
        app.buttons["history-edit"].tap()
        XCTAssertTrue(stretch.isEnabled)
        stretch.tap(); XCTAssertEqual(stretch.value as? String, "Done")
        stretch.tap(); XCTAssertEqual(stretch.value as? String, "Not done")
        // The same sheet can move to the next day without returning to the map.
        let next = app.buttons["journey-day-next"]
        if !next.isHittable { app.swipeDown() }
        next.tap()
        XCTAssertEqual(app.staticTexts["journey-day-date"].label, "Thursday 8 October")
        // Still open, it carried over to the next day, marked late and locked again.
        let late = app.buttons.matching(NSPredicate(format: "label == %@", "Stretch, late")).firstMatch
        XCTAssertTrue(late.waitForExistence(timeout: 5)); reveal(late, in: app)
        XCTAssertFalse(late.isEnabled)
        XCTAssertTrue(app.buttons["history-edit"].exists)
    }

    @MainActor func testManagementRemainsUsableAtAccessibilitySize() {
        let app = launch("todayExtras", large: true)
        let manage = app.buttons["extras-manage"]
        XCTAssertTrue(manage.waitForExistence(timeout: 5)); reveal(manage, in: app); manage.tap()
        let rename = app.buttons["Rename Stretch"]
        reveal(rename, in: app); rename.tap()
        let cancel = app.buttons["Cancel"]
        reveal(cancel, in: app); cancel.tap()
        XCTAssertTrue(app.buttons["Done"].isHittable)
    }

    @MainActor func testDeleteAccountNeedsTwoConfirmationsThenSignsOut() {
        let app = launch("account")
        let delete = app.buttons["account-delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5)); reveal(delete, in: app); delete.tap()
        // Step one explains; Cancel and Keep my account leave everything as it was.
        let proceed = app.buttons["delete-account-continue"]
        XCTAssertTrue(proceed.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["This can't be undone."].exists)
        app.buttons["Keep my account"].tap()
        XCTAssertTrue(delete.waitForExistence(timeout: 5)); delete.tap()
        XCTAssertTrue(proceed.waitForExistence(timeout: 5)); reveal(proceed, in: app); proceed.tap()
        // Step two: the final alert. Cancel first, then delete.
        let alert = app.alerts["Delete your account permanently?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(proceed.exists)
        reveal(proceed, in: app); proceed.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Delete account"].tap()
        let notice = app.staticTexts["auth-notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        XCTAssertEqual(notice.label, "Your account and all its challenge history have been deleted.")
        XCTAssertFalse(app.buttons["tab-account"].exists)
    }

    @MainActor func testDeleteAccountOfflineKeepsTheAccountAndSaysSo() {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", "account", "-deletion-fails"]
        app.launch()
        let delete = app.buttons["account-delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5)); reveal(delete, in: app); delete.tap()
        let proceed = app.buttons["delete-account-continue"]
        XCTAssertTrue(proceed.waitForExistence(timeout: 5)); reveal(proceed, in: app); proceed.tap()
        app.alerts["Delete your account permanently?"].buttons["Delete account"].tap()
        let error = app.descendants(matching: .any)["delete-account-error"]
        XCTAssertTrue(error.waitForExistence(timeout: 10))
        XCTAssertTrue(error.label.contains("Your account was not deleted and nothing was removed."), error.label)
        app.buttons["Keep my account"].tap()
        XCTAssertTrue(app.staticTexts["account-email"].firstMatch.waitForExistence(timeout: 5))
    }
}
