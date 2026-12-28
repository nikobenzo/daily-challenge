import ChallengeCore
import ChallengeSyncKit
import Foundation

/// Every sentence of the welcome, in one place. Each one has to be true for this build: an
/// account is needed before a challenge starts, and the reminders are the existing water
/// reminders and nothing more.
enum WelcomeWords {
    static func step(_ scene: Int, replay: Bool) -> String {
        replay ? "Replay · step \(scene) of 6" : "Step \(scene) of 6"
    }

    static func headline(_ scene: Int) -> String {
        switch scene {
        case 1: "Hello."
        case 2: "Pour your first glass."
        case 3: "Pick your five."
        case 4: "When is your day?"
        case 5: "Your 75 days."
        default: "Day 1 has begun."
        }
    }

    /// The one or two short sentences under the headline.
    static func sentence(_ scene: Int) -> String {
        switch scene {
        case 1: "75 days.\nFive small wins a day."
        case 2: "Tap + each time you drink a glass of water. Try it now."
        case 3: "Water is one. Tap a ring to change the other four, or keep these."
        case 4: "Pick your hours, and this iPhone can remind you to drink water."
        case 5: "Finish all five each day to light the next step on the path."
        default: ""
        }
    }

    // MARK: Scene 1

    static let firstRunNote = "You’ll need an account to start."
    static let replayNote = "This is a replay. Nothing you tap here changes anything."
    static let haveAccount = "I already have an account"

    // MARK: Scene 2

    static func glassCaption(_ draft: WelcomeDraft) -> String {
        let water = Challenge.Targets.standard.water
        return draft.canPour ? "One tap is one glass, \(water.glass.formatted()) ml"
            : "That is a full day of water: \(draft.millilitres.formatted()) ml"
    }

    // MARK: Scene 3

    /// What the chosen ring asks for, under its alternatives.
    static func goalDetail(_ slot: Challenge.TargetSlot?, _ targets: Challenge.Targets) -> String {
        guard let slot else {
            return "\(targets.water.goal.formatted()) ml a day, in \(targets.water.glass.formatted()) ml glasses. "
                + "Water is always one of the five. You can change the amount later in Me."
        }
        if slot == .diet { return "By your own rules. Each day you say whether you kept to them." }
        let target = targets[slot]
        let amount = GoalWords.amount(target).map { "\(target.name), \($0) a day." } ?? "\(target.name), every day."
        return "\(amount) You tick it yourself when it's done."
    }

    // MARK: Scene 4 (the existing water reminders, described exactly)

    /// "9:00 AM", or "09:00" where the iPhone uses the 24-hour clock.
    static func time(_ minute: Int, locale: Locale = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let date = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: minute / 60, minute: minute % 60)) ?? .distantPast
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = .gmt
        style.locale = locale
        return date.formatted(style)
    }

    static func interval(_ minutes: Int) -> String {
        guard minutes % 60 == 0 else { return "\(minutes) minutes" }
        return minutes == 60 ? "hour" : "\(minutes / 60) hours"
    }

    /// How many reminders a day these settings can give: the planner's own slots.
    static func remindersADay(_ settings: WaterReminderSettings) -> Int {
        Array(stride(from: settings.startMinute, through: settings.endMinute, by: settings.intervalMinutes)).count
    }

    /// What turning the reminders on does, in the settings' own numbers.
    static func reminderPlan(_ settings: WaterReminderSettings, locale: Locale = .current) -> String {
        "A water reminder every \(interval(settings.intervalMinutes)) from \(time(settings.startMinute, locale: locale)) "
            + "to \(time(settings.endMinute, locale: locale)): up to \(remindersADay(settings)) a day. "
            + "They stop once the day's water is done."
    }

    static let reminderScope = "On this iPhone only. Change or stop them in Me."
    static let remindersOn = "Water reminders are on."
    static let remindersBlocked = "Notifications are switched off for Daily Challenge, so no reminder can arrive. "
        + "To allow them, open Settings, then Notifications, then Daily Challenge."
    static let reminderReplay = "Your reminders stay as they are during this replay."

    // MARK: Scene 5

    static func startTitle(_ draft: WelcomeDraft, now: Date) -> String {
        draft.startsToday(now: now) ? "Day 1 is today" : "Day 1 was \(day(draft.startDate(now: now), in: draft.timeZone))"
    }

    static func startDetail(_ draft: WelcomeDraft, now: Date) -> String {
        draft.startsToday(now: now) ? day(now, in: draft.timeZone)
            : "Today is day \(draft.dayNumber(now: now)). The days before today start out unfinished."
    }

    static func startButton(_ draft: WelcomeDraft, now: Date) -> String {
        draft.startsToday(now: now) ? "Start day 1" : "Start on day \(draft.dayNumber(now: now))"
    }

    /// "Friday 9 October", in the challenge's own zone.
    static func day(_ date: Date, in zone: TimeZone) -> String {
        ChallengeDates(timeZone: zone).label(date, format: "EEEE d MMMM")
    }

    static let whereYouLive = "Where you live"
    static let fixedAfterStart = "Days start at midnight. You can’t change the start date or time zone later."

    // MARK: The account step

    static let accountIntro = "Your account keeps your streak safe and shares it with your Mac."

    // MARK: Scene 6

    static func finaleHeadline(_ finale: WelcomeFlow.Finale) -> String {
        switch finale {
        case .began(let day, _, _, _): "Day \(day) has begun."
        case .welcomeBack: "Welcome back."
        }
    }

    static func finaleSentence(_ finale: WelcomeFlow.Finale) -> String {
        switch finale {
        case let .began(_, glasses, millilitres, stale):
            if glasses == 1 { return "Your first glass is already counted for today: \(millilitres.formatted()) ml." }
            if glasses > 1 { return "Your first \(glasses) glasses are already counted for today: \(millilitres.formatted()) ml." }
            return stale ? "The glasses you poured in the welcome were on an earlier day, so today starts with an empty jug."
                : "Your jug is ready for the first glass."
        case .welcomeBack(let day):
            return "Your challenge is on day \(day). This account already had it, so it carries on as it was."
        }
    }

    /// How to undo (Today's own button beside +, the same as in scene 2), or what became of the
    /// welcome's choices.
    static func finaleNote(_ finale: WelcomeFlow.Finale) -> String? {
        switch finale {
        case let .began(_, glasses, _, _): glasses > 0 ? "Poured too many? The − button on Today takes a glass back." : nil
        case .welcomeBack: "The choices you just made were not needed, and nothing was added to your challenge."
        }
    }

    static let replayHeadline = "That was the welcome."
    static let replaySentence = "A replay only. No water was logged, and your goals, reminders and start date are as they were."
}
