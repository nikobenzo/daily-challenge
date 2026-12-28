#if DEBUG
import ChallengeCore
import ChallengeSyncKit
import Foundation

/// Debug builds only: `-fixture welcome` opens the first-run welcome on offline fixture data, for
/// UI tests and screenshots (docs/ios-welcome.md lists every argument). No configuration,
/// Keychain, network or real notification permission is touched.
///
/// | Argument | Opens |
/// | --- | --- |
/// | `-fixture welcome` | Scene 1 on a signed-out iPhone that was never welcomed |
/// | `-welcome-scene <1…6>` | That scene. 6 is the last scene after a real fixture hand-over (signed in, the challenge started with two glasses, Yoga and an audiobook) |
/// | `-welcome-glasses <n>` | That many glasses poured in scene 2 (2 unless given, from scene 2 on) |
/// | `-welcome-ring <0…4>` | The ring chosen in scene 3 |
/// | `-welcome-reminders on` or `denied` | Scene 4 with the reminders already on, or refused by iOS |
/// | `-welcome-earlier <days>` | Scene 5 with day 1 that many days ago |
/// | `-welcome-account` | The account step after "Start day 1" (add `confirm` for the code screen) |
/// | `-welcome-existing` | The last scene for an account that already had a challenge ("Welcome back") |
/// | `-welcome-replay` | "Play the welcome again" from Me, on the account fixture, at `-welcome-scene` |
/// | `-welcome-suite <name>` | Keeps the welcome's state in that defaults suite, so a relaunch continues it |
/// | `-welcome-signed-in` | The fixture account is signed in and has no challenge: choices waiting in the suite start one |
/// | `-welcome-checking` | Signed in with choices waiting while the server check runs; `-welcome-checking failed` after it failed |
@MainActor enum WelcomeFixtures {
    private static var arguments: [String] { ProcessInfo.processInfo.arguments }

    static func isWelcome(_ arguments: [String]) -> Bool {
        value(after: "-fixture", in: arguments) == "welcome"
    }

    /// `-welcome-ring`: the ring whose alternatives show in scene 3.
    static var focusedRing: Int? {
        guard isWelcome(arguments) else { return nil }
        return value(after: "-welcome-ring", in: arguments).flatMap(Int.init).map { min(4, max(0, $0)) }
    }

