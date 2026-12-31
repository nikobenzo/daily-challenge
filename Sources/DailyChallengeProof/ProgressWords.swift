import ChallengeCore
import ChallengeSyncKit
import Foundation

/// What Today and Journey say about `Challenge.Progress`: the same sentences as the iPhone
/// (iOS/DailyChallenge/Today/TodayWords.swift, Journey/JourneyWords.swift), kept here because
/// those files are written for the iPhone's screens. The only iPhone sources the Mac compiles
/// are the jug's three (Jug/JugDirector, JugClips and JugWater).
enum ProgressWords {
    typealias Progress = Challenge.Progress

    static func count(_ number: Int, _ one: String, _ many: String) -> String {
        "\(number.formatted()) \(number == 1 ? one : many)"
    }

    static func days(_ number: Int) -> String { count(number, "day", "days") }

    // MARK: Today

    /// "Day 12", or before the start "Starts tomorrow", "Starts in 3 days".
    static func dayTitle(_ progress: Progress, startsIn: Int) -> String {
        guard progress.day > 0 else { return startsIn <= 1 ? "Starts tomorrow" : "Starts in \(days(startsIn))" }
        return "Day \(progress.day)"
    }

    /// "of 75" while the 75 days run; nothing before the start or past the length.
    static func dayOutOf(_ progress: Progress) -> String? {
        progress.day > 0 && !progress.isPastLength ? "of \(progress.length)" : nil
    }

    static func streak(_ count: Int) -> String { count > 0 ? "\(count)-day streak" : "No streak yet" }

    static func spokenDay(_ progress: Progress, startsIn: Int) -> String {
        guard progress.day > 0 else { return dayTitle(progress, startsIn: startsIn) }
        let day = [dayTitle(progress, startsIn: startsIn), dayOutOf(progress)].compactMap { $0 }.joined(separator: " ")
        return "\(day), \(progress.today.isComplete ? "complete" : "\(progress.today.requirementsMet) of 5 done")"
    }

    /// The line under the water hero, as (lead, name, detail): "Next up: Water · 2 glasses to go".
    static func nextUp(_ progress: Progress) -> (lead: String, name: String?, detail: String?) {
        guard progress.day > 0 else { return ("Nothing to do yet. Your five goals start on day 1.", nil, nil) }
        switch progress.nextUp {
        case let .water(_, glasses, _):
            return ("Next up:", "Water", "\(glasses == 1 ? "1 glass" : "\(glasses) glasses") to go")
        case let .slot(slot, target):
            return ("Next up:", target.name, slot == .diet ? nil : Goals.amount(target))
        case .nothingLeft:
            return (progress.today.isComplete ? "All five done. Day \(progress.day) is in the bag."
                    : "Nothing left to tick today. Tomorrow is a fresh five.", nil, nil)
        }
    }

    /// "Day 11 slipped. Your streak starts again today."
    static func afterMiss(_ miss: Progress.AfterMiss) -> String {
        let first = miss.slippedDay - miss.missedDays + 1
        let slipped = miss.missedDays > 1 ? "Days \(first) to \(miss.slippedDay) slipped." : "Day \(miss.slippedDay) slipped."
        return "\(slipped) \(miss.streakLost > 0 ? "Your streak starts again today." : "A new streak starts today.")"
    }

    /// "You keep 9 finished days, level 4 and 2 badges."
    static func kept(_ miss: Progress.AfterMiss) -> String? {
        let kept = miss.kept
        var items: [String] = []
        if kept.completeDays > 0 { items.append(count(kept.completeDays, "finished day", "finished days")) }
        if kept.completeDays > 0 || kept.badges > 0 { items.append("level \(kept.level)") }
        if kept.badges > 0 { items.append(count(kept.badges, "badge", "badges")) }
        guard !items.isEmpty else { return nil }
        return "You keep \(list(items))."
    }

    static func list(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
    }

    // MARK: Journey

    static func stageName(_ stage: Progress.Stage) -> String {
        switch stage {
        case .spark: "Spark"
        case .habit: "Habit"
        case .grit: "Grit"
        case .stride: "Stride"
        case .summit: "Summit"
        }
    }

    /// "Stage 2 · Days 8 to 21".
    static func stageLine(_ stage: Progress.Stage) -> String {
        "Stage \(stage.index) · Days \(stage.days.lowerBound) to \(stage.days.upperBound)"
    }

    static func dropsLeft(_ level: Progress.Level) -> String {
        "\(count(level.dropsToNextLevel, "drop", "drops")) to level \(level.number + 1)"
    }

    static func badgeTitle(_ milestone: Int) -> String { "\(milestone)-day badge" }

    /// "2 more days to your 14-day badge".
    static func nextBadge(_ next: Progress.NextBadge) -> String {
        next.daysLeft == 0 ? "Finish today to earn your \(badgeTitle(next.milestone))"
            : "\(count(next.daysLeft, "more day", "more days")) to your \(badgeTitle(next.milestone))"
    }

    static func badgeNeed(_ milestone: Int) -> String {
        milestone == 1 ? "1 finished day" : "\(milestone) days in a row"
    }

    /// One badge, as VoiceOver and the tooltip say it.
    static func badgeLabel(_ milestone: Int, in progress: Progress, dates: ChallengeDates) -> String {
        if let badge = progress.badges.first(where: { $0.milestone == milestone }) {
            return "\(badgeTitle(milestone)), earned on day \(badge.day), \(dates.label(badge.date, format: "d MMMM"))"
        }
        if let next = progress.nextBadge, next.milestone == milestone {
            return "\(badgeTitle(milestone)), not yet earned, \(days(next.daysLeft)) to go"
        }
        return "\(badgeTitle(milestone)), not yet earned, \(badgeNeed(milestone))"
    }

    static let comebackTitle = "Comeback badge"

    static func comebackLine(_ comeback: Progress.Comeback, dates: ChallengeDates) -> String {
        switch comeback {
        case .unavailable: "3 finished days in a row after a missed day"
        case .open(let daysLeft): "\(count(daysLeft, "more day", "more days")) in a row"
        case .earned(let day, let date): "Day \(day) · \(dates.label(date, format: "d MMM"))"
        }
    }

    static func stepStatus(_ day: Progress.Day) -> String {
        if day.isToday { return day.status == .complete ? "today, finished" : "today, \(day.requirementsMet) of 5 done" }
        switch day.status {
        case .complete: return "finished"
        case .missed: return "missed"
        case .inProgress: return "\(day.requirementsMet) of 5 done"
        case .future, .outsideChallenge: return "to come"
        }
    }
}
