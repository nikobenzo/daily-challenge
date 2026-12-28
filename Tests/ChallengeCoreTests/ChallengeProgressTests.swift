import Foundation
import Testing
@testable import ChallengeCore

// The progress rules (docs/progress-rules.md), each pinned with numbers worked out by
// hand. test-vectors/progress-rules.json repeats them for every client.

private typealias Progress = Challenge.Progress

/// A challenge and wall-clock times on its numbered days, so a fixture reads the same
/// in every zone: day 1 is the start date.
private struct Journey {
    let calendar: Calendar
    let start: DateComponents
    var challenge: Challenge

    init(_ zoneID: String = "Europe/Jersey", start: (Int, Int, Int) = (2026, 10, 8),
         owner: UUID = UUID(uuidString: "6F1C2A43-0B55-4B5E-9F3D-2C1A7E9B4D10")!) {
        calendar = Challenge.calendar(for: zone(zoneID))
        self.start = DateComponents(year: start.0, month: start.1, day: start.2)
        challenge = Challenge(ownerID: owner, startDate: calendar.date(from: self.start)!, timeZone: zone(zoneID))
    }

    /// A wall-clock time on challenge day `day`.
    func at(_ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        var parts = start
        parts.day = start.day! + day - 1
        parts.hour = hour
        parts.minute = minute
        return calendar.date(from: parts)!
    }

    /// The start of challenge day `day`.
    func startOf(_ day: Int) -> Date { calendar.startOfDay(for: at(day)) }

