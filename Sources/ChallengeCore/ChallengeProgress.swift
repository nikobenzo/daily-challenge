import Foundation

// Progress that survives a missed day: the challenge day and streaks, badges, drops and
// level, the stage, the week strip, what is next today, the note after a missed day and
// the day's ending. Everything is derived from the recorded history, so nothing new is
// stored or synced, and a correction re-derives all of it. The rules, each with a worked
// example, are in docs/progress-rules.md; test-vectors/progress-rules.json locks them
// for every client.

extension Challenge {
    /// What the Today screen and the Journey tab show, as of one moment. Numbers, enums
    /// and identifiers only: the screens choose the words.
    public struct Progress: Equatable, Sendable {
        /// The challenge's length in days. Tracking continues after it.
        public static let length = 75
        /// The streak lengths that each earn a badge, once.
        public static let milestones = [1, 3, 7, 14, 21, 30, 45, 60, 75]
        /// Complete days in a row, after a missed day, that earn the Comeback badge.
        public static let comebackRun = 3
        /// A drop for each daily requirement met on a day.
        public static let dropsPerRequirement = 1
        /// The extra drops of a complete day, so a complete day is worth ten.
        public static let completeDayBonus = 5
        /// How many day endings there are: `dayEnding` is 0 up to, not including, this.
        public static let dayEndings = 8

        /// One challenge day on the week strip or the journey map.
        public struct Day: Equatable, Sendable, Identifiable {
            /// The challenge day number: 1 on the start date, counting on after day 75.
            public let number: Int
            /// The start of that challenge day (its midnight in the challenge's timezone).
            public let date: Date
            /// `complete` (finished), `missed`, `inProgress` (today, still open) or
            /// `future` (to come). Today is `complete` once all five are met; see `isToday`.
            public let status: DayStatus
            public let isToday: Bool
            /// How many of the five daily requirements were met: 0 to 5.
            public let requirementsMet: Int
            /// The milestone of the streak badge earned on this day, or nil.
            public let earnedBadge: Int?
            /// The earliest day the next badge can be earned on (`NextBadge.day`).
            public let carriesNextBadge: Bool
            public var id: Int { number }
        }

        /// Today's own part of the numbers.
        public struct Today: Equatable, Sendable {
            /// All five daily requirements are met.
            public let isComplete: Bool
            /// How many of the five are met so far: 0 to 5.
            public let requirementsMet: Int
            /// The drops earned today: one for each requirement met, and the bonus once complete.
            public let drops: Int
        }

        /// A streak badge that has been earned. It is kept after a missed day.
        public struct Badge: Equatable, Sendable, Identifiable {
            /// 1, 3, 7, 14, 21, 30, 45, 60 or 75.
            public let milestone: Int
            /// The challenge day number it was earned on, and the start of that day.
            public let day: Int
            public let date: Date
            public var id: Int { milestone }
        }

        /// The smallest milestone not earned yet.
        public struct NextBadge: Equatable, Sendable {
            public let milestone: Int
            /// Complete days in a row still needed, counting today while it is open:
            /// the milestone less the current streak.
            public let daysLeft: Int
            /// The earliest challenge day it can be earned on, and the start of that day.
            public let day: Int
            public let date: Date
        }

        /// The Comeback badge: three complete days in a row directly after a missed day.
        public enum Comeback: Equatable, Sendable {
            /// No day has been missed, so there is nothing to come back from.
            case unavailable
            /// A day has been missed; this many complete days in a row are still needed (1 to 3).
            case open(daysLeft: Int)
            /// Earned on this challenge day, which starts at `date`. It is earned once.
            case earned(day: Int, date: Date)
        }

        /// The level a number of drops gives: level L runs from 10 × (L − 1)² drops up to,
        /// not including, 10 × L².
        public struct Level: Equatable, Sendable {
            /// 1 with no drops, rising without limit.
            public let number: Int
            /// Drops earned since this level began.
            public let dropsIntoLevel: Int
            /// Drops this level takes from its start to the next level.
            public let dropsForLevel: Int
            public var dropsToNextLevel: Int { dropsForLevel - dropsIntoLevel }

