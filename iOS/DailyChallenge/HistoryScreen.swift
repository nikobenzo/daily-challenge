import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// The middle tab. It is the Journey screen now (Journey/JourneyScreen.swift): where you stand,
/// the 75 days as one path, this week and the badges. The month calendar, a day's card with its
/// explicit Edit unlock and the day's activity are all still there, as a second view of the days
/// (Journey/JourneyCalendar.swift) and as the sheet a day opens in (Journey/JourneyDay.swift).
struct HistoryScreen: View {
    @Bindable var tracker: TrackerModel

    var body: some View {
        JourneyScreen(tracker: tracker)
    }
}

/// Activity wording, as on the Mac. Written as `if case` chains so a newer client's
/// action kinds read as a generic change instead of breaking this screen. Habits are named
/// by the day's targets, and a goal change by the target it replaced.
enum ActivityWords {
    /// What an activity's wording depends on besides the activity itself.
    struct Context {
        /// The targets of the activity's day: what its habit ticks are called.
        var targets: Challenge.Targets = .standard
        /// The targets in force just before it: what a goal change replaced.
        var previous: Challenge.Targets = .standard
        /// The extra a repeat rule belongs to.
        var extraTitle: String?
    }

    /// Each activity of the challenge day starting at `day`, replayed in event order.
    static func contexts(on day: Date, in challenge: Challenge?) -> [UUID: Context] {
        guard let challenge else { return [:] }
        let targets = challenge.targets(on: day)
        let titles = Dictionary(challenge.allExtras.map { ($0.id, $0.title) }, uniquingKeysWith: { $1 })
        let earlier = challenge.calendar.date(byAdding: .day, value: -1, to: day).map { challenge.targets(on: $0) }
        var current = earlier ?? .standard
        var contexts: [UUID: Context] = [:]
        for activity in challenge.history(on: day) {
            var context = Context(targets: targets, previous: current)
            if case .setTarget(let slot, let name, let amount, let unit, let icon) = activity.action {
                current[slot] = Challenge.Target(name: name, amount: amount, unit: unit, icon: icon)
            }
            if case .setWater(let goal, let pour) = activity.action {
                current.water = Challenge.WaterTarget(goal: goal, glass: pour)
            }
            if case .scheduleExtra(let id, _, _) = activity.action { context.extraTitle = titles[id] }
            contexts[activity.id] = context
        }
        return contexts
    }

    static func habitName(_ habit: Challenge.Habit, in targets: Challenge.Targets = .standard) -> String {
        let name = targets[GoalWords.slot(habit)].name
        return habit == .bibleReading && name == "Bible" ? "Bible reading" : name
    }

    static func pictogram(_ habit: Challenge.Habit, in targets: Challenge.Targets = .standard) -> GoalPictogram {
        GoalWords.pictogram(habit, in: targets)
    }

    /// The row's glyph and its colour: the accent for water and for what was done, the red detail
    /// for a miss, and quiet tones for the rest.
    static func icon(_ activity: Challenge.Activity, in context: Context = Context()) -> (Glyph, Color) {
        if case .pour = activity.action { return (.pictogram(.drop), Brand.accent) }
        if case .undoLatestPour = activity.action { return (.symbol("arrow.uturn.backward"), Brand.textSecondary) }
        if case .setDiet(let value) = activity.action {
            return (.pictogram(GoalWords.pictogram(.diet, context.targets.diet)),
                    value == .clean ? Brand.accent : value == .missed ? Brand.detail : Brand.outline)
        }
        if case .setHabit(let habit, let completed) = activity.action {
            return (.pictogram(pictogram(habit, in: context.targets)), completed ? Brand.accent : Brand.outline)
        }
        if case .defineExtra = activity.action { return (.symbol("checklist"), Brand.textSecondary) }
        if case .archiveExtra = activity.action { return (.symbol("archivebox"), Brand.textSecondary) }
        if case .setExtra(_, let completed) = activity.action {
            return (.symbol("checkmark.circle"), completed ? Brand.accent : Brand.outline)
        }
        if case .setTarget(let slot, let name, let amount, let unit, let icon) = activity.action {
            return (.pictogram(GoalWords.pictogram(slot, Challenge.Target(name: name, amount: amount, unit: unit, icon: icon))),
                    Brand.textSecondary)
        }
        if case .setWater = activity.action { return (.symbol("drop"), Brand.accent) }
        if case .scheduleExtra = activity.action { return (.symbol("repeat"), Brand.textSecondary) }
        return (.symbol("square.and.pencil"), Brand.textSecondary)
    }