    func progress(_ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Progress {
        challenge.progress(asOf: at(day, hour, minute))
    }

    /// Records on `day`, at noon of that day unless a later day is given.
    mutating func record(_ action: Challenge.Action, on day: Int, at now: Int? = nil) throws {
        try challenge.record(action, on: at(day), at: at(now ?? day))
    }

    /// Meets all five on each day, each recorded at noon of its own day.
    mutating func complete(_ days: ClosedRange<Int>) throws {
        for day in days { try ChallengeCoreTests.complete(&challenge, on: at(day), at: at(day)) }
    }
}

private let standard = Challenge.Targets.standard

@Test func aFreshChallengeOnDayOneHasEverythingStillToEarn() {
    let journey = Journey()
    let progress = journey.progress(1)
    #expect(progress.day == 1)
    #expect(progress.length == 75)
    #expect(!progress.isPastLength)
    #expect(progress.completeDays == 0)
    #expect(progress.currentStreak == 0)
    #expect(progress.bestStreak == 0)
    #expect(progress.today == .init(isComplete: false, requirementsMet: 0, drops: 0))
    #expect(progress.badges.isEmpty)
    #expect(progress.nextBadge == .init(milestone: 1, daysLeft: 1, day: 1, date: journey.startOf(1)))
    #expect(progress.comeback == .unavailable)
    #expect(progress.drops == 0)
    #expect(progress.level.number == 1)
    #expect(progress.level.dropsIntoLevel == 0)
    #expect(progress.level.dropsForLevel == 10)
    #expect(progress.level.dropsToNextLevel == 10)
    #expect(progress.stage == .spark)
    #expect(progress.week.map(\.number) == Array(1...7))
    #expect(progress.week.map(\.date) == (1...7).map(journey.startOf))
    #expect(progress.week.map(\.status) == [.inProgress] + Array(repeating: .future, count: 6))
    #expect(progress.week.map(\.isToday) == [true] + Array(repeating: false, count: 6))
    #expect(progress.week.map(\.carriesNextBadge) == [true] + Array(repeating: false, count: 6))
    #expect(progress.days.map(\.number) == Array(1...75))
    #expect(progress.days.prefix(7) == progress.week[...])
    #expect(progress.nextUp == .water(millilitresLeft: 4_000, glassesLeft: 9, target: standard.water))
    #expect(progress.afterMiss == nil)
    #expect(progress.dayEnding == journey.challenge.dayEnding(onDay: 1))
}

/// soft-3d/today.png and done.png: "Day 12 of 75", "11-day streak", "112 drops · Level 4",
/// days 8 to 14 with the rosette on 14, "3 days to your 14-day badge", "Next up: Water ·
/// 2 glasses to go"; then "12-day streak", "5 bonus drops", "2 more days".
@Test func dayTwelveWithAnElevenDayStreakMatchesTheMockUp() throws {
    var journey = Journey()
    try journey.complete(1...11)
    for _ in 0..<7 { try journey.record(.pour(450), on: 12) }
    try journey.record(.setHabit(.workout, completed: true), on: 12)
    try journey.record(.setDiet(.clean), on: 12)

    var progress = journey.progress(12)
    #expect(progress.day == 12)
    #expect(progress.completeDays == 11)
    #expect(progress.currentStreak == 11)
    #expect(progress.bestStreak == 11)
    #expect(progress.today == .init(isComplete: false, requirementsMet: 2, drops: 2))
    #expect(progress.badges == [1, 3, 7].map { .init(milestone: $0, day: $0, date: journey.startOf($0)) })
    #expect(progress.nextBadge == .init(milestone: 14, daysLeft: 3, day: 14, date: journey.startOf(14)))
    #expect(progress.comeback == .unavailable)
    #expect(progress.drops == 112)
    #expect(progress.level.number == 4)
    #expect(progress.level.dropsIntoLevel == 22)
    #expect(progress.level.dropsForLevel == 70)
    #expect(progress.stage == .habit)
    #expect(progress.stage.index == 2)
    #expect(progress.week.map(\.number) == Array(8...14))
    #expect(progress.week.map(\.status) == [.complete, .complete, .complete, .complete, .inProgress, .future, .future])
    #expect(progress.week.map(\.isToday) == [false, false, false, false, true, false, false])
    #expect(progress.week.map(\.carriesNextBadge) == [false, false, false, false, false, false, true])
    #expect(progress.week.map(\.requirementsMet) == [5, 5, 5, 5, 2, 0, 0])
    #expect(progress.week.allSatisfy { $0.earnedBadge == nil })
    #expect(progress.days[6].earnedBadge == 7)
    #expect(progress.nextUp == .water(millilitresLeft: 850, glassesLeft: 2, target: standard.water))
    #expect(progress.afterMiss == nil)

    // Two more glasses reach the goal; the next open requirement follows in slot order.
    try journey.record(.pour(450), on: 12)
    #expect(journey.progress(12).nextUp == .water(millilitresLeft: 400, glassesLeft: 1, target: standard.water))
    try journey.record(.pour(450), on: 12)
    progress = journey.progress(12)
    #expect(progress.drops == 113)
    #expect(progress.nextUp == .slot(.walk, target: standard.walk))
    try journey.record(.setHabit(.walk, completed: true), on: 12)
    progress = journey.progress(12)
    #expect(progress.drops == 114)
    #expect(progress.nextUp == .slot(.bibleReading, target: standard.bibleReading))

    // The fifth requirement closes the day: its own drop and five bonus drops.
    try journey.record(.setHabit(.bibleReading, completed: true), on: 12)
    progress = journey.progress(12)
    #expect(progress.today == .init(isComplete: true, requirementsMet: 5, drops: 10))
    #expect(progress.drops == 120)
    #expect(progress.level.number == 4)
    #expect(progress.completeDays == 12)
    #expect(progress.currentStreak == 12)
    #expect(progress.nextBadge == .init(milestone: 14, daysLeft: 2, day: 14, date: journey.startOf(14)))
    #expect(progress.nextUp == .nothingLeft)
    #expect(progress.week[4].status == .complete)
    #expect(progress.week[4].isToday)
    #expect(progress.week.map(\.carriesNextBadge) == [false, false, false, false, false, false, true])
}

/// The proposal's slider on day 23: "3 of 5 · Grit", "30-day badge in 7 days",
/// "Level 5 · 230 drops", "23 finished days, 5 badges, level 5".
@Test func dayTwentyThreeMatchesTheProposal() throws {
    var journey = Journey()
    try journey.complete(1...22)
    var progress = journey.progress(23)
    #expect(progress.day == 23)
    #expect(progress.stage == .grit)
    #expect(progress.stage.index == 3)
    #expect(progress.stage.days == 22...45)
    #expect(progress.drops == 220)
    #expect(progress.level.number == 5)
    #expect(progress.badges.map(\.milestone) == [1, 3, 7, 14, 21])
    #expect(progress.badges.map(\.day) == [1, 3, 7, 14, 21])
    #expect(progress.nextBadge == .init(milestone: 30, daysLeft: 8, day: 30, date: journey.startOf(30)))
    #expect(progress.week.map(\.number) == Array(22...28))

    try journey.complete(23...23)
    progress = journey.progress(23)
    #expect(progress.completeDays == 23)
    #expect(progress.currentStreak == 23)
    #expect(progress.drops == 230)
    #expect(progress.level.number == 5)
    #expect(progress.level.dropsIntoLevel == 70)
    #expect(progress.level.dropsForLevel == 90)
    #expect(progress.badges.count == 5)
    #expect(progress.nextBadge == .init(milestone: 30, daysLeft: 7, day: 30, date: journey.startOf(30)))
}

/// "Day 23 slipped. Round 2 starts today." with 22 finished days, level 5, 5 badges and
/// a best streak of 22 kept; then three complete days in a row earn the Comeback badge.
@Test func aMissedDayRestartsTheStreakAndKeepsEverythingElse() throws {
    var journey = Journey()
    try journey.complete(1...22)
    try journey.record(.pour(4_000), on: 23)
    try journey.record(.setHabit(.workout, completed: true), on: 23)

    var progress = journey.progress(24)
    let slip = Progress.AfterMiss(
        slippedDay: 23, slippedDate: journey.startOf(23), missedDays: 1, streakLost: 22, round: 2,
        kept: .init(completeDays: 22, drops: 222, level: 5, badges: 5, bestStreak: 22))
    #expect(progress.afterMiss == slip)
    #expect(progress.day == 24)
    #expect(progress.completeDays == 22)
    #expect(progress.currentStreak == 0)
    #expect(progress.bestStreak == 22)
    #expect(progress.badges.map(\.milestone) == [1, 3, 7, 14, 21])
    #expect(progress.nextBadge == .init(milestone: 30, daysLeft: 30, day: 53, date: journey.startOf(53)))
    #expect(progress.comeback == .open(daysLeft: 3))
    #expect(progress.drops == 222)
    #expect(progress.level.number == 5)
    #expect(progress.week.map(\.number) == Array(22...28))
    #expect(progress.week.map(\.status) == [.complete, .missed, .inProgress, .future, .future, .future, .future])
    #expect(progress.week[1].requirementsMet == 2)

    // Finishing today starts the new streak; what was kept is as it stood at the miss.
    try journey.complete(24...24)
    progress = journey.progress(24)
    #expect(progress.afterMiss == slip)
    #expect(progress.currentStreak == 1)
    #expect(progress.drops == 232)
    #expect(progress.comeback == .open(daysLeft: 2))
    #expect(progress.nextBadge == .init(milestone: 30, daysLeft: 29, day: 53, date: journey.startOf(53)))

    progress = journey.progress(25)
    #expect(progress.afterMiss == nil)
    #expect(progress.comeback == .open(daysLeft: 2))
    #expect(progress.nextBadge == .init(milestone: 30, daysLeft: 29, day: 53, date: journey.startOf(53)))

    // The new run passes 1 and 3 again: those badges are already held, and none is added.
    try journey.complete(25...26)
    progress = journey.progress(26)
    #expect(progress.comeback == .earned(day: 26, date: journey.startOf(26)))
    #expect(progress.badges.map(\.milestone) == [1, 3, 7, 14, 21])
    #expect(progress.badges.map(\.day) == [1, 3, 7, 14, 21])
    #expect(progress.currentStreak == 3)
    #expect(progress.bestStreak == 22)

    // Two missed days in a row are one slip, and the next round is the third.
    progress = journey.progress(29)
    #expect(progress.afterMiss == .init(
        slippedDay: 28, slippedDate: journey.startOf(28), missedDays: 2, streakLost: 3, round: 3,
        kept: .init(completeDays: 25, drops: 252, level: 6, badges: 6, bestStreak: 22)))
    #expect(progress.comeback == .earned(day: 26, date: journey.startOf(26)))
    #expect(progress.badges.count == 5)
    #expect(progress.drops == 252)
}