            public init(drops: Int) {
                let tens = max(0, drops) / 10
                var root = Int(Double(tens).squareRoot())
                while root * root > tens { root -= 1 }
                while (root + 1) * (root + 1) <= tens { root += 1 }
                number = root + 1
                dropsIntoLevel = max(0, drops) - 10 * root * root
                dropsForLevel = 10 * (2 * root + 1)
            }
        }

        /// The five stages of the 75 days. The raw value is the stage's identifier.
        public enum Stage: String, CaseIterable, Sendable {
            case spark, habit, grit, stride, summit

            /// 1 to 5.
            public var index: Int { Self.allCases.firstIndex(of: self)! + 1 }

            /// The challenge day numbers of the stage.
            public var days: ClosedRange<Int> {
                switch self {
                case .spark: 1...7
                case .habit: 8...21
                case .grit: 22...45
                case .stride: 46...60
                case .summit: 61...75
                }
            }

            /// The stage of a challenge day number. Every day after day 75 is still Summit.
            public init(day: Int) { self = Self.allCases.first { day <= $0.days.upperBound } ?? .summit }
        }

        /// The next open daily requirement today, in the order water, workout, walk, diet,
        /// reading, with the day's own target.
        public enum NextUp: Equatable, Sendable {
            /// Water is below the day's goal. `glassesLeft` is `millilitresLeft` in the
            /// day's glass size, rounded up.
            case water(millilitresLeft: Int, glassesLeft: Int, target: WaterTarget)
            /// The slot is not ticked (for diet: not answered yet).
            case slot(TargetSlot, target: Target)
            /// Nothing is open: the day is complete, or all that is unmet is a diet marked
            /// missed (then `today.isComplete` is false). Also before the start date.
            case nothingLeft
        }

        /// The day before today was missed. What the screen needs to say so kindly.
        public struct AfterMiss: Equatable, Sendable {
            /// What a missed day never takes away, as it stood when the missed day closed.
            public struct Kept: Equatable, Sendable {
                public let completeDays: Int
                public let drops: Int
                public let level: Int
                /// Streak badges, and the Comeback badge if it has been earned.
                public let badges: Int
                /// The best streak so far: the one to beat.
                public let bestStreak: Int
            }

            /// The challenge day number of the missed day before today, and its start.
            public let slippedDay: Int
            public let slippedDate: Date
            /// Missed days in a row ending with `slippedDay`: 1 or more.
            public let missedDays: Int
            /// The streak those missed days ended, or 0 when none had begun.
            public let streakLost: Int
            /// The streak attempt that starts today: 1 more than the streaks ended by a
            /// missed day so far.
            public let round: Int
            public let kept: Kept
        }

        /// Today's challenge day number: 1 on the start date, 76 and on after the 75 days,
        /// 0 before the start date.
        public let day: Int
        /// 75, for "Day 12 of 75".
        public var length: Int { Self.length }
        /// Day 76 or later: the 75 days are over and tracking continues.
        public var isPastLength: Bool { day > Self.length }
        /// Complete days in total, today included once it is complete.
        public let completeDays: Int
        /// `Challenge.streaks(asOf:)`, unchanged: a missed day restarts the streak.
        public let currentStreak: Int
        public let bestStreak: Int
        public let today: Today
        /// The streak badges earned so far, in the order they were earned.
        public let badges: [Badge]
        /// Nil once all nine are earned.
        public let nextBadge: NextBadge?
        public let comeback: Comeback
        /// Earned for every requirement met and every complete day; a missed day takes none away.
        public let drops: Int
        public let level: Level
        /// The stage of today's challenge day.
        public let stage: Stage
        /// The seven days of the strip, in order, today among them (see `Challenge.weekStart`).
        public let week: [Day]
        /// Every day of the journey map: days 1 to 75, and on to today after day 75.
        public let days: [Day]
        public let nextUp: NextUp
        /// Nil unless the challenge day before today was missed.
        public let afterMiss: AfterMiss?
        /// Which of the eight day endings today gets: 0 to 7 (see `Challenge.dayEnding`).
        public let dayEnding: Int
    }

