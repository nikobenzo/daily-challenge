import ChallengeCore
import ChallengeSyncKit
import Foundation
import Testing
@testable import Daily_Challenge

/// "How progress works" prints the person's own numbers. Each is checked here against the rules
/// (docs/progress-rules.md) on the fixtures a Debug launch uses.
@MainActor @Suite(.serialized) struct ProgressGuideTests {
    private func guide(_ screen: PhoneFixtures.Screen, then change: (TrackerModel) -> Void = { _ in }) throws -> ProgressGuide {
        let suite = "guide-tests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let tracker = PhoneFixtures.make(screen, defaults: defaults, directory: directory).tracker
        change(tracker)
        return ProgressGuide(try #require(tracker.challenge?.progress(asOf: tracker.now)))
    }

    private func progress(_ screen: PhoneFixtures.Screen) throws -> Challenge.Progress {
        let suite = "guide-tests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let tracker = PhoneFixtures.make(screen, defaults: defaults, directory: directory).tracker
        return try #require(tracker.challenge?.progress(asOf: tracker.now))
    }

    @Test func theRulesAreSaidOnceInPlainWords() throws {
        let guide = try guide(.journeyDay12)
        #expect(guide.entries.map(\.topic) == [.day, .streak, .badges, .drops, .level, .stage])
        #expect(guide.entries.map(\.title) == ["Day", "Streak", "Badges", "Drops", "Level", "Stage"])
        #expect(guide[.day].rule == "Days are counted from your start date, one for every day on the calendar, whether or not you finish it.")
        #expect(guide[.streak].rule == "The days in a row on which you finished all five goals. Today counts once it is finished, "
            + "and a missed day starts the streak again.")
        #expect(guide[.badges].rule == "There are nine, for streaks of 1, 3, 7, 14, 21, 30, 45, 60 and 75 days. "
            + "You earn each one once and keep it after a missed day.")
        #expect(guide[.drops].rule == "You earn one for every goal you finish, and five more when you finish all five in a day. "
            + "Water earns its drop when you reach the day's goal.")
        #expect(guide[.level].rule == "Levels come from your drops, and each level takes more drops than the one before. "
            + "A missed day never takes a level away.")
        #expect(guide[.stage].rule == "The 75 days come in five stages: Spark (days 1 to 7), Habit (8 to 21), Grit (22 to 45), "
            + "Stride (46 to 60) and Summit (61 to 75). Your stage follows the day count, not your streak.")
        // The words above carry the rules' own figures.
        #expect(Challenge.Progress.milestones == [1, 3, 7, 14, 21, 30, 45, 60, 75])
        #expect(Challenge.Progress.dropsPerRequirement == 1 && Challenge.Progress.completeDayBonus == 5)
        #expect(Challenge.Progress.Stage.allCases.map(\.days) == [1...7, 8...21, 22...45, 46...60, 61...75])
        for entry in guide.entries { #expect(!(entry.rule + entry.yours).contains("!")) }
    }

    @Test func dayTwelveOfTheDesign() throws {
        // Eleven finished days, then 3,150 ml, the workout and a clean diet: 112 drops.
        let guide = try guide(.journeyDay12)
        #expect(guide[.day].yours == "Today is day 12 of 75.")
        #expect(guide[.streak].yours == "Yours is 11 days. Your best is 11 days.")
        #expect(guide[.badges].yours == "You have 3 of the nine. Finish 3 more days in a row, today included, for your 14-day badge.")
        #expect(guide[.drops].yours == "You have 112. A missed day never takes drops away.")
        #expect(guide[.level].yours == "You are on level 4, which starts at 90 drops. Level 5 starts at 160: 48 to go.")
        #expect(guide[.stage].yours == "Day 12 is in Habit.")
    }

    @Test func pastDay75WithNoStreak() throws {
        // The owner's case: 9 finished days, 121 drops, six missed days behind today.
        let guide = try guide(.todayDay82)
        #expect(guide[.day].yours == "The challenge runs for 75 days and the count carries on: today is day 82.")
        #expect(guide[.streak].yours == "No streak is running now. Your best is 9 days.")
        #expect(guide[.badges].rule == "There are ten. Nine are for streaks of 1, 3, 7, 14, 21, 30, 45, 60 and 75 days; "
            + "the Comeback badge is for three finished days in a row straight after a missed day. "
            + "You earn each one once and keep it after a missed day.")
        #expect(guide[.badges].yours == "You have 3 of the ten. Finish 14 days in a row, starting today, for your 14-day badge. "
            + "Finish 3 days in a row to earn the Comeback badge.")
        #expect(guide[.drops].yours == "You have 121. A missed day never takes drops away.")
        #expect(guide[.level].yours == "You are on level 4, which starts at 90 drops. Level 5 starts at 160: 39 to go.")
        #expect(guide[.stage].yours == "Every day after day 75 is in Summit.")
    }

    @Test func theNextBadgeCountsTodayOnlyWhileItIsOpen() throws {
        // Day 12 finished: a 12-day streak, so two more days, and today is not one of them.
        #expect(try guide(.todayDone)[.badges].yours == "You have 3 of the nine. Finish 2 more days in a row for your 14-day badge.")
        #expect(try guide(.todayDone)[.drops].yours.hasPrefix("You have 120."))
        // Day 14 with the reading left: finishing today is all it takes.
        #expect(try guide(.todayBadge)[.badges].yours == "You have 3 of the nine. Finish all five today for your 14-day badge.")
        let earned = try guide(.todayBadge) { $0.toggle(.bibleReading) }
        #expect(earned[.badges].yours == "You have 4 of the nine. Finish 7 more days in a row for your 21-day badge.")
        #expect(earned[.streak].yours == "Yours is 14 days. Your best is 14 days.")
    }

    @Test func aComebackEarnedAndAllNineHeld() throws {
        // Day 40: day 16 missed, a 23-day streak since, Comeback earned on day 19. Five streak
        // badges and Comeback make six of the ten, as Journey's row says.
        let day40 = try guide(.journeyDay40)
        #expect(day40[.badges].rule.hasPrefix("There are ten. Nine are for streaks of 1, 3, 7, 14, 21, 30, 45, 60 and 75 days; the Comeback badge"))
        #expect(day40[.badges].yours == "You have 6 of the ten, the Comeback badge among them. "
            + "Finish 7 more days in a row, today included, for your 30-day badge.")
        #expect(day40[.streak].yours == "Yours is 23 days. Your best is 23 days.")
        #expect(day40[.stage].yours == "Day 40 is in Grit.")
        // All 75 days finished: 750 drops is level 9, which runs from 640 to 810.
        let day75 = try guide(.journeyDay75)
        #expect(day75[.day].yours == "Today is day 75 of 75.")
        // No day was ever missed, so there are nine, and Journey says "All 9 badges".
        #expect(day75[.badges].rule.hasPrefix("There are nine, for streaks of"))
        #expect(day75[.badges].yours == "You have all nine.")
        #expect(day75[.drops].yours.hasPrefix("You have 750."))
        #expect(day75[.level].yours == "You are on level 9, which starts at 640 drops. Level 10 starts at 810: 60 to go.")
        #expect(day75[.stage].yours == "Day 75 is in Summit.")
    }

    @Test func beforeTheStartAndOnAnEmptyFirstDays() throws {
        let before = try guide(.todayBeforeStart)
        #expect(before[.day].yours == "Your day 1 is still to come.")
        #expect(before[.streak].yours == "Yours starts with your first finished day.")
        #expect(before[.badges].yours == "You have 0 of the nine. Your first finished day earns your 1-day badge.")
        #expect(before[.drops].yours.hasPrefix("You have 0."))
        #expect(before[.level].yours == "You are on level 1, which starts at 0 drops. Level 2 starts at 10: 10 to go.")
        #expect(before[.stage].yours == "You start in Spark.")
        // Day 4 with nothing recorded: three missed days, so the Comeback badge is on the shelf.
        let empty = try guide(.journeyEmpty)
        #expect(empty[.streak].yours == "Finish all five today to start one.")
        #expect(empty[.badges].yours == "You have 0 of the ten. Finish all five today for your 1-day badge. "
            + "Finish 3 days in a row to earn the Comeback badge.")
    }

    /// Journey's row ("3 of 10 badges") and the guide give one total, on every fixture: nine until
    /// a day has been missed, ten once the Comeback badge is on the shelf.
    @Test func theGuideCountsBadgesAsJourneyDoes() throws {
        let screens: [PhoneFixtures.Screen] = [.todayBeforeStart, .journeyDay1, .journeyDay12, .journeyEmpty, .journeyAfterMiss,
                                               .journeyDay40, .journeyDay75, .journeyAfter75, .todayDay82, .todayBadge]
        var totals: Set<Int> = []
        for screen in screens {
            let progress = try progress(screen)
            let (earned, all) = JourneyWords.badgeTally(progress)
            totals.insert(all)
            let total = ProgressGuide.word(all)
            let entry = ProgressGuide(progress)[.badges]
            #expect(all == (progress.comeback == .unavailable ? 9 : 10), "\(screen)")
            #expect(entry.rule.hasPrefix(all == 10 ? "There are ten. Nine are for streaks of " : "There are nine, for streaks of "), "\(screen)")
            #expect(entry.rule.contains("Comeback") == (all == 10), "\(screen)")
            if earned == all {
                #expect(JourneyWords.badgeCount(progress) == "All \(all) badges", "\(screen)")
                #expect(entry.yours == "You have all \(total).", "\(screen)")
            } else {
                #expect(JourneyWords.badgeCount(progress) == "\(earned) of \(all) badges", "\(screen)")
                #expect(entry.yours.hasPrefix("You have \(earned) of the \(total)"), "\(screen)")
            }
        }
        // Both totals are met among the fixtures.
        #expect(totals == [9, 10])
    }

    @Test func aLevelStartsAtTenTimesTheSquareOfTheLevelBefore() {
        for drops in 0...2_000 {
            let level = Challenge.Progress.Level(drops: drops)
            let bounds = ProgressGuide.levelBounds(level, drops: drops)
            #expect(bounds.start == 10 * (level.number - 1) * (level.number - 1))
            #expect(bounds.next == 10 * level.number * level.number)
            #expect(bounds.start <= drops && drops < bounds.next)
            #expect(bounds.next - drops == level.dropsToNextLevel)
        }
        #expect(ProgressGuide.word(5) == "five" && ProgressGuide.word(9) == "nine" && ProgressGuide.word(12) == "12")
    }
}