@Test func aCorrectionReDerivesEverything() throws {
    // Filling in the missed day joins the two runs again.
    var journey = Journey()
    try journey.complete(1...22)
    try journey.record(.pour(4_000), on: 23)
    #expect(journey.progress(24).afterMiss?.slippedDay == 23)
    for habit in Challenge.Habit.allCases { try journey.record(.setHabit(habit, completed: true), on: 23, at: 24) }
    try journey.record(.setDiet(.clean), on: 23, at: 24)
    var progress = journey.progress(24)
    #expect(progress.afterMiss == nil)
    #expect(progress.comeback == .unavailable)
    #expect(progress.currentStreak == 23)
    #expect(progress.bestStreak == 23)
    #expect(progress.drops == 230)
    #expect(progress.nextBadge == .init(milestone: 30, daysLeft: 7, day: 30, date: journey.startOf(30)))

    // Unticking a past day takes back its drops and the badges its run had reached.
    journey = Journey()
    try journey.complete(1...7)
    #expect(journey.progress(8).badges.map(\.milestone) == [1, 3, 7])
    #expect(journey.progress(8).drops == 70)
    try journey.record(.setHabit(.walk, completed: false), on: 4, at: 8)
    progress = journey.progress(8)
    #expect(progress.badges.map(\.milestone) == [1, 3])
    #expect(progress.completeDays == 6)
    #expect(progress.bestStreak == 3)
    #expect(progress.currentStreak == 3)
    #expect(progress.drops == 64)
    #expect(progress.comeback == .earned(day: 7, date: journey.startOf(7)))
    #expect(progress.nextBadge == .init(milestone: 7, daysLeft: 4, day: 11, date: journey.startOf(11)))
}

