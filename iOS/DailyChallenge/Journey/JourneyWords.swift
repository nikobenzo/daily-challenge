import ChallengeCore
import ChallengeSyncKit
import Foundation

/// Which badge picture a step of the map carries. The rules give the badges that were earned
/// and the day the next one can be earned on (docs/progress-rules.md); the ones after it stand
/// on the earliest day each can still be reached, which is the nine milestone days until a day
/// is missed.
struct JourneyBadgePlan: Equatable {
    enum Mark: Equatable {
        /// Earned on this day: the picture in colour.
        case earned(Int)
        /// The next badge, on the earliest day it can be earned.
        case next(Int, daysLeft: Int)
        /// A later badge, on the earliest day it can be earned.
        case later(Int, daysLeft: Int)
    }

    /// By challenge day number.
    let marks: [Int: Mark]

    init(_ progress: Challenge.Progress) {
        var marks: [Int: Mark] = [:]
        for badge in progress.badges { marks[badge.day] = .earned(badge.milestone) }
        if let next = progress.nextBadge {
            marks[next.day] = .next(next.milestone, daysLeft: next.daysLeft)
            for milestone in Challenge.Progress.milestones where milestone > next.milestone {
                let gap = milestone - next.milestone
                marks[next.day + gap] = .later(milestone, daysLeft: next.daysLeft + gap)
            }
        }
        self.marks = marks
    }
}

/// The Journey tab's words. Numbers and states come from `Challenge.Progress`; this turns them
/// into what a person reads or VoiceOver says. A complete day (CONTEXT.md) is called a finished
/// day on screen.
enum JourneyWords {
    typealias Progress = Challenge.Progress

    static func count(_ number: Int, _ one: String, _ many: String) -> String {
        "\(number.formatted()) \(number == 1 ? one : many)"
    }

    static func days(_ number: Int) -> String { count(number, "day", "days") }

    /// "a, b and c".
    static func list(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
    }

    // MARK: Where you stand

    static func stageName(_ stage: Progress.Stage) -> String {
        switch stage {
        case .spark: "Spark"
        case .habit: "Habit"
        case .grit: "Grit"
        case .stride: "Stride"
        case .summit: "Summit"
        }
    }

    /// "Stage 2 of 5 · Habit".
    static func stageLine(_ stage: Progress.Stage) -> String {
        "Stage \(stage.index) of \(Progress.Stage.allCases.count) · \(stageName(stage))"
    }

    /// "Days 8 to 21".
    static func stageDays(_ stage: Progress.Stage) -> String {
        "Days \(stage.days.lowerBound) to \(stage.days.upperBound)"
    }

    /// "Day 12 of 75", or "Day 80" once the 75 days are over.
    static func dayLine(_ progress: Progress) -> String {
        progress.isPastLength ? "Day \(progress.day)" : "Day \(max(progress.day, 1)) of \(progress.length)"
    }

    /// "Level 4 · 112 drops".
    static func levelLine(_ progress: Progress) -> String {
        "Level \(progress.level.number) · \(count(progress.drops, "drop", "drops"))"
    }

    /// "48 drops to level 5".
    static func dropsLeft(_ level: Progress.Level) -> String {
        "\(count(level.dropsToNextLevel, "drop", "drops")) to level \(level.number + 1)"
    }

    /// The badges held and the badges there are: the nine for streaks, and the Comeback badge once
    /// a day has been missed and it is on the shelf. The badges row, the shelf and "How progress
    /// works" all count with this, so they give one total.
    static func badgeTally(_ progress: Progress) -> (earned: Int, all: Int) {
        let all = Progress.milestones.count + (progress.comeback == .unavailable ? 0 : 1)
        var earned = progress.badges.count
        if case .earned = progress.comeback { earned += 1 }
        return (earned, all)
    }

    /// "3 of 9 badges"; "3 of 10 badges" once the Comeback badge is on the shelf.
    static func badgeCount(_ progress: Progress) -> String {
        let (earned, all) = badgeTally(progress)
        return earned == all ? "All \(all) badges" : "\(earned) of \(all) badges"
    }

    /// "3 days to your 14-day badge"; nil once all nine are earned.
    static func nextBadgeLine(_ progress: Progress) -> String? {
        progress.nextBadge.map { "\(days($0.daysLeft)) to your \(badgeTitle($0.milestone))" }
    }

    // MARK: After a missed day

    /// "Day 23 slipped. Round 2 starts today."
    static func afterMissTitle(_ miss: Progress.AfterMiss) -> String {
        let slipped = miss.missedDays == 1 ? "Day \(miss.slippedDay) slipped."
            : "Days \(miss.slippedDay - miss.missedDays + 1) to \(miss.slippedDay) slipped."
        return miss.round > 1 ? "\(slipped) Round \(miss.round) starts today." : "\(slipped) A fresh start today."
    }