    /// Everything `Progress` holds, as of `now`. The day is `now`'s calendar date in the
    /// challenge's timezone, as in `summary(on:asOf:)` and `streaks(asOf:)`, and both of
    /// those decide which days are complete and what the streak is.
    public func progress(asOf now: Date) -> Progress {
        let todayNumber = max(0, challengeDay(of: now))
        let streak = streaks(asOf: now)

        var walked: [(date: Date, status: DayStatus, met: Int, badge: Int?)] = []
        var badges: [Progress.Badge] = []
        var comeback: (day: Int, date: Date)?
        var afterMiss: Progress.AfterMiss?
        var todaySummary: DailySummary?
        var run = 0, best = 0, complete = 0, drops = 0
        var endedStreaks = 0, streakLost = 0, missedInARow = 0, missedADay = false
        for number in stride(from: 1, through: todayNumber, by: 1) {
            let date = date(ofDay: number)
            let summary = summary(on: date, asOf: now)
            if number == todayNumber {
                todaySummary = summary
                if missedInARow > 0, let slipped = walked.last {
                    afterMiss = Progress.AfterMiss(
                        slippedDay: number - 1, slippedDate: slipped.date, missedDays: missedInARow,
                        streakLost: streakLost, round: endedStreaks + 1,
                        kept: .init(completeDays: complete, drops: drops, level: Progress.Level(drops: drops).number,
                                    badges: badges.count + (comeback == nil ? 0 : 1), bestStreak: best))
                }
            }
            let met = Self.requirementsMet(summary)
            drops += met * Progress.dropsPerRequirement + (summary.isComplete ? Progress.completeDayBonus : 0)
            var badge: Int?
            if summary.isComplete {
                run += 1
                best = max(best, run)
                complete += 1
                missedInARow = 0
                if Progress.milestones.contains(run), !badges.contains(where: { $0.milestone == run }) {
                    badges.append(Progress.Badge(milestone: run, day: number, date: date))
                    badge = run
                }
                // A missed day restarts the run, so a run after one began directly after it.
                if run == Progress.comebackRun, missedADay, comeback == nil { comeback = (number, date) }
            } else if number < todayNumber {
                if run > 0 { endedStreaks += 1; streakLost = run }
                missedInARow += 1
                missedADay = true
                run = 0
            }
            // An open today preserves the run ending yesterday.
            walked.append((date, summary.status, met, badge))
        }

        let todayComplete = todaySummary?.isComplete ?? false
        let nextBadge = Progress.milestones.first { milestone in !badges.contains { $0.milestone == milestone } }
            .map { milestone -> Progress.NextBadge in
                let daysLeft = milestone - streak.current
                let day = max(todayNumber, 1) + daysLeft - (todayComplete ? 0 : 1)
                return Progress.NextBadge(milestone: milestone, daysLeft: daysLeft, day: day, date: date(ofDay: day))
            }
        func day(_ number: Int) -> Progress.Day {
            guard number <= walked.count else {
                return Progress.Day(number: number, date: date(ofDay: number), status: .future, isToday: false,
                                    requirementsMet: 0, earnedBadge: nil, carriesNextBadge: number == nextBadge?.day)
            }
            let past = walked[number - 1]
            return Progress.Day(number: number, date: past.date, status: past.status, isToday: number == todayNumber,
                                requirementsMet: past.met, earnedBadge: past.badge,
                                carriesNextBadge: number == nextBadge?.day)
        }
        let comebackState: Progress.Comeback
        if let comeback {
            comebackState = .earned(day: comeback.day, date: comeback.date)
        } else if missedADay {
            comebackState = .open(daysLeft: Progress.comebackRun - min(streak.current, Progress.comebackRun - 1))
        } else {
            comebackState = .unavailable
        }
        let weekStart = Self.weekStart(forDay: todayNumber)
        let todayMet = todaySummary.map(Self.requirementsMet) ?? 0
        return Progress(
            day: todayNumber, completeDays: complete, currentStreak: streak.current, bestStreak: streak.best,
            today: .init(isComplete: todayComplete, requirementsMet: todayMet,
                         drops: todayMet * Progress.dropsPerRequirement + (todayComplete ? Progress.completeDayBonus : 0)),
            badges: badges, nextBadge: nextBadge, comeback: comebackState,
            drops: drops, level: Progress.Level(drops: drops), stage: Progress.Stage(day: todayNumber),
            week: (weekStart..<weekStart + 7).map(day),
            days: stride(from: 1, through: max(Progress.length, todayNumber), by: 1).map(day),
            nextUp: Self.nextUp(todaySummary), afterMiss: afterMiss, dayEnding: dayEnding(onDay: todayNumber))
    }