@Test func nextUpUsesTheDaysOwnTargets() throws {
    var journey = Journey()
    let water = Challenge.WaterTarget(goal: 3_000, glass: 250)
    let yoga = Challenge.Target(name: "Yoga", amount: 30, unit: .minutes, icon: "yoga")
    try journey.record(.setWater(goal: 3_000, pour: 250), on: 1)
    try journey.record(.setTarget(.walk, name: "Yoga", amount: 30, unit: .minutes, icon: "yoga"), on: 1)
    try journey.record(.pour(2_400), on: 1)
    #expect(journey.progress(1).nextUp == .water(millilitresLeft: 600, glassesLeft: 3, target: water))
    try journey.record(.pour(250), on: 1)
    try journey.record(.pour(250), on: 1)
    #expect(journey.progress(1).nextUp == .water(millilitresLeft: 100, glassesLeft: 1, target: water))
    try journey.record(.pour(250), on: 1)
    #expect(journey.progress(1).nextUp == .slot(.workout, target: standard.workout))
    try journey.record(.setHabit(.workout, completed: true), on: 1)
    #expect(journey.progress(1).nextUp == .slot(.walk, target: yoga))
    try journey.record(.setHabit(.walk, completed: true), on: 1)
    #expect(journey.progress(1).nextUp == .slot(.diet, target: standard.diet))
    try journey.record(.setDiet(.clean), on: 1)
    #expect(journey.progress(1).nextUp == .slot(.bibleReading, target: standard.bibleReading))
    try journey.record(.setHabit(.bibleReading, completed: true), on: 1)
    var progress = journey.progress(1)
    #expect(progress.nextUp == .nothingLeft)
    #expect(progress.today == .init(isComplete: true, requirementsMet: 5, drops: 10))

    // A raised goal applies from its own day: day 1 stays complete at 3,150 ml.
    try journey.record(.setWater(goal: 4_000, pour: 500), on: 2)
    try journey.record(.pour(3_000), on: 2)
    progress = journey.progress(2)
    #expect(progress.completeDays == 1)
    #expect(progress.currentStreak == 1)
    #expect(progress.drops == 10)
    #expect(progress.nextUp == .water(millilitresLeft: 1_000, glassesLeft: 2, target: .init(goal: 4_000, glass: 500)))
}

@Test func aDietMarkedMissedIsNotOpenAndEarnsNoDrop() throws {
    var journey = Journey()
    try journey.record(.pour(4_000), on: 1)
    try journey.record(.setHabit(.workout, completed: true), on: 1)
    try journey.record(.setDiet(.missed), on: 1)
    #expect(journey.progress(1).nextUp == .slot(.walk, target: standard.walk))
    try journey.record(.setHabit(.walk, completed: true), on: 1)
    try journey.record(.setHabit(.bibleReading, completed: true), on: 1)
    var progress = journey.progress(1)
    #expect(progress.nextUp == .nothingLeft)
    #expect(progress.today == .init(isComplete: false, requirementsMet: 4, drops: 4))
    // Answered again, it counts.
    try journey.record(.setDiet(.clean), on: 1)
    progress = journey.progress(1)
    #expect(progress.today == .init(isComplete: true, requirementsMet: 5, drops: 10))
}

@Test func extrasNeverEarnDropsOrHoldADayOpen() throws {
    var journey = Journey()
    let stretch = UUID(), journal = UUID()
    try journey.record(.defineExtra(id: stretch, title: "Stretch"), on: 1)
    try journey.record(.defineExtra(id: journal, title: "Journal"), on: 1)
    try journey.record(.scheduleExtra(id: journal, every: 1), on: 1)
    try journey.record(.setExtra(id: stretch, completed: true), on: 1)
    var progress = journey.progress(1)
    #expect(progress.drops == 0)
    #expect(progress.today == .init(isComplete: false, requirementsMet: 0, drops: 0))
    #expect(progress.nextUp == .water(millilitresLeft: 4_000, glassesLeft: 9, target: standard.water))

    // All five met with an extra still open: the day is complete and nothing is left.
    try journey.complete(1...1)
    progress = journey.progress(1)
    #expect(journey.challenge.summary(on: journey.at(1), asOf: journey.at(1)).extrasDone == 1)
    #expect(journey.challenge.summary(on: journey.at(1), asOf: journey.at(1)).extrasTotal == 2)
    #expect(progress.today == .init(isComplete: true, requirementsMet: 5, drops: 10))
    #expect(progress.nextUp == .nothingLeft)
    #expect(progress.badges.map(\.milestone) == [1])

    // A day with only its extras ticked is a missed day worth no drops.
    try journey.record(.setExtra(id: journal, completed: true), on: 2)
    progress = journey.progress(3)
    #expect(progress.drops == 10)
    #expect(progress.completeDays == 1)
    #expect(progress.afterMiss?.slippedDay == 2)
    #expect(progress.week.map(\.requirementsMet) == [5, 0, 0, 0, 0, 0, 0])
}

