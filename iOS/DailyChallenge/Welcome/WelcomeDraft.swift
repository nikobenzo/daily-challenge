import ChallengeCore
import Foundation

/// A calendar day without a time or a zone, so a chosen start day means the same day wherever
/// "where you live" is set afterwards.
struct WelcomeDay: Codable, Equatable, Sendable {
    var year: Int
    var month: Int
    var day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year; self.month = month; self.day = day
    }

    init(_ date: Date, in calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 2000, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// Noon of the day in the calendar's zone: inside the day on every date, daylight saving included.
    func date(in calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
    }
}

/// The hours of the day the water reminders may use. These are settings the existing reminder
/// feature already has (a start and an end in Me); the welcome only offers three of them.
enum WelcomeHours: String, Codable, CaseIterable, Sendable {
    case early, daytime, late

    var title: String {
        switch self {
        case .early: "Early bird"
        case .daytime: "Daytime"
        case .late: "Night owl"
        }
    }

    var shortTitle: String {
        switch self {
        case .early: "Early"
        case .daytime: "Day"
        case .late: "Late"
        }
    }

    /// Minutes after midnight: 07:00 to 19:00, 09:00 to 21:00 (the feature's own default), 11:00 to 23:00.
    var startMinute: Int {
        switch self {
        case .early: 7 * 60
        case .daytime: 9 * 60
        case .late: 11 * 60
        }
    }

    var endMinute: Int { startMinute + 12 * 60 }

    /// The reminder settings this choice stands for: the given ones with these hours. The interval
    /// stays as it is (90 minutes unless the person changed it in Me).
    func settings(from base: WaterReminderSettings, enabled: Bool) -> WaterReminderSettings {
        var next = base
        next.enabled = enabled
        next.startMinute = startMinute
        next.endMinute = endMinute
        return next
    }

    /// The choice whose hours these settings have, if it is one of the three.
    static func matching(_ settings: WaterReminderSettings) -> WelcomeHours? {
        allCases.first { $0.startMinute == settings.startMinute && $0.endMinute == settings.endMinute }
    }
}

/// One of the four goals beside water as the welcome keeps it: exactly the fields of a
/// `Challenge.Target`, which is what setup starts a challenge with.
struct WelcomeTarget: Codable, Equatable, Sendable {
    var name: String
    var amount: Int?
    var unit: Challenge.TargetUnit?
    var icon: String?

    init(_ target: Challenge.Target) {
        name = target.name; amount = target.amount; unit = target.unit; icon = target.icon
    }

    var target: Challenge.Target { Challenge.Target(name: name, amount: amount, unit: unit, icon: icon) }
}

/// What a person has done and chosen in the welcome so far. The first run keeps it on this iPhone
/// (`WelcomeFlow`) until the challenge starts with it or it is dropped; a replay keeps one in
/// memory only.
struct WelcomeDraft: Codable, Equatable, Sendable {
    static let scenes = 1...6
    /// The most glasses the welcome pours: the day's goal, rounded up to whole glasses (9 of 450 ml).
    static let glassLimit: Int = {
        let water = Challenge.Targets.standard.water
        return Int((Double(water.goal) / Double(water.glass)).rounded(.up))
    }()

    /// The scene showing, 1 to 6. The first run stops at 5: its sixth scene comes after the account.
    var scene = 1
    /// Each tap has its own time. The zone that decides which taps were today is picked later.
    var pours: [Date] = []
    /// The goals changed from the classic five, by slot.
    var picks: [String: WelcomeTarget] = [:]
    var hours = WelcomeHours.daytime
    /// Enabling reminders asks the system immediately. Keep the previous device setting
    /// so abandoning this setup or adopting an existing challenge can undo the change.
    var previousReminders: WaterReminderSettings?
    /// Nil: day 1 is the day the challenge really starts ("Day 1 is today").
    var startDay: WelcomeDay?
    /// Nil: this iPhone's own time zone.
    var timeZoneID: String?
    /// "Start day 1" was tapped: the choices wait for the account and the server check.
    var readyToStart = false
    /// The account step is showing.
    var atAccount = false
    /// The address a confirmation code was sent to, so a relaunch returns to the code screen.
    var confirmingEmail: String?
    /// Once signed in, a pending start can belong only to that account, even across a relaunch.
    var ownerID: UUID?

    init() {}

    /// Tolerant of a draft saved by another version: a missing key takes its default.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        scene = min(5, max(1, try values.decodeIfPresent(Int.self, forKey: .scene) ?? 1))
        pours = Array((try values.decodeIfPresent([Date].self, forKey: .pours) ?? []).prefix(Self.glassLimit))
        picks = (try? values.decodeIfPresent([String: WelcomeTarget].self, forKey: .picks)) ?? [:]
        hours = (try? values.decodeIfPresent(WelcomeHours.self, forKey: .hours)) ?? .daytime
        previousReminders = try values.decodeIfPresent(WaterReminderSettings.self, forKey: .previousReminders)
        startDay = try? values.decodeIfPresent(WelcomeDay.self, forKey: .startDay)
        timeZoneID = try values.decodeIfPresent(String.self, forKey: .timeZoneID)
        readyToStart = try values.decodeIfPresent(Bool.self, forKey: .readyToStart) ?? false
        atAccount = try values.decodeIfPresent(Bool.self, forKey: .atAccount) ?? false
        confirmingEmail = try values.decodeIfPresent(String.self, forKey: .confirmingEmail)
        ownerID = try values.decodeIfPresent(UUID.self, forKey: .ownerID)
    }

    // MARK: Water

    var glasses: Int { pours.count }
    var millilitres: Int { glasses * Challenge.Targets.standard.water.glass }
    var canPour: Bool { glasses < Self.glassLimit }

    // MARK: The five

    /// The targets the challenge starts with: the classic five, with each valid pick in its slot.
    /// Water is always the standard goal and glass.
    var targets: Challenge.Targets {
        var targets = Challenge.Targets.standard
        for slot in Challenge.TargetSlot.allCases {
            if let pick = picks[slot.rawValue]?.target, pick.isValid(for: slot) { targets[slot] = pick }
        }
        return targets
    }

    mutating func pick(_ target: Challenge.Target, for slot: Challenge.TargetSlot) {
        guard target.isValid(for: slot) else { return }
        picks[slot.rawValue] = target == Challenge.Targets.standard[slot] ? nil : WelcomeTarget(target)
    }

    // MARK: Day 1

    /// The zone whose midnights bound the challenge's days: the chosen one, or this iPhone's.
    var timeZone: TimeZone {
        timeZoneID.flatMap(Challenge.canonicalTimeZone) ?? .current
    }

    /// Day 1 as a date in the chosen zone, never after `now`'s day there: setup allows today or earlier.
    func startDate(now: Date) -> Date {
        let calendar = Challenge.calendar(for: timeZone)
        guard let chosen = startDay?.date(in: calendar),
              calendar.startOfDay(for: chosen) < calendar.startOfDay(for: now) else { return now }
        return chosen
    }

    /// True while day 1 is today in the chosen zone.
    func startsToday(now: Date) -> Bool {
        let calendar = Challenge.calendar(for: timeZone)
        return calendar.isDate(startDate(now: now), inSameDayAs: now)
    }

    /// The day number today would have: 1 when day 1 is today.
    func dayNumber(now: Date) -> Int {
        let calendar = Challenge.calendar(for: timeZone)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: startDate(now: now)),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        return max(1, days + 1)
    }

    func poursToday(_ now: Date) -> [Date] {
        let calendar = Challenge.calendar(for: timeZone)
        return pours.filter { calendar.isDate($0, inSameDayAs: now) }
    }
}