    /// The first day of the seven-day strip that shows challenge day `number`. The 75 days
    /// are cut into weeks from day 1 (1 to 7, 8 to 14, up to 64 to 70); days 71 to 75 show
    /// the last seven, 69 to 75; after day 75 the weeks run on from day 76 (76 to 82, …).
    /// Before the start date the strip is days 1 to 7.
    public static func weekStart(forDay number: Int) -> Int {
        let length = Progress.length, day = max(number, 1)
        if day > length { return length + 1 + (day - length - 1) / 7 * 7 }
        return min((day - 1) / 7 * 7 + 1, length - 6)
    }

    /// Which of the eight day endings challenge day `number` gets: 0 to 7. It depends only
    /// on the challenge (its owner and start date) and the day number, so a day always
    /// gets the same ending on every device. Each block of eight days (1 to 8, 9 to 16, …)
    /// uses all eight endings once, in an order of its own, and two days next to each
    /// other never share one.
    public func dayEnding(onDay number: Int) -> Int {
        let position = max(number, 1) - 1
        let block = position / Progress.dayEndings
        var order = endingOrder(block: block)
        // Only the first two places ever swap, so the block before keeps its last ending.
        if block > 0, order[0] == endingOrder(block: block - 1)[Progress.dayEndings - 1] { order.swapAt(0, 1) }
        return order[position % Progress.dayEndings]
    }

    /// A shuffle of 0 to 7 for one block of days, from a SplitMix64 sequence seeded by the
    /// owner's ID, the start date and the block.
    private func endingOrder(block: Int) -> [Int] {
        let bytes = withUnsafeBytes(of: ownerID.uuid) { Array($0) }
        let high = bytes[..<8].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        let low = bytes[8...].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        var state = high ^ low
            ^ UInt64(truncatingIfNeeded: dayNumber(startDate)) &* 0x9E37_79B9_7F4A_7C15
            ^ UInt64(truncatingIfNeeded: block) &* 0xD1B5_4A32_D192_ED03
        func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var value = state
            value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
            value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
            return value ^ (value >> 31)
        }
        var order = Array(0..<Progress.dayEndings)
        for index in stride(from: order.count - 1, to: 0, by: -1) {
            order.swapAt(index, Int(next() % UInt64(index + 1)))
        }
        return order
    }

    /// The challenge day number of `date`: 1 on the start date, 0 or less before it.
    func challengeDay(of date: Date) -> Int {
        dayNumber(calendar.startOfDay(for: date)) - dayNumber(startDate) + 1
    }

    /// The start of challenge day `number`.
    func date(ofDay number: Int) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: number - 1, to: startDate)!)
    }

    private static func isMet(_ slot: TargetSlot, _ summary: DailySummary) -> Bool {
        switch slot {
        case .workout: summary.completedHabits.contains(.workout)
        case .walk: summary.completedHabits.contains(.walk)
        case .diet: summary.diet == .clean
        case .bibleReading: summary.completedHabits.contains(.bibleReading)
        }
    }

    private static func requirementsMet(_ summary: DailySummary) -> Int {
        (summary.waterComplete ? 1 : 0) + TargetSlot.allCases.filter { isMet($0, summary) }.count
    }

    private static func nextUp(_ summary: DailySummary?) -> Progress.NextUp {
        guard let summary else { return .nothingLeft }
        let water = summary.targets.water
        if !summary.waterComplete {
            let left = water.goal - summary.waterMillilitres
            return .water(millilitresLeft: left, glassesLeft: (left + water.glass - 1) / water.glass, target: water)
        }
        // A diet marked missed is answered, not open.
        let open = TargetSlot.allCases.first { !isMet($0, summary) && !($0 == .diet && summary.diet == .missed) }
        return open.map { .slot($0, target: summary.targets[$0]) } ?? .nothingLeft
    }
}