@Test func anEmptyHistoryStaysSound() {
    let journey = Journey()
    let progress = journey.progress(5)
    #expect(progress.day == 5)
    #expect(progress.completeDays == 0)
    #expect(progress.currentStreak == 0)
    #expect(progress.bestStreak == 0)
    #expect(progress.badges.isEmpty)
    #expect(progress.nextBadge == .init(milestone: 1, daysLeft: 1, day: 5, date: journey.startOf(5)))
    #expect(progress.comeback == .open(daysLeft: 3))
    #expect(progress.drops == 0)
    #expect(progress.level.number == 1)
    #expect(progress.week.map(\.status) == [.missed, .missed, .missed, .missed, .inProgress, .future, .future])
    #expect(progress.afterMiss == .init(
        slippedDay: 4, slippedDate: journey.startOf(4), missedDays: 4, streakLost: 0, round: 1,
        kept: .init(completeDays: 0, drops: 0, level: 1, badges: 0, bestStreak: 0)))
    #expect(progress.nextUp == .water(millilitresLeft: 4_000, glassesLeft: 9, target: standard.water))
}

@Test func beforeTheStartDateNothingHasBegun() {
    let journey = Journey()
    let progress = journey.progress(0, 23, 59)
    #expect(progress.day == 0)
    #expect(progress.completeDays == 0)
    #expect(progress.today == .init(isComplete: false, requirementsMet: 0, drops: 0))
    #expect(progress.stage == .spark)
    #expect(progress.week.map(\.number) == Array(1...7))
    #expect(progress.week.allSatisfy { $0.status == .future && !$0.isToday })
    #expect(progress.nextBadge == .init(milestone: 1, daysLeft: 1, day: 1, date: journey.startOf(1)))
    #expect(progress.week.map(\.carriesNextBadge) == [true] + Array(repeating: false, count: 6))
    #expect(progress.nextUp == .nothingLeft)
    #expect(progress.afterMiss == nil)
    #expect(progress.comeback == .unavailable)
    #expect(journey.progress(-30).day == 0)
}

/// The same three complete days under three start dates: the day numbers, the stage and
/// what the days before the first entry count as all follow the start date.
@Test func theStartDateDecidesTheDayNumbers() throws {
    func journey(startingOn day: Int) throws -> Journey {
        var journey = Journey(start: (2026, 10, day))
        let first = 11 - day + 1
        try journey.complete(first...first + 2)
        return journey
    }
    let onTheDay = try journey(startingOn: 11)
    var progress = onTheDay.progress(3)
    #expect(progress.day == 3)
    #expect(progress.badges.map(\.day) == [1, 3])
    #expect(progress.comeback == .unavailable)
    #expect(progress.afterMiss == nil)
    #expect(progress.week.map(\.status) == [.complete, .complete, .complete, .future, .future, .future, .future])

    // Started three days earlier: days 1 to 3 are missed, so the same run is a comeback.
    let earlier = try journey(startingOn: 8)
    #expect(earlier.challenge.allActivities.map(\.day) == onTheDay.challenge.allActivities.map(\.day))
    progress = earlier.progress(6)
    #expect(progress.day == 6)
    #expect(progress.completeDays == 3)
    #expect(progress.currentStreak == 3)
    #expect(progress.drops == 30)
    #expect(progress.badges.map(\.milestone) == [1, 3])
    #expect(progress.badges.map(\.day) == [4, 6])
    #expect(progress.comeback == .earned(day: 6, date: earlier.startOf(6)))
    #expect(progress.week.map(\.status) == [.missed, .missed, .missed, .complete, .complete, .complete, .future])
    #expect(earlier.progress(4, 6).afterMiss == .init(
        slippedDay: 3, slippedDate: earlier.startOf(3), missedDays: 3, streakLost: 0, round: 1,
        kept: .init(completeDays: 0, drops: 0, level: 1, badges: 0, bestStreak: 0)))

    // Started ten days earlier: today is day 13, in the second week and the second stage.
    let longBefore = try journey(startingOn: 1)
    progress = longBefore.progress(13)
    #expect(progress.day == 13)
    #expect(progress.stage == .habit)
    #expect(progress.week.map(\.number) == Array(8...14))
    #expect(progress.week.map(\.status) == [.missed, .missed, .missed, .complete, .complete, .complete, .future])
    #expect(progress.nextBadge == .init(milestone: 7, daysLeft: 4, day: 17, date: longBefore.startOf(17)))
}