    static func short(_ activity: Challenge.Activity, in context: Context = Context()) -> String {
        if case .pour(let amount) = activity.action { return "+\(amount.formatted()) ml" }
        if case .undoLatestPour = activity.action { return "Undid pour" }
        if case .setDiet(let value) = activity.action { return "\(context.targets.diet.name) \(value.rawValue)" }
        if case .setHabit(let habit, let completed) = activity.action {
            return "\(habitName(habit, in: context.targets)) \(completed ? "complete" : "not complete")"
        }
        if case .defineExtra(_, let title) = activity.action { return "Extra named “\(title)”" }
        if case .archiveExtra = activity.action { return "Archived extra" }
        if case .setExtra(_, let completed) = activity.action { return "Extra \(completed ? "done" : "not done")" }
        if let words = goalChange(activity, context, spoken: false) { return words }
        return "Changed"
    }

    static func long(_ activity: Challenge.Activity, in context: Context = Context()) -> String {
        if case .pour(let amount) = activity.action { return "Added \(amount.formatted()) ml" }
        if case .undoLatestPour = activity.action { return "Undid a water pour" }
        if case .setDiet(let value) = activity.action { return "\(context.targets.diet.name) set to \(value.rawValue)" }
        if case .setHabit(let habit, let completed) = activity.action {
            return "\(habitName(habit, in: context.targets)) set to \(completed ? "complete" : "not complete")"
        }
        if case .defineExtra(_, let title) = activity.action { return "Extra named “\(title)”" }
        if case .archiveExtra = activity.action { return "Archived extra" }
        if case .setExtra(_, let completed) = activity.action { return "Extra \(completed ? "done" : "not done")" }
        if let words = goalChange(activity, context, spoken: true) { return words }
        return "Changed"
    }

    /// "Walk changed to Yoga · 30 min", "Water goal changed to 3,000 ml, 330 ml glass",
    /// "“Stretch” repeats every day".
    private static func goalChange(_ activity: Challenge.Activity, _ context: Context, spoken: Bool) -> String? {
        if case .setTarget(let slot, let name, let amount, let unit, let icon) = activity.action {
            let target = Challenge.Target(name: name, amount: amount, unit: unit, icon: icon)
            let before = context.previous[slot].name
            let amountText = spoken ? GoalWords.spokenAmount(target) : GoalWords.amount(target)
            if slot == .diet { return before == name ? "\(name) changed" : "\(before) renamed \(name)" }
            let to = [name, amountText].compactMap { $0 }.joined(separator: spoken ? ", " : " · ")
            return before == name && amountText == nil ? "\(name) changed to no set amount" : "\(before) changed to \(to)"
        }
        if case .setWater(let goal, let pour) = activity.action {
            return "Water goal changed to \(goal.formatted()) ml, \(pour.formatted()) ml glass"
        }
        if case .scheduleExtra(_, let weekdays, let every) = activity.action {
            let title = context.extraTitle.map { "“\($0)”" } ?? "Extra"
            guard let phrase = Challenge.ExtraSchedule(weekdays: weekdays, every: every).flatMap(GoalWords.repeatPhrase) else {
                return "\(title) no longer repeats"
            }
            return "\(title) repeats \(phrase)"
        }
        return nil
    }
}
