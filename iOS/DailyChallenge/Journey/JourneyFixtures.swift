#if DEBUG
import ChallengeCore
import ChallengeSyncKit
import Foundation

/// Launch arguments for the Journey tab on a fixture (`-fixture <screen>`), Debug builds only:
///   -journey-day <number>      opens that challenge day
///   -journey-badge <milestone> opens that badge large (1, 3, 7, 14, 21, 30, 45, 60, 75 or comeback)
///   -journey-calendar          shows the calendar in place of the path
///   -journey-guide             opens "How progress works"; -journey-guide-end opens it at its last entries
///   -fixture-scroll-to <id>    journey-standing, journey-map, journey-week or journey-badges
/// The History fixtures (`history`, `historyExtras`, …) open on the day they select.
@MainActor enum JourneyFixtureArguments {
    /// The arguments are applied once per launch, not each time the tab comes back.
    static var applied = false

    private static var arguments: [String] { ProcessInfo.processInfo.arguments }

    private static func value(after flag: String) -> String? {
        guard arguments.contains("-fixture"), let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static var day: Int? { value(after: "-journey-day").flatMap(Int.init) }

    static var badge: JourneyBadgeChoice? {
        guard let value = value(after: "-journey-badge") else { return nil }
        if value == "comeback" { return .comeback }
        return Int(value).flatMap { Challenge.Progress.milestones.contains($0) ? .streak($0) : nil }
    }

    static var showsCalendar: Bool { arguments.contains("-fixture") && arguments.contains("-journey-calendar") }

    static var showsGuide: Bool { arguments.contains("-fixture") && arguments.contains("-journey-guide") || showsGuideEnd }

    static var showsGuideEnd: Bool { arguments.contains("-fixture") && arguments.contains("-journey-guide-end") }

    static var opensSelectedDay: Bool { value(after: "-fixture")?.hasPrefix("history") == true }
}

extension PhoneFixtures {
    /// The Journey fixtures, each seeded so that the fixed clock (9 October 2026) is the day
    /// named. A finished day is one 4,000 ml pour and the four ticks.
    ///
    /// - `journeyDay1`: started today; 900 ml and the workout.
    /// - `journeyDay12`: the design's day 12: eleven finished days, then 3,150 ml, the workout
    ///   and a clean diet today. 112 drops, level 4, three days to the 14-day badge.
    /// - `journeyAfterMiss`: day 24. Days 1 to 22 finished, day 23 left at water and the workout.
    /// - `journeyDay40`: days 1 to 15 finished, day 16 missed, days 17 to 39 finished, so the
    ///   Comeback badge is earned (day 19) and the 21-day badge came late (day 37).
    /// - `journeyDay75`: all 75 days finished, today the last.
    /// - `journeyAfter75`: day 80, every day before it finished.
    /// - `journeyEmpty`: day 4 of a challenge with nothing recorded at all.
    /// - `journeyGoals`: day 12 with personal goals from today (Gym, Yoga, No sugar, Audiobook,
    ///   3,000 ml in 330 ml glasses), the two activities ticked.
    ///
    /// Past days are written straight into the fixture's own store, one save a day, each at
    /// three in the afternoon of its own day: 75 days through the tracker's single actions
    /// took the simulator a quarter of a minute. Today's entries go through the tracker.
    static func seedJourney(_ screen: Screen, tracker: TrackerModel, app: PhoneApp, directory: URL) {
        guard let owner = tracker.ownerID else { return }
        var store = try! ChallengeStore(ownerID: owner, directory: directory)
        let all: [Challenge.Action] = [.pour(4_000), .setHabit(.workout, completed: true), .setHabit(.walk, completed: true),
                                       .setDiet(.clean), .setHabit(.bibleReading, completed: true)]
        func record(_ actions: [Challenge.Action], _ offset: Int) {
            _ = try! store.record(all: actions, on: journeyDay(offset), at: journeyDay(offset).addingTimeInterval(3 * 3_600))
        }
        func finish(_ offsets: some Sequence<Int>) { for offset in offsets { record(all, offset) } }
        func start(_ days: Int) {
            let first = journeyDay(-(days - 1))
            try! store.start(on: first, timeZone: zone, at: first)
        }
        var today: (glasses: Int, habits: [Challenge.Habit], clean: Bool) = (0, [], false)
        switch screen {
        case .journeyDay1:
            start(1)
            record([.pour(900), .setHabit(.workout, completed: true)], 0)
        case .journeyDay12:
            start(12)
            finish(-11 ... -1)
            today = (7, [.workout], true)
        case .journeyGoals:
            start(12)
            finish(-11 ... -1)
        case .journeyAfterMiss:
            start(24)
            finish(-23 ... -2)
            record([.pour(4_000), .setHabit(.workout, completed: true)], -1)
            today = (1, [], false)
        case .journeyDay40:
            start(40)
            finish(-39 ... -25)
            finish(-23 ... -1)
            today = (5, [.workout], false)
        case .journeyDay75:
            start(75)
            finish(-74 ... 0)
        case .journeyAfter75:
            start(80)
            finish(-79 ... -1)
            today = (5, [.walk], false)
        case .journeyEmpty:
            start(4)
        default:
            return
        }
        tracker.reload()
        tracker.showToday()
        if screen == .journeyGoals {
            _ = tracker.setTargets(customTargets)
            today = (7, [.workout, .walk], false)
        }
        for _ in 0..<today.glasses { tracker.addWater() }
        today.habits.forEach(tracker.toggle)
        if today.clean { tracker.setDiet(.clean) }
        app.tab = .history
        tracker.selectHistoryDay(tracker.today)
    }

    /// Noon of the fixture day `offset` days from the fixed clock's day.
    private static func journeyDay(_ offset: Int) -> Date {
        let calendar = Challenge.calendar(for: zone)
        return calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now))!
            .addingTimeInterval(12 * 3_600)
    }
}
#endif