/// Both changes in each zone: the day the clocks change is 23 or 25 hours long.
@Test(arguments: [
    ("Europe/Jersey", 2026, 3, 29, 82_800.0), ("Europe/Jersey", 2026, 10, 25, 90_000.0),
    ("America/New_York", 2026, 3, 8, 82_800.0), ("America/New_York", 2026, 11, 1, 90_000.0),
    ("Australia/Sydney", 2026, 10, 4, 82_800.0), ("Australia/Sydney", 2026, 4, 5, 90_000.0),
])
func progressCountsCalendarDaysAcrossADaylightSavingChange(_ fixture: (String, Int, Int, Int, Double)) throws {
    // Day 3 is the day the clocks change.
    var journey = Journey(fixture.0, start: (fixture.1, fixture.2, fixture.3 - 2))
    #expect(journey.progress(2, 23, 30).day == 2)
    #expect(journey.progress(3, 0, 30).day == 3)
    #expect(journey.progress(3, 23, 30).day == 3)
    #expect(journey.progress(4, 0, 30).day == 4)

    try journey.complete(1...4)
    let progress = journey.progress(4, 0, 30)
    #expect(progress.day == 4)
    #expect(progress.completeDays == 4)
    #expect(progress.currentStreak == 4)
    #expect(progress.drops == 40)
    #expect(progress.badges == [.init(milestone: 1, day: 1, date: journey.startOf(1)),
                                .init(milestone: 3, day: 3, date: journey.startOf(3))])
    #expect(progress.nextBadge == .init(milestone: 7, daysLeft: 3, day: 7, date: journey.startOf(7)))
    // Every date on the strip is that day's own midnight, however long the day before was.
    let dates = progress.week.map(\.date)
    #expect(dates == (1...7).map { journey.at($0, 0) })
    #expect(zip(dates, dates.dropFirst()).map { $1.timeIntervalSince($0) }
        == [86_400, 86_400, fixture.4, 86_400, 86_400, 86_400])
    #expect(journey.challenge.summary(on: dates[2], asOf: journey.at(4)).interval.duration == fixture.4)
}

/// In Santiago the clocks go forward at midnight, so 6 September 2026 starts at 01:00.
@Test func dayNumbersAndDatesHoldWhereADayHasNoMidnight() throws {
    var journey = Journey("America/Santiago", start: (2026, 9, 3))
    try journey.complete(1...6)
    let progress = journey.progress(6)
    #expect(progress.day == 6)
    #expect(progress.completeDays == 6)
    #expect(progress.drops == 60)
    #expect(progress.badges.map(\.day) == [1, 3])
    #expect(progress.week.map(\.status) == [.complete, .complete, .complete, .complete, .complete, .complete, .future])
    #expect(progress.week.map(\.date) == [
        "2026-09-03T04:00:00Z", "2026-09-04T04:00:00Z", "2026-09-05T04:00:00Z", "2026-09-06T04:00:00Z",
        "2026-09-07T03:00:00Z", "2026-09-08T03:00:00Z", "2026-09-09T03:00:00Z",
    ].map(instant))
    #expect(journey.progress(4, 1, 30).day == 4)
    #expect(journey.progress(3, 23, 30).day == 3)
}

