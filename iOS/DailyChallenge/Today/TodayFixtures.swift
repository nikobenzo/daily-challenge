#if DEBUG
import ChallengeCore
import ChallengeSyncKit
import Foundation

/// Debug builds only: the Today fixtures of the redesign and the launch arguments that show
/// "Day is done" (docs/ios-today.md). Like every fixture they live in a temporary folder and touch
/// no account, Keychain or network.
///
/// `-fixture <name>`:
/// - `todayStreak`: the design's Today. Day 12, days 1 to 11 finished, 3,150 ml, the workout and the diet done.
/// - `todayEmpty`: the same day with nothing logged yet.
/// - `todayAlmost`: the same day with four of five done; the reading is left.
/// - `todayDone`: the same day finished (the design's "Day is done": a 12-day streak).
/// - `todayAfterMiss`: day 12 after day 11 was left at water and the workout.
/// - `todayBeforeStart`: a challenge whose day 1 is in three days.
/// - `todayBadge`: day 14 with four of five done; the reading earns the 14-day badge.
/// - `todayDay75`: day 75 with four of five done after 74 finished days; the reading earns the last badge.
/// - `todayAfter75`: day 78, all 77 preceding days finished, today in progress.
/// - `todayLived`: day 60 with a history as long as a person's, for measuring (PerfFixtures.swift).
/// - `todayLivedLong`: day 120 of the same, a history twice the size.
/// - `todayDay82`: day 82 with no streak. Days 1 to 9 were finished, ten later days were left part done and
///   the last six were missed; today has 3,150 ml, the workout and the diet. 121 drops, level 4, three badges.
///
/// `-after-miss-away` starts with the note after a missed day already put away.
///
/// On any Today fixture whose day is finished: `-day-done` opens "Day is done" at launch,
/// `-day-ending <0…7>` picks its ending, `-day-done-time <seconds>` holds its confetti and drops at
/// one moment (pair it with `-jug-pose <move>:<seconds>` for the jug), and `-reduce-motion` shows
/// Today and the celebration as Reduce Motion does.
extension PhoneFixtures {
    static var todayScenes: Set<Screen> {
        [.todayStreak, .todayEmpty, .todayAlmost, .todayDone, .todayAfterMiss, .todayBeforeStart, .todayBadge, .todayDay75,
         .todayAfter75, .todayDay82, .todayLived, .todayLivedLong]
    }

    static var afterMissPutAway: Bool { isFixtureLaunch && ProcessInfo.processInfo.arguments.contains("-after-miss-away") }

    static var showingDayDone: Bool { isFixtureLaunch && ProcessInfo.processInfo.arguments.contains("-day-done") }

    static var reducesMotion: Bool { isFixtureLaunch && ProcessInfo.processInfo.arguments.contains("-reduce-motion") }

    static var dayEnding: Int? { todayArgument("-day-ending").flatMap(Int.init) }

    static var dayDoneTime: Double? { todayArgument("-day-done-time").flatMap(Double.init) }

    /// Constrain the screens to a smaller phone's width on a single shared simulator.
    static var todayWidth: CGFloat? {
        guard let points = todayArgument("-today-width").flatMap(Int.init), points >= 320 else { return nil }
        return CGFloat(points)
    }

    private static func todayArgument(_ flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard isFixtureLaunch, let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    /// Seeds one of the scenes above. The days behind today are written straight into the fixture's
    /// own store, a day at a time (75 of them through the tracker take a launch too long); today is
    /// then logged through the tracker, as a person would.
    static func seedToday(_ screen: Screen, tracker: TrackerModel, directory: URL) {
        guard let owner = tracker.ownerID, var store = try? ChallengeStore(ownerID: owner, directory: directory) else { return }
        func day(_ offset: Int) -> Date {
            let calendar = Challenge.calendar(for: zone)
            return calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now))!.addingTimeInterval(12 * 3_600)
        }
        let finished: [Challenge.Action] = [.pour(4_000), .setHabit(.workout, completed: true), .setHabit(.walk, completed: true),
                                            .setDiet(.clean), .setHabit(.bibleReading, completed: true)]
        /// Starts the challenge `first` days from today and finishes every day of `days`.
        func history(from first: Int, finish days: some Sequence<Int>) {
            try? store.start(on: day(first), timeZone: zone, at: now)
            for offset in days { _ = try? store.record(all: finished, on: day(offset), at: now) }
        }
        /// Everything but the reading.
        func allButReading() {
            tracker.addWater(4_000)
            tracker.toggle(.workout)
            tracker.toggle(.walk)
            tracker.setDiet(.clean)
        }
        switch screen {
        case .todayBeforeStart:
            // The app itself starts a challenge today or earlier; one that starts later comes from
            // another device, or from a phone whose clock was ahead.
            history(from: 3, finish: EmptyCollection())
        case .todayAfterMiss:
            history(from: -11, finish: -11 ... -2)
            _ = try? store.record(all: [.pour(1_800), .setHabit(.workout, completed: true)], on: day(-1), at: now)
        case .todayBadge:
            history(from: -13, finish: -13 ... -1)
        case .todayDay75:
            history(from: -74, finish: -74 ... -1)
        case .todayAfter75:
            history(from: -77, finish: -77 ... -1)
        case .todayDay82:
            // 90 drops from the nine finished days, 29 from the days left part done, 2 from today.
            history(from: -81, finish: -81 ... -73)
            let three: [Challenge.Action] = [.pour(4_000), .setHabit(.workout, completed: true), .setHabit(.walk, completed: true)]
            for offset in [-70, -66, -61, -55, -48, -40, -33, -25, -16] { _ = try? store.record(all: three, on: day(offset), at: now) }
            _ = try? store.record(all: Array(three.dropFirst()), on: day(-9), at: now)
        case .todayLived:
            seedLivedHistory(into: &store, day: day)
        case .todayLivedLong:
            seedLivedHistory(into: &store, days: 119, day: day)
        default:
            // Day 12 of the design: eleven finished days behind it.
            history(from: -11, finish: -11 ... -1)
        }
        tracker.reload()
        tracker.showToday()
        switch screen {
        case .todayBeforeStart, .todayEmpty: break
        case .todayAfterMiss: tracker.addWater()
        case .todayBadge, .todayDay75, .todayAlmost:
            allButReading()
            if showingDayDone { tracker.toggle(.bibleReading) }
        case .todayDone:
            allButReading()
            tracker.toggle(.bibleReading)
        case .todayAfter75:
            for _ in 0..<4 { tracker.addWater() }
            tracker.toggle(.workout)
        default:
            // 3,150 ml: seven glasses.
            if let water = todayWater {
                if water > 0 { tracker.addWater(water) }
            } else {
                for _ in 0..<7 { tracker.addWater() }
            }
            tracker.toggle(.workout)
            tracker.setDiet(.clean)
        }
    }
}
#endif
