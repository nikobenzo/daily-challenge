import ChallengeCore
import ChallengeSyncKit
import Foundation
import WidgetKit

/// No account information or credentials enter WidgetKit's cached entries.
struct ChallengeWidgetEntry: TimelineEntry, Sendable {
    enum State: String, Sendable {
        case ready, signedOut, noChallenge, unavailable
        var message: String {
            switch self {
            case .ready: ""
            case .signedOut: "Open Daily Challenge to sign in"
            case .noChallenge: "Open Daily Challenge to set up"
            case .unavailable: "Open Daily Challenge"
            }
        }
    }
    let date: Date
    let state: State
    let summary: Challenge.DailySummary?
    let dayNumber: Int?
    let streak: Int
    let dateLabel: String
    /// Opaque identity for intent-backed controls; nil (read-only) in placeholders and previews.
    var binding: WidgetActionBinding? = nil

    static func derive(_ challenge: Challenge?, at date: Date, state: State = .noChallenge,
                       binding: WidgetActionBinding? = nil) -> Self {
        guard let challenge else {
            return Self(date: date, state: state, summary: nil, dayNumber: nil, streak: 0, dateLabel: "")
        }
        let dates = ChallengeDates(timeZone: challenge.timeZone)
        let day = dates.calendar.startOfDay(for: date)
        let number = dates.calendar.dateComponents([.day], from: challenge.startDate, to: day).day! + 1
        return Self(date: date, state: .ready, summary: challenge.summary(on: date, asOf: date),
                    dayNumber: number > 0 ? number : nil, streak: challenge.streaks(asOf: date).current,
                    dateLabel: dates.label(date, format: "d MMM") + " · " + ChallengeDates.city(challenge.timeZone),
                    binding: binding)
    }

    /// Gallery/placeholder data is always synthetic, even when signed in: a first day under way
    /// (five glasses, two goals ticked), so the gallery shows the jug with water in it and each
    /// kind of mark.
    static func sample(at date: Date) -> Self {
        var challenge = Challenge(ownerID: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!, startDate: date, timeZone: Challenge.legacyTimeZone)
        for action in [Challenge.Action.pour(2_250), .setHabit(.workout, completed: true), .setDiet(.clean)] {
            _ = try? challenge.record(action, on: date, at: date)
        }
        return derive(challenge, at: date)
    }
}

/// Calendar intervals, never 86,400-second arithmetic or device midnight.
enum WidgetDaySchedule {
    static func dates(now: Date, timeZone: TimeZone, days: Int = 3) -> [Date] {
        let calendar = ChallengeDates(timeZone: timeZone).calendar
        var result = [now]
        for _ in 0..<max(1, days) {
            result.append(calendar.dateInterval(of: .day, for: result.last!)!.end)
        }
        return result
    }
}

struct ChallengeWidgetProvider: TimelineProvider {
    private let read: () throws -> (Challenge?, WidgetActionBinding?)
    private let clock: () -> Date

    init(store: PhoneSharedStore? = nil, clock: @escaping () -> Date = Date.init) {
        self.clock = clock
        read = {
            let shared = store ?? .widgetExtension()
            guard let (account, store) = try shared.readActive() else { throw SignedOut() }
            return (store.challenge, account.challengeID.map { WidgetActionBinding(generation: account.generation, challengeID: $0) })
        }
    }
    private struct SignedOut: Error {}

    func entries(now: Date) -> [ChallengeWidgetEntry] {
        do {
            let (challenge, binding) = try read()
            return WidgetDaySchedule.dates(now: now, timeZone: challenge?.timeZone ?? Challenge.legacyTimeZone)
                .map { ChallengeWidgetEntry.derive(challenge, at: $0, binding: binding) }
        } catch {
            return [.derive(nil, at: now, state: error is SignedOut ? .signedOut : .unavailable)]
        }
    }

    func placeholder(in context: Context) -> ChallengeWidgetEntry { .sample(at: clock()) }
    func getSnapshot(in context: Context, completion: @escaping (ChallengeWidgetEntry) -> Void) {
        completion(context.isPreview ? .sample(at: clock()) : entries(now: clock())[0])
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ChallengeWidgetEntry>) -> Void) {
        let now = clock()
        let entries = entries(now: now)
        completion(Timeline(entries: entries, policy: .after(entries.count > 1 ? entries.last!.date : now.addingTimeInterval(900))))
    }
}