@Test func daySeventyFiveEarnsTheLastBadgeAndTrackingContinues() throws {
    var journey = Journey()
    try journey.complete(1...74)
    var progress = journey.progress(75)
    #expect(progress.day == 75)
    #expect(!progress.isPastLength)
    #expect(progress.stage == .summit)
    #expect(progress.drops == 740)
    #expect(progress.badges.map(\.milestone) == [1, 3, 7, 14, 21, 30, 45, 60])
    #expect(progress.nextBadge == .init(milestone: 75, daysLeft: 1, day: 75, date: journey.startOf(75)))
    #expect(progress.week.map(\.number) == Array(69...75))
    #expect(progress.week.map(\.carriesNextBadge) == Array(repeating: false, count: 6) + [true])
    #expect(progress.week[6].isToday)

    try journey.complete(75...75)
    progress = journey.progress(75)
    #expect(progress.completeDays == 75)
    #expect(progress.currentStreak == 75)
    #expect(progress.badges.map(\.milestone) == Progress.milestones)
    #expect(progress.badges.map(\.day) == Progress.milestones)
    #expect(progress.nextBadge == nil)
    #expect(progress.drops == 750)
    #expect(progress.level.number == 9)
    #expect(progress.level.dropsIntoLevel == 110)
    #expect(progress.level.dropsForLevel == 170)
    #expect(progress.week[6].status == .complete)
    #expect(progress.week[6].earnedBadge == 75)
    #expect(progress.week.allSatisfy { !$0.carriesNextBadge })
    #expect(progress.days.count == 75)
    #expect(journey.challenge.streaks(asOf: journey.at(75)).milestones == [journey.startOf(75)])

    // Day 76: the numbers go on, the stage stays Summit and the strip starts a new week.
    progress = journey.progress(76)
    #expect(progress.day == 76)
    #expect(progress.length == 75)
    #expect(progress.isPastLength)
    #expect(progress.stage == .summit)
    #expect(progress.currentStreak == 75)
    #expect(progress.week.map(\.number) == Array(76...82))
    #expect(progress.week.map(\.status) == [.inProgress] + Array(repeating: .future, count: 6))
    #expect(progress.week.map(\.date) == (76...82).map(journey.startOf))
    #expect(progress.days.map(\.number) == Array(1...76))
    #expect(progress.nextBadge == nil)
    #expect(progress.afterMiss == nil)
    #expect(progress.nextUp == .water(millilitresLeft: 4_000, glassesLeft: 9, target: standard.water))
    #expect((0..<Progress.dayEndings).contains(progress.dayEnding))

    // A missed day 76 restarts the streak and takes nothing else.
    progress = journey.progress(77)
    #expect(progress.afterMiss == .init(
        slippedDay: 76, slippedDate: journey.startOf(76), missedDays: 1, streakLost: 75, round: 2,
        kept: .init(completeDays: 75, drops: 750, level: 9, badges: 9, bestStreak: 75)))
    #expect(progress.currentStreak == 0)
    #expect(progress.bestStreak == 75)
    #expect(progress.badges.count == 9)
    #expect(progress.comeback == .open(daysLeft: 3))

    try journey.complete(77...79)
    progress = journey.progress(82)
    #expect(progress.comeback == .earned(day: 79, date: journey.startOf(79)))
    #expect(progress.drops == 780)
    #expect(progress.week.map(\.number) == Array(76...82))
    #expect(progress.week.map(\.status) == [.missed, .complete, .complete, .complete, .missed, .missed, .inProgress])
    #expect(journey.progress(83).week.map(\.number) == Array(83...89))
    #expect(journey.progress(83).days.count == 83)
}