    /// "You keep 22 finished days, 222 drops, level 5 and 5 badges. Your best streak is still 22 days."
    static func afterMissKept(_ miss: Progress.AfterMiss) -> String {
        let kept = miss.kept
        var items: [String] = []
        if kept.completeDays > 0 { items.append(count(kept.completeDays, "finished day", "finished days")) }
        if !items.isEmpty { items.append(count(kept.drops, "drop", "drops")) }
        if kept.completeDays > 0 || kept.badges > 0 { items.append("level \(kept.level)") }
        if kept.badges > 0 { items.append(count(kept.badges, "badge", "badges")) }
        if items.isEmpty {
            return kept.drops > 0 ? "You keep your \(count(kept.drops, "drop", "drops")). Finish all five today to light the next step."
                : "Nothing is lost. Finish all five today to light your first step."
        }
        let best = kept.bestStreak > 0 ? " Your best streak is still \(days(kept.bestStreak))." : ""
        return "You keep \(list(items)).\(best)"
    }

    /// "Finish 3 days in a row to earn the Comeback badge."; nil unless it is open.
    static func comebackHint(_ comeback: Progress.Comeback) -> String? {
        guard case .open(let daysLeft) = comeback else { return nil }
        return daysLeft == Progress.comebackRun ? "Finish \(daysLeft) days in a row to earn the Comeback badge."
            : "\(daysLeft) more \(daysLeft == 1 ? "day" : "days") in a row to earn the Comeback badge."
    }

    // MARK: The map

    /// "finished", "missed", "to come", "today, 3 of 5 done".
    static func stepStatus(_ day: Progress.Day) -> String {
        if day.isToday {
            return day.status == .complete ? "today, finished" : "today, \(day.requirementsMet) of 5 done"
        }
        switch day.status {
        case .complete: return "finished"
        case .missed: return "missed"
        case .inProgress: return "\(day.requirementsMet) of 5 done"
        case .future, .outsideChallenge: return "to come"
        }
    }

    /// "Day 9, finished"; "Day 14, to come, 14-day badge, 3 days to go".
    static func stepLabel(_ day: Progress.Day, mark: JourneyBadgePlan.Mark?) -> String {
        var parts = ["Day \(day.number)", stepStatus(day)]
        switch mark {
        case .earned(let milestone): parts.append("\(badgeTitle(milestone)) earned")
        case .next(let milestone, let daysLeft), .later(let milestone, let daysLeft):
            parts += [badgeTitle(milestone), "\(days(daysLeft)) to go"]
        case nil: break
        }
        return parts.joined(separator: ", ")
    }

    /// The day's state as its sheet and the calendar name it.
    static func statusName(_ status: Challenge.DayStatus) -> String {
        switch status {
        case .complete: "Finished"
        case .missed: "Missed"
        case .inProgress: "In progress"
        case .future: "To come"
        case .outsideChallenge: "Outside the challenge"
        }
    }

    // MARK: Badges

    /// "14-day badge".
    static func badgeTitle(_ milestone: Int) -> String { "\(milestone)-day badge" }

    /// "14 days in a row"; "1 finished day".
    static func badgeNeed(_ milestone: Int) -> String {
        milestone == 1 ? "1 finished day" : "\(milestone) days in a row"
    }

    /// What VoiceOver says for a badge on the shelf: "14-day badge, not yet earned, 3 days to go".
    static func badgeLabel(_ milestone: Int, in progress: Progress, dates: ChallengeDates) -> String {
        if let badge = progress.badges.first(where: { $0.milestone == milestone }) {
            return "\(badgeTitle(milestone)), earned on day \(badge.day), \(dates.label(badge.date, format: "d MMMM"))"
        }
        if let next = progress.nextBadge, next.milestone == milestone {
            return "\(badgeTitle(milestone)), not yet earned, \(days(next.daysLeft)) to go"
        }
        return "\(badgeTitle(milestone)), not yet earned, \(badgeNeed(milestone))"
    }

    /// The one sentence under a badge shown large.
    static func badgeSentence(_ milestone: Int, in progress: Progress, dates: ChallengeDates) -> String {
        if let badge = progress.badges.first(where: { $0.milestone == milestone }) {
            let when = "on day \(badge.day), \(dates.label(badge.date, format: "EEEE d MMMM"))"
            return milestone == 1 ? "You finished your first day \(when)." : "You finished \(milestone) days in a row \(when)."
        }
        let need = milestone == 1 ? "Finish all five in one day to earn it." : "Finish \(milestone) days in a row to earn it."
        if let next = progress.nextBadge, next.milestone == milestone, next.daysLeft < milestone {
            return "Keep your streak going for \(days(next.daysLeft)) to earn it."
        }
        return need
    }

    static let comebackTitle = "Comeback badge"

    /// "Comeback badge, not yet earned, 2 days to go"; nil while no day has been missed.
    static func comebackLabel(_ comeback: Progress.Comeback, dates: ChallengeDates) -> String? {
        switch comeback {
        case .unavailable: nil
        case .open(let daysLeft): "\(comebackTitle), not yet earned, \(days(daysLeft)) to go"
        case .earned(let day, let date): "\(comebackTitle), earned on day \(day), \(dates.label(date, format: "d MMMM"))"
        }
    }

    static func comebackSentence(_ comeback: Progress.Comeback, dates: ChallengeDates) -> String {
        switch comeback {
        case .unavailable: "Three finished days in a row after a missed day earn it."
        case .open(let daysLeft):
            "Finish \(daysLeft) more \(daysLeft == 1 ? "day" : "days") in a row after a miss to earn it."
        case .earned(let day, let date):
            "You came back with \(Progress.comebackRun) finished days in a row on day \(day), \(dates.label(date, format: "EEEE d MMMM"))."
        }
    }
}
