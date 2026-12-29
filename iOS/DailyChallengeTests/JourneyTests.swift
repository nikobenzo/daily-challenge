import ChallengeCore
import ChallengeSyncKit
import Foundation
import SwiftUI
import Testing
@testable import Daily_Challenge

/// Exercise the view data against the same isolated records that a Debug launch uses.
@MainActor @Suite(.serialized) struct JourneyTests {
    private func check(_ screen: PhoneFixtures.Screen,
                       _ verify: (TrackerModel, JourneySnapshot) throws -> Void) throws {
        let suite = "journey-tests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        }
        let app = PhoneFixtures.make(screen, defaults: defaults, directory: directory)
        #expect(app.tab == .history)
        let snapshot = try #require(JourneySnapshotCache().snapshot(app.tracker))
        try verify(app.tracker, snapshot)
    }

    @Test func pathIsContinuousAndReversibleAtEachTextSize() throws {
        for columns in [5, 4, 3] {
            let path = JourneyMapLayout(days: 80, columns: columns)
            #expect(path.sections.map(\.days) == [1...7, 8...21, 22...45, 46...60, 61...75, 76...80])
            #expect(path.rows.flatMap(\.days) == Array(1...80))
            for (index, row) in path.rows.enumerated() {
                #expect(row.leftToRight == index.isMultiple(of: 2))
                for day in row.days {
                    let column = try #require(row.column(of: day, columns: columns))
                    #expect(row.day(inColumn: column, columns: columns) == day)
                }
            }
            let long = JourneyMapLayout(days: 365, columns: columns)
            #expect(long.rows.flatMap(\.days) == Array(1...75) + Array(296...365))
            #expect(long.row(of: 365) == long.rows.last)
        }
    }

    @Test func openingPositionKeepsWholeHeadingsAndTodayInView() {
        let metrics = JourneyMapMetrics.forTextSize(.large)
        let layout = JourneyMapLayout(days: 75, columns: metrics.columns)
        #expect(layout.openingAnchor(day: 1, height: 650, metrics: metrics) == "journey-map")
        #expect(layout.openingAnchor(day: 12, height: 650, metrics: metrics) == layout.sections[0].anchor)
        #expect(layout.openingAnchor(day: 40, height: 650, metrics: metrics) == layout.sections[2].anchor)
        let large = JourneyMapMetrics.forTextSize(.accessibility5)
        let narrow = JourneyMapLayout(days: 80, columns: large.columns)
        #expect(narrow.openingAnchor(day: 80, height: 310, metrics: large) == narrow.row(of: 80)?.anchor)
    }

    @Test func everyStageHasLegibleTicksAndBadgeNumbers() {
        for stage in Challenge.Progress.Stage.allCases {
            let tones = JourneyTone.tones(stage)
            #expect(Brand.contrast(tones.onStrong.light, tones.strong.light) >= 3)
            #expect(Brand.contrast(tones.onStrong.dark, tones.strong.dark) >= 3)
            #expect(Brand.contrast(tones.onShape.light, tones.shape.light) >= 4.5)
            #expect(Brand.contrast(tones.onShape.dark, tones.shape.dark) >= 4.5)
        }
    }

    @Test func firstDayAndEmptyHistory() throws {
        try check(.journeyDay1) { _, snapshot in
            let progress = snapshot.progress
            #expect(progress.day == 1)
            // 900 of 4,000 ml is nearer two eighths than one: the still Today shows for it.
            #expect(snapshot.jug == "JugFill2")
            #expect(progress.comeback == .unavailable)
            #expect(JourneyBadgePlan(progress).marks[1] == .next(1, daysLeft: 1))
            #expect(snapshot.week.waterMillilitres == 900)
            #expect(snapshot.week.totals.map(\.amount) == [45, 0, 0])
        }
        try check(.journeyEmpty) { _, snapshot in
            let progress = snapshot.progress
            #expect(progress.day == 4)
            #expect(snapshot.jug == "JugFill0")
            #expect(progress.drops == 0)
            #expect(snapshot.week.finished == 0)
            #expect(snapshot.week.totals.allSatisfy { $0.amount == 0 })
            #expect(JourneyWords.stepLabel(progress.days[0], mark: nil) == "Day 1, missed")
            #expect(JourneyBadgePlan(progress).marks[4] == .next(1, daysLeft: 1))
        }
    }

    @Test func designExampleAndSpokenLabels() throws {
        try check(.journeyDay12) { tracker, snapshot in
            let progress = snapshot.progress
            #expect(JourneyWords.stageLine(progress.stage) == "Stage 2 of 5 · Habit")
            #expect(JourneyWords.levelLine(progress) == "Level 4 · 112 drops")
            #expect(JourneyWords.dropsLeft(progress.level) == "48 drops to level 5")
            #expect(progress.currentStreak == 11 && progress.bestStreak == 11)
            #expect(snapshot.jug == "JugFill6")
            #expect(snapshot.week.days == 8...14)
            #expect(snapshot.week.finished == 4)
            #expect(snapshot.week.waterMillilitres == 19_150)
            #expect(snapshot.week.totals.map(\.amount) == [225, 180, 40])
            #expect(JourneyWords.stepLabel(progress.days[8], mark: nil) == "Day 9, finished")
            let marks = JourneyBadgePlan(progress).marks
            #expect(marks.keys.sorted() == Challenge.Progress.milestones)
            #expect(marks[7] == .earned(7))
            #expect(marks[14] == .next(14, daysLeft: 3))
            #expect(marks[21] == .later(21, daysLeft: 10))
            let next = JourneyBadgeFacts(.streak(14), progress: progress, dates: tracker.dates)
            #expect(next.spoken == "14-day badge, not yet earned, 3 days to go")
        }
    }