@Test func theStripShowsTheChallengeWeekAndTheLastSevenDays() {
    let starts = [0: 1, 1: 1, 7: 1, 8: 8, 12: 8, 14: 8, 15: 15, 63: 57, 64: 64, 70: 64, 71: 69, 73: 69, 75: 69,
                  76: 76, 82: 76, 83: 83, 89: 83, 90: 90, 150: 146]
    for (day, start) in starts { #expect(Challenge.weekStart(forDay: day) == start, "day \(day)") }
    for day in 1...400 {
        let start = Challenge.weekStart(forDay: day)
        #expect((start..<start + 7).contains(day), "day \(day)")
        #expect(day > 75 || start + 6 <= 75, "day \(day)")
    }
}

@Test func theFiveStagesCoverTheSeventyFiveDays() {
    typealias Stage = Progress.Stage
    #expect(Stage.allCases.map(\.rawValue) == ["spark", "habit", "grit", "stride", "summit"])
    #expect(Stage.allCases.map(\.index) == [1, 2, 3, 4, 5])
    #expect(Stage.allCases.map(\.days) == [1...7, 8...21, 22...45, 46...60, 61...75])
    let stages: [Int: Stage] = [0: .spark, 1: .spark, 7: .spark, 8: .habit, 12: .habit, 21: .habit, 22: .grit, 23: .grit,
                                45: .grit, 46: .stride, 60: .stride, 61: .summit, 75: .summit, 76: .summit, 400: .summit]
    for (day, stage) in stages { #expect(Stage(day: day) == stage, "day \(day)") }
    for day in 1...75 { #expect(Stage(day: day).days.contains(day)) }
}

@Test func levelsBeginAtTenTimesASquare() {
    // drops: (level, drops into the level, drops the level takes)
    let levels = [0: (1, 0, 10), 9: (1, 9, 10), 10: (2, 0, 30), 39: (2, 29, 30), 40: (3, 0, 50), 89: (3, 49, 50),
                  90: (4, 0, 70), 112: (4, 22, 70), 120: (4, 30, 70), 159: (4, 69, 70), 160: (5, 0, 90),
                  220: (5, 60, 90), 230: (5, 70, 90), 249: (5, 89, 90), 250: (6, 0, 110), 750: (9, 110, 170),
                  1_000: (11, 0, 210), 999: (10, 189, 190), 3_650: (20, 40, 390)]
    for (drops, want) in levels {
        let level = Progress.Level(drops: drops)
        #expect(level.number == want.0, "\(drops) drops")
        #expect(level.dropsIntoLevel == want.1, "\(drops) drops")
        #expect(level.dropsForLevel == want.2, "\(drops) drops")
        #expect(level.dropsToNextLevel == want.2 - want.1, "\(drops) drops")
    }
    var previous = 1
    for drops in 0...5_000 {
        let level = Progress.Level(drops: drops)
        #expect(level.number == previous || level.number == previous + 1)
        #expect(10 * (level.number - 1) * (level.number - 1) + level.dropsIntoLevel == drops)
        #expect((0..<level.dropsForLevel).contains(level.dropsIntoLevel))
        previous = level.number
    }
}

@Test func aDayAlwaysGetsTheSameEndingAndNeverItsNeighbours() throws {
    var journey = Journey()
    let endings = (1...240).map(journey.challenge.dayEnding)
    #expect(endings.allSatisfy((0..<Progress.dayEndings).contains))
    #expect(zip(endings, endings.dropFirst()).allSatisfy { $0 != $1 })
    // Every block of eight days uses all eight endings, and the blocks are not one rotation.
    let blocks = stride(from: 0, to: 240, by: 8).map { Array(endings[$0..<$0 + 8]) }
    #expect(blocks.allSatisfy { Set($0).count == 8 })
    #expect(Set(blocks).count > 20)
    // Pinned for this owner and start date: the Android port must give the same.
    #expect(Array(endings.prefix(24)) == pinnedEndings)

    // The history never changes an ending; the owner and the start date do.
    try journey.complete(1...9)
    #expect((1...240).map(journey.challenge.dayEnding) == endings)
    #expect(journey.progress(9).dayEnding == endings[8])
    #expect(journey.progress(10).dayEnding == endings[9])
    #expect(journey.challenge.dayEnding(onDay: 0) == endings[0])
    let other = Journey(owner: UUID(uuidString: "0A0B0C0D-0E0F-4000-8000-000000000001")!)
    let later = Journey(start: (2026, 10, 9))
    #expect((1...240).map(other.challenge.dayEnding) != endings)
    #expect((1...240).map(later.challenge.dayEnding) != endings)
    // The zone only moves the start date's midnight, not its calendar date.
    #expect((1...240).map(Journey("Australia/Sydney").challenge.dayEnding) == endings)
}

private let pinnedEndings = [4, 1, 6, 0, 2, 3, 5, 7, 4, 5, 3, 1, 6, 7, 0, 2, 6, 3, 0, 7, 1, 2, 4, 5]

/// A small deterministic generator for the property test below.
private struct Sequence64 {
    var state: UInt64
    mutating func next(below limit: Int) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((state >> 33) % UInt64(limit))
    }
}

/// Random histories, checked day by day against the existing rules they are built on.
@Test(arguments: [1, 2, 3, 4])
func progressAgreesWithTheStreakAndCompleteDayRules(_ seed: UInt64) throws {
    var random = Sequence64(state: seed)
    var journey = Journey()
    var completeDays = 0, drops = 0
    for day in 1...60 {
        // Mostly complete days, some partly met and some with nothing at all.
        let kind = random.next(below: 10)
        var met = 0
        if kind < 7 {
            try journey.complete(day...day)
            met = 5
        } else if kind < 9 {
            if random.next(below: 2) == 0 { try journey.record(.pour(4_000), on: day); met += 1 }
            for habit in Challenge.Habit.allCases where random.next(below: 2) == 0 {
                try journey.record(.setHabit(habit, completed: true), on: day)
                met += 1
            }
        }
        completeDays += met == 5 ? 1 : 0
        drops += met + (met == 5 ? 5 : 0)

        let progress = journey.progress(day, 23)
        let streaks = journey.challenge.streaks(asOf: journey.at(day, 23))
        #expect(progress.day == day)
        #expect(progress.currentStreak == streaks.current)
        #expect(progress.bestStreak == streaks.best)
        #expect(progress.completeDays == completeDays)
        #expect(progress.drops == drops)
        #expect(progress.today.requirementsMet == met)
        // A badge for every milestone the best streak has reached, each on a day of the map.
        #expect(progress.badges.map(\.milestone) == Progress.milestones.filter { $0 <= streaks.best })
        for badge in progress.badges {
            #expect(progress.days[badge.day - 1].earnedBadge == badge.milestone)
            #expect(progress.days[badge.day - 1].date == badge.date)
        }
        #expect(progress.days.filter { $0.earnedBadge != nil }.count == progress.badges.count)
        #expect(progress.days.filter { $0.status == .complete }.count == completeDays)
        #expect(progress.week.count == 7)
        #expect(progress.week.filter(\.isToday).map(\.number) == [day])
        if let next = progress.nextBadge {
            #expect(next.daysLeft == next.milestone - streaks.current)
            #expect(next.day >= day)
        }
        // Looking again tomorrow, before anything is logged, takes no drops away.
        let tomorrow = journey.progress(day + 1, 6)
        #expect(tomorrow.drops == drops)
        #expect(tomorrow.badges == progress.badges)
        #expect((tomorrow.afterMiss != nil) == (met != 5))
    }
}
