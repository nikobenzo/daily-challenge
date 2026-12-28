import XCTest

/// Drive the actual tab and sheets. Debug fixtures use a fixed clock and private temporary store.
final class JourneyUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch(_ fixture: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-fixture", fixture] + extra
        app.launch()
        return app
    }

    @MainActor func testJourneyTabAndJumpMenu() {
        let app = launch("today")
        let tab = app.buttons["tab-history"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        let today = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ", today, ")).firstMatch
        XCTAssertTrue(today.wait(for: \.isHittable, toEqual: true, timeout: 8))
        let navigation = app.buttons["journey-navigation"]
        navigation.tap()
        let week = app.buttons["This week"]
        XCTAssertTrue(week.waitForExistence(timeout: 5))
        week.tap()
        let recap = app.descendants(matching: .any)["journey-week"]
        XCTAssertTrue(recap.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(recap.label.contains("of 7 days finished"))
        navigation.tap()
        app.buttons["Today on the path"].tap()
        XCTAssertTrue(today.wait(for: \.isHittable, toEqual: true, timeout: 5))
    }

    /// The tabs share a tracker. A correction must reach Today without leaving it on a past date.
    @MainActor func testPourOnTodayCorrectInJourneyAndReturnThroughMe() {
        let app = launch("todayStreak")
        let add = app.buttons["water-add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        app.buttons["tab-history"].tap()
        let step = app.buttons["journey-day-12"]
        XCTAssertTrue(step.wait(for: \.isHittable, toEqual: true, timeout: 10))
        step.tap()
        let total = app.descendants(matching: .any)["water-total"]
        XCTAssertTrue(total.wait(for: \.label, toEqual: "Water, 3,600 of 4,000 millilitres", timeout: 5))
        XCTAssertFalse(app.buttons["water-undo"].isEnabled)
        app.buttons["history-edit"].tap()
        app.buttons["water-undo"].tap()
        XCTAssertEqual(total.label, "Water, 3,150 of 4,000 millilitres")
        app.buttons["journey-day-previous"].tap()
        XCTAssertEqual(app.staticTexts["journey-day-title"].label, "Day 11")
        XCTAssertFalse(add.isEnabled)
        app.buttons["journey-day-done"].tap()

        let me = app.buttons["tab-account"]
        XCTAssertTrue(me.wait(for: \.isHittable, toEqual: true, timeout: 5))
        me.tap()
        XCTAssertTrue(app.buttons["account-welcome-replay"].waitForExistence(timeout: 5))
        app.buttons["tab-today"].tap()
        XCTAssertTrue(add.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        let water = app.descendants(matching: .any)["ring-water"]
        XCTAssertEqual(water.value as? String, "3,150 of 4,000 millilitres")
        add.tap()
        XCTAssertEqual(water.value as? String, "3,600 of 4,000 millilitres")
    }

    @MainActor func testPathOpensOnTodayAndCorrectionChangesTheStep() {
        let app = launch("journeyDay12")
        let today = app.buttons["journey-day-12"]
        XCTAssertTrue(today.wait(for: \.isHittable, toEqual: true, timeout: 12))
        XCTAssertEqual(today.label, "Day 12, today, 2 of 5 done")
        XCTAssertFalse(app.buttons["journey-day-13"].exists)
        let future = app.descendants(matching: .any)["journey-day-14"]
        XCTAssertEqual(future.label, "Day 14, to come, 14-day badge, 3 days to go")
        let ninth = app.buttons["journey-day-9"]
        XCTAssertEqual(ninth.label, "Day 9, finished")
        ninth.tap()
        let undo = app.buttons["water-undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertFalse(undo.isEnabled)
        app.buttons["history-edit"].tap()
        undo.tap()
        let total = app.descendants(matching: .any)["water-total"]
        XCTAssertEqual(total.label, "Water, 0 of 4,000 millilitres")
        app.buttons["journey-day-done"].tap()
        XCTAssertTrue(ninth.wait(for: \.label, toEqual: "Day 9, missed", timeout: 5))
        ninth.tap()
        XCTAssertTrue(app.buttons["history-edit"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["water-add"].isEnabled)
    }

    @MainActor func testCalendarCanOpenTheStartButNeverBeforeItOrAfterToday() {
        let app = launch("journeyDay12", ["-fixture-scroll-to", "journey-map"])
        let calendar = app.buttons["Calendar"]
        XCTAssertTrue(calendar.wait(for: \.isHittable, toEqual: true, timeout: 12))
        calendar.tap()
        XCTAssertTrue(app.buttons["Previous month"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Next month"].isEnabled)
        XCTAssertFalse(app.buttons["10 October 2026, day 13, to come"].isEnabled)
        app.buttons["Previous month"].tap()
        XCTAssertFalse(app.buttons["Previous month"].isEnabled)
        XCTAssertFalse(app.buttons["27 September 2026, outside the challenge"].isEnabled)
        app.buttons["28 September 2026, day 1, finished"].tap()
        XCTAssertTrue(app.buttons["journey-day-next"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["journey-day-previous"].isEnabled)
        XCTAssertEqual(app.staticTexts["journey-day-title"].label, "Day 1")
    }

    @MainActor func testBadgeJumpAndDetails() {
        let app = launch("journeyDay12", ["-fixture-scroll-to", "journey-standing"])
        let jump = app.buttons["journey-badges-row"]
        XCTAssertTrue(jump.wait(for: \.isHittable, toEqual: true, timeout: 12))
        jump.tap()
        let badge = app.buttons["journey-badge-14"]
        XCTAssertTrue(badge.wait(for: \.isHittable, toEqual: true, timeout: 6))
        XCTAssertEqual(badge.label, "14-day badge, not yet earned, 3 days to go")
        XCTAssertFalse(app.buttons["journey-badge-comeback"].exists)
        badge.tap()
        XCTAssertTrue(app.staticTexts["journey-badge-title"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["journey-badge-title"].label, "14-day badge")
        app.buttons["journey-badge-done"].tap()
        let earned = app.buttons["journey-badge-7"]
        XCTAssertTrue(earned.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(earned.label, "7-day badge, earned on day 7, 4 October")
    }

    /// Drops, level and the next badge are Journey's alone, and "How progress works" explains them
    /// with the person's own numbers.
    @MainActor func testJourneyShowsDropsLevelAndNextBadgeAndExplainsThem() {
        let app = launch("journeyDay12", ["-fixture-scroll-to", "journey-standing"])
        let level = app.descendants(matching: .any)["journey-level"]
        XCTAssertTrue(level.wait(for: \.isHittable, toEqual: true, timeout: 12))
        XCTAssertEqual(level.label, "Level 4, 112 drops")
        XCTAssertEqual(level.value as? String, "48 drops to level 5")
        XCTAssertEqual(app.buttons["journey-badges-row"].label, "3 of 9 badges, 3 days to your 14-day badge")
        // The sync state is Me's.
        XCTAssertFalse(app.descendants(matching: .any)["sync-status"].exists)

        // From the row under the numbers.
        let row = app.buttons["journey-guide"]
        XCTAssertEqual(row.label, "How progress works")
        if !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.staticTexts["progress-guide-title"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["progress-guide-title"].label, "How progress works")
        func entry(_ topic: String) -> String { app.descendants(matching: .any)["progress-guide-\(topic)"].label }
        XCTAssertTrue(entry("day").hasSuffix("Today is day 12 of 75."), entry("day"))
        XCTAssertTrue(entry("streak").hasSuffix("Yours is 11 days. Your best is 11 days."), entry("streak"))
        XCTAssertTrue(entry("badges").hasSuffix("You have 3 of the nine. Finish 3 more days in a row, today included, for your 14-day badge."),
                      entry("badges"))
        XCTAssertTrue(entry("drops").hasPrefix("Drops. You earn one for every goal you finish, and five more when you finish all five in a day."),
                      entry("drops"))
        XCTAssertTrue(entry("drops").hasSuffix("You have 112. A missed day never takes drops away."), entry("drops"))
        XCTAssertTrue(entry("level").hasSuffix("You are on level 4, which starts at 90 drops. Level 5 starts at 160: 48 to go."), entry("level"))
        XCTAssertTrue(entry("stage").hasSuffix("Day 12 is in Habit."), entry("stage"))
        let done = app.buttons["progress-guide-done"]
        for _ in 0..<4 where !done.isHittable { app.swipeUp() }
        done.tap()
        XCTAssertTrue(app.staticTexts["progress-guide-title"].waitForNonExistence(timeout: 5))

        // And from the header, wherever the path is scrolled to.
        let button = app.buttons["journey-guide-button"]
        XCTAssertEqual(button.label, "How progress works")
        button.tap()
        XCTAssertTrue(app.staticTexts["progress-guide-title"].waitForExistence(timeout: 5))
    }

    @MainActor func testTheGuideUsesThePersonsOwnNumbersPastDay75() {
        let app = launch("todayDay82", ["-fixture-tab", "journey", "-journey-guide"])
        XCTAssertTrue(app.staticTexts["progress-guide-title"].waitForExistence(timeout: 12))
        func entry(_ topic: String) -> String { app.descendants(matching: .any)["progress-guide-\(topic)"].label }
        XCTAssertTrue(entry("day").hasSuffix("The challenge runs for 75 days and the count carries on: today is day 82."), entry("day"))
        XCTAssertTrue(entry("streak").hasSuffix("No streak is running now. Your best is 9 days."), entry("streak"))
        // Ten, as Journey's own row counts them: nine for streaks and the Comeback badge.
        XCTAssertTrue(entry("badges").hasPrefix("Badges. There are ten. Nine are for streaks of 1, 3, 7, 14, 21, 30, 45, 60 and 75 days; "
            + "the Comeback badge is for three finished days in a row straight after a missed day."), entry("badges"))
        XCTAssertTrue(entry("badges").hasSuffix("You have 3 of the ten. Finish 14 days in a row, starting today, for your 14-day badge. "
            + "Finish 3 days in a row to earn the Comeback badge."), entry("badges"))
        XCTAssertTrue(entry("drops").hasSuffix("You have 121. A missed day never takes drops away."), entry("drops"))
        XCTAssertTrue(entry("level").hasSuffix("You are on level 4, which starts at 90 drops. Level 5 starts at 160: 39 to go."), entry("level"))
        XCTAssertTrue(entry("stage").hasSuffix("Every day after day 75 is in Summit."), entry("stage"))
        // The row behind the sheet gives the same total.
        let done = app.buttons["progress-guide-done"]
        for _ in 0..<4 where !done.isHittable { app.swipeUp() }
        done.tap()
        XCTAssertTrue(app.staticTexts["progress-guide-title"].waitForNonExistence(timeout: 5))
        let row = app.buttons["journey-badges-row"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(row.label, "3 of 10 badges, 14 days to your 14-day badge")
    }

    @MainActor func testTodayIsReachableAfterTheSummitAtLargeText() {
        let app = launch("journeyAfter75", ["-appearance", "dark", "-UIPreferredContentSizeCategoryName",
                                             "UICTContentSizeCategoryAccessibilityL"])
        let today = app.buttons["journey-day-80"]
        XCTAssertTrue(today.wait(for: \.isHittable, toEqual: true, timeout: 20))
        today.tap()
        XCTAssertTrue(app.buttons["journey-day-previous"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["journey-day-next"].isEnabled)
        XCTAssertTrue(app.buttons["history-edit"].exists)
        XCTAssertFalse(app.buttons["water-add"].isEnabled)
    }

    @MainActor func testPersonalGoalsAndTheDayBeforeTheChange() {
        let app = launch("historyGoals")
        let glass = app.buttons["water-add"]
        XCTAssertTrue(glass.waitForExistence(timeout: 10))
        XCTAssertEqual(glass.label, "Add 330 millilitres of water")
        XCTAssertEqual(app.buttons["day-walk"].label, "Yoga, 30 minutes")
        app.buttons["journey-day-previous"].tap()
        XCTAssertEqual(glass.label, "Add 450 millilitres of water")
        XCTAssertEqual(app.buttons["day-walk"].label, "Walk, 45 minutes")
        XCTAssertFalse(glass.isEnabled)
    }

    @MainActor func testArchivedAndLateExtrasStayOnTheirOwnDays() {
        let app = launch("historyExtrasEditing")
        let extra = app.buttons.matching(NSPredicate(format: "label == %@", "Read a chapter")).firstMatch
        XCTAssertTrue(extra.waitForExistence(timeout: 10))
        XCTAssertTrue(extra.isEnabled)
        XCTAssertEqual(extra.value as? String, "Done")
        app.terminate()
        let carry = launch("historyCarryOver")
        let late = carry.buttons.matching(NSPredicate(format: "label == %@", "Read a chapter, late")).firstMatch
        XCTAssertTrue(late.waitForExistence(timeout: 10))
        XCTAssertFalse(late.isEnabled)
        XCTAssertFalse(carry.buttons["Call family"].exists)
    }
}