    static func app(arguments: [String]) -> PhoneApp? {
        guard isWelcome(arguments) else { return nil }
        let suite = value(after: "-welcome-suite", in: arguments)
        let defaults = UserDefaults(suiteName: suite ?? "fixture-\(UUID().uuidString)")!
        if let appearance = value(after: "-appearance", in: arguments) {
            defaults.set(appearance, forKey: PhoneApp.appearanceKey)
        }
        let scene = value(after: "-welcome-scene", in: arguments).flatMap(Int.init) ?? 1

        if arguments.contains("-welcome-replay") {
            let app = PhoneFixtures.make(.account, defaults: defaults)
            app.welcome.startReplay(scene: scene)
            return app
        }
        if arguments.contains("-welcome-existing") {
            defaults.set(try? JSONEncoder().encode(draft(scene: 5, arguments: arguments, ready: true)), forKey: WelcomeFlow.draftKey)
            return PhoneFixtures.make(.today, defaults: defaults)
        }
        if arguments.contains("-welcome-checking") {
            defaults.set(try? JSONEncoder().encode(draft(scene: 5, arguments: arguments, ready: true)), forKey: WelcomeFlow.draftKey)
            let app = PhoneFixtures.make(.checking, defaults: defaults)
            if value(after: "-welcome-checking", in: arguments) == "failed" {
                Task { await app.tracker.sync(force: true) }
            }
            return app
        }
        if arguments.contains("-welcome-signed-in") || scene >= 6 {
            // Without a suite there are no waiting choices: prepare the ones the last scene shows.
            if defaults.data(forKey: WelcomeFlow.draftKey) == nil, suite == nil {
                defaults.set(try? JSONEncoder().encode(draft(scene: 5, arguments: arguments, ready: true)), forKey: WelcomeFlow.draftKey)
            }
            return PhoneFixtures.make(.setup, defaults: defaults)
        }

        // Signed out and never welcomed.
        let now = PhoneFixtures.now
        let auth = AuthModel(fixtureOwnerID: nil, now: { now })
        let permission: WaterNotificationPermission = value(after: "-welcome-reminders", in: arguments) == "denied" ? .denied : .allowed
        let reminders = WaterReminderController(defaults: defaults, center: WelcomeFixtureNotifications(permission: permission),
                                                wording: .iPhone, policy: .queued, clock: { now })
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("daily-challenge-fixture-\(UUID().uuidString)", isDirectory: true)
        let tracker = TrackerModel(directory: directory, clock: { now })
        // A suite that already holds a welcome continues it; otherwise the scene asked for is prepared.
        if defaults.data(forKey: WelcomeFlow.draftKey) == nil || suite == nil {
            let account = arguments.contains("-welcome-account")
            if scene > 1 || account {
                var prepared = draft(scene: account ? 5 : scene, arguments: arguments, ready: account)
                prepared.atAccount = account
                if value(after: "-welcome-account", in: arguments) == "confirm" {
                    prepared.confirmingEmail = "sam@example.com"
                }
                defaults.set(try? JSONEncoder().encode(prepared), forKey: WelcomeFlow.draftKey)
            }
            if value(after: "-welcome-reminders", in: arguments) != nil {
                reminders.update(WaterReminderSettings(enabled: true))
            }
        }
        let app = PhoneApp(auth: auth, tracker: tracker, reminders: reminders, defaults: defaults, schedulesRefresh: false)
        tracker.activate(ownerID: nil)
        app.welcome.clock = { now }
        return app
    }

    /// A believable welcome up to `scene`: glasses from scene 2 on, two changed goals from scene 3 on.
    private static func draft(scene: Int, arguments: [String], ready: Bool) -> WelcomeDraft {
        var draft = WelcomeDraft()
        draft.scene = min(5, max(1, scene))
        draft.timeZoneID = PhoneFixtures.zone.identifier
        if scene >= 2 {
            let glasses = value(after: "-welcome-glasses", in: arguments).flatMap(Int.init) ?? 2
            draft.pours = Array(repeating: PhoneFixtures.now, count: min(WelcomeDraft.glassLimit, max(0, glasses)))
        }
        if scene >= 4 || ready {
            if let yoga = GoalWords.presets(.walk).first(where: { $0.name == "Yoga" }) { draft.pick(yoga.target, for: .walk) }
            if let book = GoalWords.presets(.bibleReading).first(where: { $0.name == "Audiobook" }) {
                draft.pick(book.target, for: .bibleReading)
            }
        }
        if let days = value(after: "-welcome-earlier", in: arguments).flatMap(Int.init), days > 0 {
            let calendar = Challenge.calendar(for: PhoneFixtures.zone)
            if let earlier = calendar.date(byAdding: .day, value: -days, to: PhoneFixtures.now) {
                draft.startDay = WelcomeDay(earlier, in: calendar)
            }
        }
        draft.readyToStart = ready
        return draft
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }
}

/// Answers the permission request with a fixed answer and keeps nothing: no real prompt.
@MainActor final class WelcomeFixtureNotifications: WaterNotificationCenter {
    let answer: WaterNotificationPermission
    private var asked = false

    init(permission: WaterNotificationPermission) { answer = permission }

    func permission() async -> WaterNotificationPermission { asked || answer == .allowed ? answer : .notDetermined }
    func requestPermission() async throws { asked = true }
    func cancel() {}
    func schedule(at date: Date, timeZone: TimeZone) async throws {}
}
#endif