    @Test func correctionsRefreshTheMapAndRecapEvenOnAFixedClock() throws {
        try check(.journeyDay12) { tracker, snapshot in
            let cache = JourneySnapshotCache()
            let day = snapshot.progress.days[10].date
            tracker.selectHistoryDay(day)
            #expect(cache.snapshot(tracker)?.progress.currentStreak == 11)
            tracker.enableCorrections()
            tracker.undoWater()
            let changed = try #require(cache.snapshot(tracker))
            #expect(changed.progress.currentStreak == 0)
            #expect(changed.progress.days[10].status == .missed)
            #expect(changed.week.waterMillilitres == 15_150)
            #expect(changed.week.finished == 3)
            #expect(changed.progress.afterMiss != nil)
            tracker.addCustomWater("4000")
            #expect(cache.snapshot(tracker)?.progress == snapshot.progress)
        }
    }

    @Test func missKeepsEarningsAndMovesFutureBadges() throws {
        try check(.journeyAfterMiss) { tracker, snapshot in
            let progress = snapshot.progress
            let miss = try #require(progress.afterMiss)
            #expect(miss.kept.drops == 222)
            #expect(JourneyWords.afterMissKept(miss).contains("22 finished days"))
            #expect(JourneyWords.badgeCount(progress) == "5 of 10 badges")
            #expect(JourneyBadgePlan(progress).marks[53] == .next(30, daysLeft: 30))
            let comeback = JourneyBadgeFacts(.comeback, progress: progress, dates: tracker.dates)
            #expect(comeback.spoken == "Comeback badge, not yet earned, 3 days to go")
        }
        try check(.journeyDay40) { tracker, snapshot in
            let progress = snapshot.progress
            let marks = JourneyBadgePlan(progress).marks
            #expect(marks[21] == nil)
            #expect(marks[37] == .earned(21))
            #expect(marks[46] == .next(30, daysLeft: 7))
            let comeback = JourneyBadgeFacts(.comeback, progress: progress, dates: tracker.dates)
            #expect(comeback.spoken == "Comeback badge, earned on day 19, 18 September")
            #expect(JourneyWords.badgeCount(progress) == "6 of 10 badges")
        }
    }

    @Test func summitAndFollowingWeek() throws {
        try check(.journeyDay75) { _, snapshot in
            #expect(snapshot.jug == "JugHappy")
            #expect(snapshot.week.days == 69...75)
            #expect(snapshot.week.finished == 7)
            #expect(JourneyWords.badgeCount(snapshot.progress) == "All 9 badges")
            #expect(JourneyBadgePlan(snapshot.progress).marks[75] == .earned(75))
        }
        try check(.journeyAfter75) { _, snapshot in
            #expect(JourneyWords.dayLine(snapshot.progress) == "Day 80")
            #expect(snapshot.week.days == 76...82)
            #expect(snapshot.week.finished == 4)
            #expect(snapshot.week.waterMillilitres == 18_250)
            #expect(snapshot.progress.days.last?.isToday == true)
        }
    }

    @Test func weekUsesTheGoalsOfEachDayAndTheirOwnUnits() throws {
        try check(.journeyGoals) { tracker, snapshot in
            #expect(snapshot.week.waterMillilitres == 18_310)
            #expect(snapshot.week.totals.map(\.name) == ["Workout", "Walk", "Bible", "Gym", "Yoga", "Audiobook"])
            #expect(snapshot.week.totals.map(\.amount) == [180, 180, 40, 45, 30, 0])
            #expect(snapshot.week.totals.map(\.unit) == [.minutes, .minutes, .pages, .minutes, .minutes, .minutes])
            #expect(snapshot.jug == "JugFill6")
            tracker.selectHistoryDay(snapshot.progress.days[10].date)
            #expect(tracker.summary?.targets == .standard)
        }
    }
}

/// Journey's jug on today's step and the still Today's jug stands in for are one picture, by one
/// rule: empty only with no water at all, full only once the goal is reached.
@Test @MainActor func theJugOnTodaysStepIsTheStillTodayShows() throws {
    let now = PhoneFixtures.now
    for millilitres in [0, 1, 249, 450, 900, 1_999, 2_000, 3_750, 3_999, 4_000, 4_450] {
        var challenge = Challenge(ownerID: UUID(), startDate: now, timeZone: PhoneFixtures.zone)
        if millilitres > 0 { _ = try challenge.record(.pour(millilitres), on: now, at: now, id: UUID(), deviceID: "test") }
        let summary = challenge.summary(on: now, asOf: now)
        let goal = summary.targets.water.goal
        let name = JourneySnapshot.jug(summary, complete: false)
        #expect(name == JugCharacterView.Still.name(millilitres: millilitres, goal: goal), "\(millilitres) ml")
        #expect((name == "JugFill0") == (millilitres == 0), "\(millilitres) ml")
        #expect((name == "JugFill8") == (millilitres >= goal), "\(millilitres) ml")
        #expect(JourneySnapshot.jug(summary, complete: true) == "JugHappy")
    }
}
