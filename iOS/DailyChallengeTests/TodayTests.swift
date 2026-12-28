import ChallengeCore
import ChallengeSyncKit
import Foundation
import Testing
@testable import Daily_Challenge

/// Each test has a new phone, private defaults and an isolated celebration ledger.
@MainActor struct TodayTests {
    private func withPhone(_ scene: PhoneFixtures.Screen, _ check: (TrackerModel, Challenge.Progress) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("today-\(UUID())")
        let suite = "today-tests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let phone = PhoneFixtures.make(scene, defaults: defaults, directory: directory)
        let tracker = phone.tracker
        try check(tracker, #require(tracker.challenge?.progress(asOf: tracker.now)))
    }

    @Test func dayTwelveShowsTheNumbersFromTheDesign() throws {
        try withPhone(.todayStreak) { tracker, progress in
            #expect(TodayWords.spokenDay(progress, startsIn: 0) == "Day 12 of 75, 2 of 5 done")
            #expect(TodayWords.streak(progress.currentStreak) == "11-day streak")
            #expect(progress.week.map(\.number) == Array(8...14))
            #expect(progress.week.last?.carriesNextBadge == true)
            // Drops, level and the days to a badge are Journey's: Today has no line for them.
            #expect(TodayWords.startLine(progress, firstDay: "Monday") == nil)
            #expect(TodayWords.spokenWeek(progress) == "This week, days 8 to 14. 4 finished. Today is day 12, 2 of 5 done. "
                + "Your 14-day badge can be earned on day 14.")
            #expect(tracker.summary?.waterMillilitres == 3_150)
            #expect(TodayWords.nextUp(progress) == "Next up: Water · 2 glasses to go")
            #expect(DayDoneModel(progress) == nil)
        }
    }

    @Test func anEmptyDayHasNineGlassesAndNoUndo() throws {
        try withPhone(.todayEmpty) { tracker, progress in
            #expect(!tracker.canUndo)
            #expect(progress.today.requirementsMet == 0)
            #expect(TodayWords.nextUp(progress) == "Next up: Water · 9 glasses to go")
            #expect(TodayWords.dietYes(.init(name: "Diet")) == "Yes, I ate well")
            #expect(TodayWords.dietAnswer(.missed, .init(name: "Diet")) == "Not today")
        }
    }

    @Test func customGoalsDriveTheWaterAndNextActivity() throws {
        try withPhone(.todayGoals) { tracker, progress in
            #expect(TodayWords.nextUp(progress) == "Next up: Water · 3 glasses to go")
            let targets = try #require(tracker.summary?.targets)
            #expect(TodayWords.dietQuestion(targets.diet) == "No sugar today?")
            tracker.addWater(750)
            let next = try #require(tracker.challenge?.progress(asOf: tracker.now))
            #expect(TodayWords.nextUp(next) == "Next up: Yoga · 30 min")
        }
    }

