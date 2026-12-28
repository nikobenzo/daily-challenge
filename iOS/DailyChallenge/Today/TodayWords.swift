import ChallengeCore
import Foundation

/// The lines Today and "Day is done" show, from the numbers `Challenge.Progress` holds
/// (docs/progress-rules.md, docs/ios-today.md). Words only: no views, so every line has a test.
enum TodayWords {
    /// "1 day", "3 days".
    static func days(_ count: Int) -> String { count == 1 ? "1 day" : "\(count) days" }

    // MARK: Header

    /// The big part of the header: "Day 12", or "Starts in 3 days" before the start date.
    static func dayTitle(_ progress: Challenge.Progress, startsIn: Int) -> String {
        guard progress.day > 0 else {
            return startsIn <= 1 ? "Starts tomorrow" : "Starts in \(days(startsIn))"
        }
        return "Day \(progress.day)"
    }

    /// The lighter part beside it: "of 75". Nothing once the 75 days are behind, or before the start.
    static func dayOutOf(_ progress: Challenge.Progress) -> String? {
        progress.day > 0 && !progress.isPastLength ? "of \(progress.length)" : nil
    }

    /// "11-day streak"; "No streak yet" stands in for a streak of nothing.
    static func streak(_ count: Int) -> String { count > 0 ? "\(count)-day streak" : "No streak yet" }

    /// "112 drops · Level 4".
    static func drops(_ progress: Challenge.Progress) -> String {
        "\(progress.drops.formatted()) \(progress.drops == 1 ? "drop" : "drops") · Level \(progress.level.number)"
    }

    /// The header as VoiceOver reads its day: "Day 12 of 75, 2 of 5 done".
    static func spokenDay(_ progress: Challenge.Progress, startsIn: Int) -> String {
        guard progress.day > 0 else { return dayTitle(progress, startsIn: startsIn) }
        let day = [dayTitle(progress, startsIn: startsIn), dayOutOf(progress)].compactMap { $0 }.joined(separator: " ")
        return "\(day), \(progress.today.isComplete ? "complete" : "\(progress.today.requirementsMet) of 5 done")"
    }

    // MARK: Week strip

    /// The line under the week strip: how far the next badge is, or what was just earned.
    static func badgeLine(_ progress: Challenge.Progress, firstDay: String) -> String {
        guard progress.day > 0 else { return "Day 1 is \(firstDay)." }
        let earned = progress.days.first { $0.isToday }?.earnedBadge
        let behind = progress.isPastLength ? "The 75 days are behind you. " : ""
        if let earned { return "You earned your \(earned)-day badge today." }
        guard let next = progress.nextBadge else { return behind + "All nine badges are yours." }
        if next.daysLeft <= 1, !progress.today.isComplete {
            return behind + "Finish today for your \(next.milestone)-day badge."
        }
        return behind + "\(days(next.daysLeft)) to your \(next.milestone)-day badge"
    }

    /// One day of the strip as VoiceOver reads it: "Day 8, finished", "Day 12, today, 2 of 5 done".
    static func spoken(_ day: Challenge.Progress.Day) -> String {
        var parts = ["Day \(day.number)"]
        if day.isToday { parts.append("today") }
        switch day.status {
        case .complete: parts.append("finished")
        case .missed: parts.append("not finished")
        case .inProgress: parts.append("\(day.requirementsMet) of 5 done")
        case .future, .outsideChallenge: if !day.isToday { parts.append("to come") }
        }
        if let badge = day.earnedBadge { parts.append("\(badge)-day badge earned") }
        return parts.joined(separator: ", ")
    }

    /// What a day adds about the next badge: "your 14-day badge can be earned here".
    static func spokenBadge(_ day: Challenge.Progress.Day, next: Challenge.Progress.NextBadge?) -> String? {
        guard day.carriesNextBadge, let next else { return nil }
        return "your \(next.milestone)-day badge can be earned here"
    }

    // MARK: Next up

    /// "Next up: Water · 2 glasses to go", "Next up: Yoga · 30 min", or a line for a day with
    /// nothing open.
    static func nextUp(_ progress: Challenge.Progress) -> String {
        guard progress.day > 0 else { return "Nothing to do yet. Your five goals start on day 1." }
        switch progress.nextUp {
        case let .water(_, glasses, _):
            return "Next up: Water · \(glasses == 1 ? "1 glass" : "\(glasses) glasses") to go"
        case let .slot(slot, target):
            let detail = slot == .diet ? nil : GoalWords.amount(target)
            return "Next up: " + [target.name, detail].compactMap { $0 }.joined(separator: " · ")
        case .nothingLeft:
            return progress.today.isComplete ? "All five done. Day \(progress.day) is in the bag."
                : "Nothing left to tick today. Tomorrow is a fresh five."
        }
    }

    // MARK: Diet

    /// The question over the diet's two answers, worded with the goal's own name: "Did you eat well
    /// today?" for the goal the challenge starts with, "No sugar today?" for a renamed one.
    static func dietQuestion(_ target: Challenge.Target) -> String {
        target == Challenge.Targets.standard.diet ? "Did you eat well today?" : "\(target.name) today?"
    }

    /// "Yes, I ate well", or "Yes, I kept to it" for a renamed goal.
    static func dietYes(_ target: Challenge.Target) -> String {
        target == Challenge.Targets.standard.diet ? "Yes, I ate well" : "Yes, I kept to it"
    }

    static let dietNo = "Not today"
    static let dietBack = "Change my answer"

    /// The answer as the row shows it under the name, and as VoiceOver reads the row's value.
    static func dietAnswer(_ state: Challenge.DietState, _ target: Challenge.Target) -> String {
        switch state {
        case .pending: "Not yet answered"
        case .clean: dietYes(target)
        case .missed: dietNo
        }
    }

    // MARK: After a missed day

    /// "Day 11 slipped.", "Days 9 to 11 slipped."
    static func slipped(_ miss: Challenge.Progress.AfterMiss) -> String {
        let first = miss.slippedDay - miss.missedDays + 1
        return miss.missedDays > 1 ? "Days \(first) to \(miss.slippedDay) slipped." : "Day \(miss.slippedDay) slipped."
    }

    /// What starts today: a streak that ended starts again; with none running, a new one starts.
    static func restart(_ miss: Challenge.Progress.AfterMiss) -> String {
        miss.streakLost > 0 ? "Your streak starts again today." : "A new streak starts today."
    }

    /// What a missed day never takes away, one short line each. Things there are none of are left out.
    static func kept(_ miss: Challenge.Progress.AfterMiss) -> [String] {
        let kept = miss.kept
        var lines: [String] = []
        if kept.completeDays > 0 {
            lines.append("\(kept.completeDays) finished \(kept.completeDays == 1 ? "day" : "days")")
        }
        lines.append("Level \(kept.level)")
        if kept.badges > 0 { lines.append("\(kept.badges) \(kept.badges == 1 ? "badge" : "badges")") }
        return lines
    }

    /// "Best streak to beat: 10 days"; nil before any streak.
    static func toBeat(_ miss: Challenge.Progress.AfterMiss) -> String? {
        miss.kept.bestStreak > 0 ? "Best streak to beat: \(days(miss.kept.bestStreak))" : nil
    }

    // MARK: The foot of the screen

    /// "Best streak: 11 days".
    static func best(_ count: Int) -> String { "Best streak: \(days(count))" }
}
