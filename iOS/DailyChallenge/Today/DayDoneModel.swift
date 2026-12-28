import ChallengeCore
import Foundation

/// What "Day is done" shows for one finished day: taken once from `Challenge.Progress`, so the
/// screen does not change while it is up. No views here; `DayDoneScreen` draws it.
struct DayDoneModel: Equatable, Identifiable {
    /// How one of the eight endings looks: which way the jug moves, the headline's second line,
    /// and how the confetti and the five drops fly. All of them stay inside the brand.
    struct Ending: Equatable {
        enum Confetti: Equatable { case burst, rain, sides, fountain }
        enum Drops: Equatable { case leftToRight, rightToLeft, fountain }

        let move: JugMove
        /// The move the jug goes on with; nil lets it stand again.
        let then: JugMove?
        /// "is done", "is in the bag" …: what follows "Day 12".
        let line: String
        let confetti: Confetti
        let drops: Drops
    }

    /// The eight endings, by `Challenge.Progress.dayEnding`. Neighbouring days never share an
    /// ending, so day 9 does not look like day 10.
    static let endings: [Ending] = [
        Ending(move: .cheer, then: nil, line: "is done", confetti: .burst, drops: .leftToRight),
        Ending(move: .jump, then: .dance, line: "is in the bag", confetti: .rain, drops: .rightToLeft),
        Ending(move: .cheer, then: .hello, line: "all five done", confetti: .sides, drops: .fountain),
        Ending(move: .jump, then: .cheer, line: "is yours", confetti: .fountain, drops: .leftToRight),
        Ending(move: .jump, then: nil, line: "is complete", confetti: .burst, drops: .fountain),
        Ending(move: .cheer, then: .dance, line: "done and dusted", confetti: .sides, drops: .rightToLeft),
        Ending(move: .bounce, then: .jump, line: "is finished", confetti: .rain, drops: .leftToRight),
        Ending(move: .jump, then: .hello, line: "is a win", confetti: .fountain, drops: .rightToLeft),
    ]

    /// The day that was finished: "Day 12".
    let day: Int
    /// The streak with this day in it.
    let streak: Int
    /// 0 to 7 (`Challenge.Progress.dayEnding`).
    let endingIndex: Int
    /// The streak badge earned on this day, if one was: then the badge is the star.
    let earnedBadge: Int?
    /// The next badge and the days left to it; nil once all nine are held.
    let nextBadge: Int?
    let daysToNextBadge: Int
    /// Day 75, the last of the challenge.
    let isLastDay: Bool
    /// Finished days in total, this one included.
    let completeDays: Int
    var id: Int { day }

    var ending: Ending {
        // The last day gets the fullest ending whatever its number.
        isLastDay ? Ending(move: .jump, then: .dance, line: earnedBadge == Challenge.Progress.length ? "You made it" : "is done",
                           confetti: .rain, drops: .fountain)
            : Self.endings[endingIndex]
    }

    /// Nil unless today is complete: there is nothing to celebrate before that.
    init?(_ progress: Challenge.Progress, ending: Int? = nil) {
        guard progress.day > 0, progress.today.isComplete else { return nil }
        day = progress.day
        streak = progress.currentStreak
        endingIndex = min(max(ending ?? progress.dayEnding, 0), Self.endings.count - 1)
        earnedBadge = progress.days.first { $0.isToday }?.earnedBadge
        nextBadge = progress.nextBadge?.milestone
        daysToNextBadge = progress.nextBadge?.daysLeft ?? 0
        isLastDay = progress.day == Challenge.Progress.length
        completeDays = progress.completeDays
    }

    // MARK: Words

    /// "Day 12".
    var headline: String { "Day \(day)" }

    /// "12-day streak".
    var streakLine: String { "\(streak)-day streak" }

    /// The streak as it stood before today, for the count that rolls up as the drops land.
    var streakBefore: Int { max(0, streak - 1) }

    /// "Your 14-day badge": the star's caption on a day a badge was earned.
    var earnedLine: String? { earnedBadge.map { "Your \($0)-day badge" } }

    /// "2 more days to your 14-day badge", "All nine badges are yours."
    var nextLine: String {
        guard let nextBadge else { return "All nine badges are yours." }
        return "\(daysToNextBadge == 1 ? "1 more day" : "\(daysToNextBadge) more days") to your \(nextBadge)-day badge"
    }

    /// The asset of the badge shown beside `nextLine`: the next one, or the last once all are held.
    var nextBadgePicture: String { "Badge\(nextBadge ?? Challenge.Progress.length)" }

    /// One more line on the last day: "All 75 days, finished in a row." or how many were finished.
    var lastDayLine: String? {
        guard isLastDay else { return nil }
        return completeDays >= Challenge.Progress.length ? "All 75 days, finished in a row."
            : "\(completeDays) of 75 days finished. The last one is done."
    }

    /// Everything on the screen in one sentence, for VoiceOver's announcement as it appears.
    var spoken: String {
        var parts = ["\(headline) \(ending.line)", streakLine]
        if let earnedLine { parts.append(earnedLine) }
        if let lastDayLine { parts.append(lastDayLine) }
        parts.append(nextLine)
        return parts.joined(separator: ". ")
    }
}
