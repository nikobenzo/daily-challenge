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