    @Test func afterAMissKeepsAchievementsAndNamesTheDay() throws {
        try withPhone(.todayAfterMiss) { _, progress in
            let note = try #require(progress.afterMiss)
            #expect(TodayWords.slipped(note) == "Day 11 slipped.")
            #expect(TodayWords.restart(note) == "Your streak starts again today.")
            #expect(TodayWords.kept(note) == ["10 finished days", "Level 4", "3 badges"])
            #expect(TodayWords.toBeat(note) == "Best streak to beat: 10 days")
            // The badges earned on days 1, 3 and 7 and the next one, on day 25, are outside this week.
            #expect(TodayWords.spokenWeek(progress) == "This week, days 8 to 14. 3 finished. 1 not finished. "
                + "Today is day 12, 0 of 5 done.")
        }
    }

    @Test func beforeTheStartNothingCanBeLogged() throws {
        try withPhone(.todayBeforeStart) { tracker, progress in
            #expect(!tracker.canEdit)
            #expect(TodayWords.dayTitle(progress, startsIn: 3) == "Starts in 3 days")
            #expect(TodayWords.dayOutOf(progress) == nil)
            #expect(TodayWords.startLine(progress, firstDay: "Monday") == "Day 1 is Monday.")
            // No streak is shown before day 1: "No streak yet" would mean nothing.
            #expect(!TodayWords.showsStreak(progress))
            #expect(TodayWords.spokenWeek(progress) == "This week, days 1 to 7. Still to come.")
            #expect(TodayWords.nextUp(progress).contains("day 1"))
        }
    }

    @Test func afterDay75TheCountContinues() throws {
        try withPhone(.todayAfter75) { tracker, progress in
            #expect(tracker.canEdit)
            #expect(TodayWords.dayTitle(progress, startsIn: 0) == "Day 78")
            #expect(TodayWords.dayOutOf(progress) == nil)
            #expect(TodayWords.startLine(progress, firstDay: "") == nil)
        }
    }

    @Test func pastDay75WithNoStreakTodaySaysOnlyTheDayAndTheStreak() throws {
        try withPhone(.todayDay82) { tracker, progress in
            #expect(TodayWords.spokenDay(progress, startsIn: 0) == "Day 82, 2 of 5 done")
            #expect(TodayWords.showsStreak(progress))
            #expect(TodayWords.streak(progress.currentStreak) == "No streak yet")
            #expect(TodayWords.startLine(progress, firstDay: "") == nil)
            #expect(tracker.summary?.waterMillilitres == 3_150)
            #expect(progress.drops == 121)
            #expect(progress.level.number == 4)
            #expect(progress.badges.map(\.milestone) == [1, 3, 7])
            #expect(progress.nextBadge?.daysLeft == 14)
            #expect(progress.week.map(\.number) == Array(76...82))
            #expect(TodayWords.spokenWeek(progress) == "This week, days 76 to 82. None finished yet. 6 not finished. "
                + "Today is day 82, 2 of 5 done.")
        }
    }

    @Test func theLedgerAllowsOneAutomaticEndingAndReplayNeedsNoWrite() throws {
        try withPhone(.todayAlmost) { tracker, initial in
            #expect(DayDoneModel(initial) == nil)
            #expect(tracker.celebration == nil)
            let feel = TodayFeel()
            feel.perform(on: tracker, row: 4) { tracker.toggle(.bibleReading) }
            #expect(feel.pulse?.kind == .dayComplete)
            let event = try #require(tracker.celebration)
            #expect(event.kind == .daily)
            let done = try #require(tracker.challenge?.progress(asOf: tracker.now))
            let model = try #require(DayDoneModel(done))
            #expect(model.streakLine == "12-day streak")
            #expect(model.nextLine == "2 more days to your 14-day badge")
            #expect(model.endingIndex == done.dayEnding)
            tracker.toggle(.bibleReading)
            tracker.reload()
            tracker.toggle(.bibleReading)
            #expect(tracker.celebration == event)
            let count = tracker.history.count
            let replay = try #require(tracker.challenge?.progress(asOf: tracker.now))
            #expect(DayDoneModel(replay) == model)
            #expect(tracker.history.count == count)
        }
    }

    @Test func aTickAndEachPourGiveFeedbackOnlyWhenSaved() throws {
        try withPhone(.todayEmpty) { tracker, _ in
            let feel = TodayFeel()
            feel.perform(on: tracker) { tracker.addCustomWater("bad") }
            #expect(feel.pulse == nil)
            feel.perform(on: tracker) { tracker.addWater() }
            let first = feel.pulse
            #expect(first?.kind == .pour)
            feel.perform(on: tracker) { tracker.addWater() }
            #expect(feel.pulse != first)
            feel.perform(on: tracker) { tracker.undoWater() }
            #expect(feel.pulse?.kind == .undo)
            feel.perform(on: tracker, row: 2) { tracker.toggle(.walk) }
            #expect(feel.pulse?.kind == .tick)
            #expect(feel.cue?.move == .bounce)
            #expect(feel.lookingAtRow == 2)
            feel.perform(on: tracker, row: 2) { tracker.toggle(.walk) }
            #expect(feel.pulse?.kind == .untick)
        }
    }

    @Test func aMissedDietIsAnsweredAndOffersNoReplay() throws {
        try withPhone(.todayDone) { tracker, _ in
            tracker.setDiet(.missed)
            let progress = try #require(tracker.challenge?.progress(asOf: tracker.now))
            #expect(TodayWords.nextUp(progress).hasPrefix("Nothing left to tick today."))
            #expect(DayDoneModel(progress) == nil)
        }
    }

    @Test func anExtraGivesFeedbackWithoutChangingTheFive() throws {
        try withPhone(.todayStreak) { tracker, initial in
            let feel = TodayFeel()
            #expect(tracker.addExtra("Stretch") == nil)
            let id = try #require(tracker.summary?.extras.first?.id)
            feel.perform(on: tracker) { tracker.toggleExtra(id) }
            #expect(feel.pulse?.kind == .tick)
            #expect(tracker.celebration?.kind == .extras)
            #expect(tracker.challenge?.progress(asOf: tracker.now) == initial)
            feel.perform(on: tracker) { tracker.toggleExtra(id) }
            #expect(feel.pulse?.kind == .untick)
        }
    }

    @Test func earnedBadgeLeadsAndTheLastDayHonoursTheFullRun() throws {
        for (scene, badge) in [(PhoneFixtures.Screen.todayBadge, 14), (.todayDay75, 75)] {
            try withPhone(scene) { tracker, initial in
                #expect(TodayWords.spokenWeek(initial).hasSuffix("Your \(badge)-day badge can be earned on day \(badge)."))
                tracker.toggle(.bibleReading)
                let progress = try #require(tracker.challenge?.progress(asOf: tracker.now))
                #expect(TodayWords.spokenWeek(progress).contains("\(badge)-day badge earned on day \(badge)."))
                let model = try #require(DayDoneModel(progress))
                #expect(model.earnedLine == "Your \(badge)-day badge")
                if badge == 75 {
                    #expect(model.isLastDay)
                    #expect(model.lastDayLine == "All 75 days, finished in a row.")
                    #expect(model.nextBadge == nil)
                    #expect(tracker.celebration?.kind == .milestone)
                } else {
                    #expect(model.nextBadge == 21)
                    #expect(model.nextLine == "7 more days to your 21-day badge")
                }
            }
        }
    }

    @Test func eightDistinctEndingsEachThrowFiveDropsOverTheRim() throws {
        let endings = DayDoneModel.endings
        #expect(Set(endings.map(\.line)).count == 8)
        let jug = CGRect(x: 32, y: 220, width: 300, height: 330)
        for ending in endings {
            let drops = DayDoneConfetti.drops(ending.drops, jug: jug, target: CGPoint(x: 90, y: 590))
            #expect(drops.count == 5)
            #expect(drops.allSatisfy { $0.apex.y < jug.minY && $0.landing.y == 590 })
        }
    }
}
