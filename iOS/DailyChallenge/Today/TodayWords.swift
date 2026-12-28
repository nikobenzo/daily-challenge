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

    /// The streak is shown from day 1 on. Before the start, "No streak yet" would mean nothing.
    static func showsStreak(_ progress: Challenge.Progress) -> Bool { progress.day > 0 }

    /// The header as VoiceOver reads its day: "Day 12 of 75, 2 of 5 done".
    static func spokenDay(_ progress: Challenge.Progress, startsIn: Int) -> String {
        guard progress.day > 0 else { return dayTitle(progress, startsIn: startsIn) }
        let day = [dayTitle(progress, startsIn: startsIn), dayOutOf(progress)].compactMap { $0 }.joined(separator: " ")
        return "\(day), \(progress.today.isComplete ? "complete" : "\(progress.today.requirementsMet) of 5 done")"
    }

    // MARK: Week strip

    /// The line under the week strip before the challenge starts, when the strip alone would leave
    /// a person lost: "Day 1 is Monday 12 October." Nil from day 1 on: the badges are Journey's.
    static func startLine(_ progress: Challenge.Progress, firstDay: String) -> String? {
        progress.day > 0 ? nil : "Day 1 is \(firstDay)."
    }

    /// The whole strip as VoiceOver reads it, now that it is one button: "This week, days 8 to 14.
    /// 4 finished. Today is day 12, 2 of 5 done. Your 14-day badge can be earned on day 14."
    static func spokenWeek(_ progress: Challenge.Progress) -> String {
        let week = progress.week
        guard let first = week.first, let last = week.last else { return "This week" }
        var parts = ["This week, days \(first.number) to \(last.number)."]
        guard progress.day > 0 else { return parts[0] + " Still to come." }
        let finished = week.filter { $0.status == .complete }.count
        let missed = week.filter { $0.status == .missed }.count
        parts.append(finished == 0 ? "None finished yet." : "\(finished) finished.")
        if missed > 0 { parts.append("\(missed) not finished.") }
        if let today = week.first(where: \.isToday) {
            parts.append("Today is day \(today.number), \(today.status == .complete ? "finished" : "\(today.requirementsMet) of 5 done").")
        }
        for day in week {
            if let badge = day.earnedBadge { parts.append("\(badge)-day badge earned on day \(day.number).") }
        }
        if let next = progress.nextBadge, let day = week.first(where: \.carriesNextBadge) {
            parts.append("Your \(next.milestone)-day badge can be earned on day \(day.number).")
        }
        return parts.joined(separator: " ")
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
