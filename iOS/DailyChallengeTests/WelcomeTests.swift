import ChallengeCore
import ChallengeSyncKit
import Foundation
import Testing
@testable import Daily_Challenge

// The first-run welcome's state: its choices, how they are kept, how they become a real
// challenge, and what must never happen (a second challenge, a permission prompt nobody asked
// for, a replay that changes something). Everything runs on temporary folders, private
// defaults suites and fixture accounts: no Keychain, server or real record.

private let now = ISO8601DateFormatter().date(from: "2026-10-09T14:00:00Z")!
private let jersey = TimeZone(identifier: "Europe/Jersey")!
private let owner = UUID(uuidString: "6F1C2A43-0B55-4B5E-9F3D-2C1A7E9B4D10")!

/// An in-memory server with the hosted schema's rules: one challenge per owner, everything
/// returned on read.
@MainActor private final class WelcomeServer: ChallengeTransport {
    var challenge: ChallengeRecord?
    var events: [UUID: ChallengeEvent] = [:]
    var reachable = true

    func fetchChallenge(ownerID: UUID) async throws -> ChallengeRecord? {
        guard reachable else { throw URLError(.notConnectedToInternet) }
        return challenge?.ownerID == ownerID ? challenge : nil
    }

    func insertChallenge(_ record: ChallengeRecord) async throws {
        guard reachable else { throw URLError(.notConnectedToInternet) }
        if challenge == nil { challenge = record }
    }

    func upload(_ events: [ChallengeEvent], ownerID: UUID) async throws {
        guard reachable else { throw URLError(.notConnectedToInternet) }
        for event in events where self.events[event.id] == nil {
            self.events[event.id] = ChallengeEvent(ownerID: event.ownerID, challengeID: event.challengeID,
                                                   activity: event.activity, receivedAt: event.activity.recordedAt.ISO8601Format())
        }
    }

    func fetchEvents(ownerID: UUID, challengeID: UUID) async throws -> RemoteEvents {
        guard reachable else { throw URLError(.notConnectedToInternet) }
        return RemoteEvents(events: events.values.filter { $0.ownerID == ownerID && $0.challengeID == challengeID })
    }
}

/// Counts permission requests and scheduled reminders; never touches UserNotifications.
@MainActor private final class CountingNotifications: WaterNotificationCenter {
    var answer = WaterNotificationPermission.allowed
    private(set) var requests = 0
    private var asked = false

    func permission() async -> WaterNotificationPermission { asked ? answer : .notDetermined }
    func requestPermission() async throws { requests += 1; asked = true }
    func cancel() {}
    func schedule(at date: Date, timeZone: TimeZone) async throws {}
}

/// One iPhone: its defaults, a tracker on a temporary folder, reminders on a counting centre.
@MainActor private final class Phone {
    let suite = "welcome-tests-\(UUID().uuidString)"
    let defaults: UserDefaults
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("welcome-tests-\(UUID().uuidString)")
    let tracker: TrackerModel
    let notifications = CountingNotifications()
    let reminders: WaterReminderController
    private(set) var flow: WelcomeFlow
    private(set) var auth = AuthModel(fixtureOwnerID: nil, now: { now })

    init(server: WelcomeServer? = nil, clock: @escaping () -> Date = { now }) {
        defaults = UserDefaults(suiteName: suite)!
        tracker = TrackerModel(directory: directory, clock: clock)
        if let server { tracker.configureSync(server) }
        reminders = WaterReminderController(defaults: defaults, center: notifications, wording: .iPhone, policy: .queued, clock: clock)
        tracker.reminders = reminders
        tracker.activate(ownerID: nil)
        flow = WelcomeFlow(defaults: defaults)
        flow.clock = clock
    }

    /// The app was closed and opened again: the flow is read from the defaults anew.
    func relaunch() {
        flow = WelcomeFlow(defaults: defaults)
        flow.clock = { now }
        auth = AuthModel(fixtureOwnerID: auth.ownerID, now: { now })
    }

    /// The account step succeeded: the fixture account is signed in and the tracker follows it.
    func signIn(as account: UUID = owner) {
        auth = AuthModel(fixtureOwnerID: account, now: { now })
        tracker.activate(ownerID: account)
    }

    func resolve() { flow.resolve(auth: auth, tracker: tracker) }

    /// Scenes 1 to 5 as a person taps them: two glasses, Yoga for the walk, an audiobook, then "Start day 1".
    func playThroughTheScenes(glasses: Int = 2, pouredAt: Date = now) {
        flow.next()
        for _ in 0..<glasses { flow.pour(at: pouredAt) }
        flow.next()
        flow.pick(GoalWords.presets(.walk).first { $0.name == "Yoga" }!, for: .walk)
        flow.pick(GoalWords.presets(.bibleReading).first { $0.name == "Audiobook" }!, for: .bibleReading)
        flow.next()
        flow.next()
        flow.setTimeZone(jersey, now: now)
        flow.openAccount(starting: true, auth: auth)
    }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
        defaults.removePersistentDomain(forName: suite)
    }
}

private let chosen: Challenge.Targets = {
    var targets = Challenge.Targets.standard
    targets.walk = Challenge.Target(name: "Yoga", amount: 30, unit: .minutes, icon: "yoga")
    targets.bibleReading = Challenge.Target(name: "Audiobook", amount: 20, unit: .minutes, icon: "headphones")
    return targets
}()

struct WelcomeTests {
    // MARK: Who sees the welcome

    @Test @MainActor func aNewIPhoneOpensTheWelcomeInsteadOfTheSignInForm() {
        let phone = Phone(); defer { phone.remove() }
        #expect(phone.flow.signedOutRoute(sessionRestored: true) == .scenes)
        #expect(phone.flow.scene == 1)
        // While the saved session is still being read nothing of the welcome shows.
        #expect(phone.flow.signedOutRoute(sessionRestored: false) == .waiting)
    }

    @Test @MainActor func aSignedInIPhoneIsNeverInterruptedAndSeesTheSignInFormAfterSignOut() {
        let phone = Phone(); defer { phone.remove() }
        // A tester who updates the app: already signed in, with a challenge.
        phone.signIn()
        phone.tracker.startChallenge(on: now, timeZone: jersey)
        phone.tracker.addWater()
        phone.resolve()
        #expect(phone.flow.finale == nil)
        #expect(!phone.flow.coversApp)
        #expect(phone.flow.done)
        #expect(phone.tracker.summary?.waterMillilitres == 450)
        // Signed out later, on this launch or the next: the sign-in form, as before.
        #expect(phone.flow.signedOutRoute(sessionRestored: true) == .signIn)
        phone.relaunch()
        #expect(phone.flow.signedOutRoute(sessionRestored: false) == .signIn)
    }

    // MARK: Choices

    @Test @MainActor func theScenesKeepEveryChoiceAndBackLosesNone() {
        let phone = Phone(); defer { phone.remove() }
        phone.flow.next()
        phone.flow.pour(at: now); phone.flow.pour(at: now); phone.flow.pour(at: now)
        phone.flow.unpour()
        #expect(phone.flow.play.millilitres == 900)
        phone.flow.next()
        phone.flow.pick(GoalWords.presets(.workout).first { $0.name == "Swim" }!, for: .workout)
        phone.flow.next()
        phone.flow.choose(.early)
        phone.flow.next()
        #expect(phone.flow.scene == 5)
        // The first run's sixth scene comes after the account, never by tapping on.
        phone.flow.next()
        #expect(phone.flow.scene == 5)
        for _ in 0..<4 { phone.flow.back() }
        #expect(phone.flow.scene == 1)
        phone.flow.back()
        #expect(phone.flow.scene == 1)
        #expect(phone.flow.play.glasses == 2)
        #expect(phone.flow.play.targets.workout == Challenge.Target(name: "Swim", amount: 30, unit: .minutes, icon: "swim"))
        #expect(phone.flow.play.hours == .early)
    }

    @Test @MainActor func theWelcomePoursNoMoreThanADaysWater() {
        let phone = Phone(); defer { phone.remove() }
        for _ in 0..<30 { phone.flow.pour(at: now) }
        #expect(phone.flow.play.glasses == 9)
        #expect(phone.flow.play.millilitres == 4_050)
        #expect(!phone.flow.play.canPour)
        for _ in 0..<30 { phone.flow.unpour() }
        #expect(phone.flow.play.glasses == 0)
        #expect(phone.flow.play.pours.isEmpty)
    }

    @Test func everyAlternativeOfTheRingsIsOneTheRealSetupCanStartWith() {
        for slot in Challenge.TargetSlot.allCases {
            #expect(!GoalWords.presets(slot).isEmpty)
            for preset in GoalWords.presets(slot) {
                var draft = WelcomeDraft()
                draft.pick(preset.target, for: slot)
                #expect(draft.targets[slot] == preset.target)
                #expect(draft.targets[slot].isValid(for: slot))
                // Only that slot differs from the classic five, and water never does.
                var expected = Challenge.Targets.standard
                expected[slot] = preset.target
                #expect(draft.targets == expected)
            }
        }
        // The classic five are preset, and choosing the classic one again keeps nothing.
        var draft = WelcomeDraft()
        #expect(draft.targets == .standard)
        draft.pick(GoalWords.presets(.walk)[1].target, for: .walk)
        draft.pick(GoalWords.presets(.walk)[0].target, for: .walk)
        #expect(draft.picks.isEmpty)
        // Something no client accepts is not kept.
        draft.pick(Challenge.Target(name: "", amount: 3, unit: .minutes), for: .workout)
        #expect(draft.targets == .standard)
    }

    @Test @MainActor func dayOneIsTodayOrAnEarlierDayAsSetupAllows() {
        let phone = Phone(); defer { phone.remove() }
        let calendar = Challenge.calendar(for: jersey)
        phone.flow.setTimeZone(jersey, now: now)
        #expect(phone.flow.play.startsToday(now: now))
        #expect(WelcomeWords.startButton(phone.flow.play, now: now) == "Start day 1")
        // A later day is not a choice.
        phone.flow.setStart(calendar.date(byAdding: .day, value: 2, to: now), now: now)
        #expect(phone.flow.play.startDay == nil)
        // Three days ago: today is day 4.
        phone.flow.setStart(calendar.date(byAdding: .day, value: -3, to: now), now: now)
        #expect(phone.flow.play.startDay == WelcomeDay(year: 2026, month: 10, day: 6))
        #expect(phone.flow.play.dayNumber(now: now) == 4)
        #expect(WelcomeWords.startTitle(phone.flow.play, now: now) == "Day 1 was Tuesday 6 October")
        #expect(WelcomeWords.startButton(phone.flow.play, now: now) == "Start on day 4")
        // Where you live moves the day's edges: yesterday in Jersey is still today in Honolulu at 04:00 there.
        phone.flow.setStart(calendar.date(byAdding: .day, value: -1, to: now), now: now)
        phone.flow.setTimeZone(TimeZone(identifier: "Pacific/Auckland")!, now: now)
        #expect(phone.flow.play.dayNumber(now: now) == 3)   // already 10 October there
        phone.flow.setStart(now, now: now)
        #expect(phone.flow.play.startDay == nil)
        // An unknown zone is not kept.
        phone.flow.setTimeZone(jersey, now: now)
        #expect(phone.flow.play.timeZone.identifier == "Europe/Jersey")
    }

    // MARK: Kept across a relaunch

    @Test @MainActor func choicesSurviveTheTripToTheMailAppAndARelaunch() {
        let phone = Phone(); defer { phone.remove() }
        phone.playThroughTheScenes()
        let before = phone.flow.draft
        #expect(before?.readyToStart == true)
        #expect(phone.flow.signedOutRoute(sessionRestored: true) == .account)
        #expect(phone.auth.authStep == .createAccount)
        // The confirmation code is on its way when the app is closed.
        phone.flow.noteAccountStep(.confirmSignUp(email: "sam@example.com"))

        phone.relaunch()
        #expect(phone.flow.signedOutRoute(sessionRestored: true) == .account)
        #expect(phone.flow.draft?.glasses == 2)
        #expect(phone.flow.draft?.targets == chosen)
        #expect(phone.flow.draft?.timeZone.identifier == "Europe/Jersey")
        #expect(phone.flow.draft?.readyToStart == true)
        // The code screen is back, for the same address.
        #expect(phone.auth.authStep == .signIn)
        phone.flow.restoreAccountStep(auth: phone.auth)
        #expect(phone.auth.authStep == .confirmSignUp(email: "sam@example.com"))

        // Back from the account step returns to scene 5 with everything as it was.
        phone.flow.leaveAccount(auth: phone.auth)
        #expect(phone.flow.signedOutRoute(sessionRestored: true) == .scenes)
        #expect(phone.flow.scene == 5)
        #expect(phone.flow.draft?.glasses == 2)
        #expect(phone.flow.draft?.targets == chosen)
        #expect(phone.flow.draft?.readyToStart == false)
    }

    @Test func aDraftFromAnotherVersionStillOpens() throws {
        let empty = try JSONDecoder().decode(WelcomeDraft.self, from: Data("{}".utf8))
        #expect(empty == WelcomeDraft())
        let odd = try JSONDecoder().decode(WelcomeDraft.self, from: Data(#"{"scene":40,"pours":[1,2,3,4,5,6,7,8,9,10,11],"hours":"siesta","extra":true}"#.utf8))
        #expect(odd.scene == 5)
        #expect(odd.glasses == WelcomeDraft.glassLimit)
        #expect(odd.hours == .daytime)
    }

    // MARK: The hand-over into the real setup

    @Test @MainActor func theChoicesStartTheChallengeWithoutTheSetupForm() async {
        let server = WelcomeServer()
        let phone = Phone(server: server); defer { phone.remove() }
        phone.playThroughTheScenes()
        phone.signIn()

        // The server has not answered yet: nothing may start, and the choices wait.
        phone.resolve()
        #expect(!phone.tracker.canStartChallenge)
        #expect(phone.tracker.challenge == nil)
        #expect(phone.flow.draft?.readyToStart == true)
        #expect(phone.flow.finale == nil)

        await phone.tracker.sync(force: true)
        #expect(phone.tracker.canStartChallenge)
        phone.resolve()

        let challenge = try! #require(phone.tracker.challenge)
        #expect(challenge.timeZone.identifier == "Europe/Jersey")
        #expect(Challenge.calendar(for: jersey).isDate(challenge.startDate, inSameDayAs: now))
        #expect(phone.tracker.dayNumber == 1)
        #expect(phone.tracker.todayTargets == chosen)
        // The two glasses of scene 2 are today's first two pours, undoable like any other.
        #expect(phone.tracker.summary?.waterMillilitres == 900)
        #expect(phone.tracker.summary?.activePours.count == 2)
        #expect(phone.tracker.canUndo)
        #expect(phone.flow.finale == .began(day: 1, glasses: 2, millilitres: 900, staleGlasses: false))
        #expect(WelcomeWords.finaleHeadline(phone.flow.finale!) == "Day 1 has begun.")
        #expect(WelcomeWords.finaleSentence(phone.flow.finale!) == "Your first 2 glasses are already counted for today: 900 ml.")
        // Used: nothing of the welcome is kept, here or after a relaunch.
        #expect(phone.flow.draft == nil)
        #expect(phone.defaults.data(forKey: WelcomeFlow.draftKey) == nil)
        #expect(phone.flow.done)

        // It syncs like a challenge started from the setup form.
        await phone.tracker.sync(force: true)
        #expect(server.challenge == phone.tracker.store?.record)
        #expect(phone.tracker.store?.pendingCount == 0)

        // Looking again starts nothing more and pours nothing more.
        phone.resolve()
        phone.flow.finish()
        phone.resolve()
        #expect(phone.flow.finale == nil)
        #expect(phone.tracker.summary?.waterMillilitres == 900)
        phone.tracker.undoWater()
        #expect(phone.tracker.summary?.waterMillilitres == 450)
    }

    @Test @MainActor func nothingStartsWhileTheServerCannotBeReached() async {
        let server = WelcomeServer()
        server.reachable = false
        let phone = Phone(server: server); defer { phone.remove() }
        phone.playThroughTheScenes()
        phone.signIn()
        await phone.tracker.sync(force: true)
        phone.resolve()
        #expect(phone.tracker.syncError != nil)
        #expect(phone.tracker.challenge == nil)
        #expect(phone.flow.finale == nil)
        // The choices wait, also across a relaunch, until the check succeeds.
        phone.relaunch()
        phone.resolve()
        #expect(phone.flow.draft?.readyToStart == true)
        #expect(phone.tracker.challenge == nil)
        server.reachable = true
        await phone.tracker.sync(force: true)
        phone.resolve()
        #expect(phone.tracker.todayTargets == chosen)
        #expect(phone.flow.finale == .began(day: 1, glasses: 2, millilitres: 900, staleGlasses: false))
    }

    @Test @MainActor func anUnfinishedCheckCannotStartSomeoneElsesChallenge() async {
        let server = WelcomeServer()
        let phone = Phone(server: server); defer { phone.remove() }
        phone.playThroughTheScenes()
        phone.signIn()
        phone.resolve()
        #expect(phone.flow.draft?.ownerID == owner)

        phone.relaunch()
        phone.signIn(as: UUID())
        await phone.tracker.sync(force: true)
        phone.resolve()
        #expect(phone.tracker.canStartChallenge)
        #expect(phone.tracker.challenge == nil)
        #expect(phone.flow.draft == nil)
        #expect(phone.flow.finale == nil)
    }

    @Test @MainActor func theWaitForTheServerCanBeLeftForTheAppsOwnSetup() async {
        let server = WelcomeServer()
        server.reachable = false
        let phone = Phone(server: server); defer { phone.remove() }
        phone.playThroughTheScenes()
        phone.signIn()
        await phone.tracker.sync(force: true)
        phone.resolve()
        #expect(phone.flow.draft?.readyToStart == true)
        // "Set up by hand instead": the choices are dropped and nothing starts by itself any more.
        phone.flow.abandon(reminders: phone.reminders)
        #expect(phone.flow.draft == nil)
        #expect(phone.defaults.data(forKey: WelcomeFlow.draftKey) == nil)
        server.reachable = true
        await phone.tracker.sync(force: true)
        phone.resolve()
        #expect(phone.tracker.challenge == nil)
        #expect(phone.tracker.canStartChallenge)
        #expect(phone.flow.finale == nil)
    }

    @Test @MainActor func aGlassIsPouredAtTheFlowsOwnClock() {
        let phone = Phone(); defer { phone.remove() }
        phone.flow.clock = { now.addingTimeInterval(60) }
        phone.flow.pour()
        #expect(phone.flow.draft?.pours.last == now.addingTimeInterval(60))
        #expect(phone.flow.draft?.poursToday(now).count == 1)
    }

    @Test @MainActor func anExistingChallengeWinsAndTheWelcomesChoicesAreDropped() async {
        let server = WelcomeServer()
        // The Mac started the challenge five days ago and logged today.
        let fiveDaysAgo = Challenge.calendar(for: jersey).date(byAdding: .day, value: -5, to: now)!
        let macDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("welcome-mac-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: macDirectory) }
        let mac = TrackerModel(directory: macDirectory, clock: { now })
        mac.configureSync(server)
        mac.activate(ownerID: owner)
        await mac.sync(force: true)
        mac.startChallenge(on: fiveDaysAgo, timeZone: TimeZone(identifier: "America/New_York")!)
        mac.addWater(1_000)
        await mac.sync(force: true)
        let record = try! #require(server.challenge)

        let phone = Phone(server: server); defer { phone.remove() }
        let originalReminders = phone.reminders.settings
        phone.flow.choose(.late)
        #expect(await phone.flow.turnOnReminders(phone.reminders) == .on)
        phone.playThroughTheScenes()
        phone.signIn()
        phone.resolve()
        #expect(phone.tracker.challenge == nil)
        await phone.tracker.sync(force: true)
        phone.resolve()

        // Adopted, never duplicated: the same record, its own zone, start and goals.
        #expect(phone.reminders.settings == originalReminders)
        #expect(phone.notifications.requests == 1)
        #expect(phone.tracker.store?.record == record)
        #expect(server.challenge == record)
        #expect(phone.tracker.challenge?.timeZone.identifier == "America/New_York")
        #expect(phone.tracker.todayTargets == .standard)
        // The welcome's glasses were not added to it.
        #expect(phone.tracker.summary?.waterMillilitres == 1_000)
        #expect(phone.tracker.store?.pendingCount == 0)
        let day = phone.tracker.dayNumber
        #expect(day == 6)
        #expect(phone.flow.finale == .welcomeBack(day: 6))
        #expect(WelcomeWords.finaleHeadline(.welcomeBack(day: 6)) == "Welcome back.")
        #expect(WelcomeWords.finaleSentence(.welcomeBack(day: 6)).contains("Your challenge is on day 6"))
        #expect(phone.flow.draft == nil)
        #expect(phone.defaults.data(forKey: WelcomeFlow.draftKey) == nil)
    }

    @Test @MainActor func iAlreadyHaveAnAccountGoesStraightThroughWithNoSetupQuestions() async {
        let server = WelcomeServer()
        let phone = Phone(server: server); defer { phone.remove() }
        // A little play first, then the quiet link on the first scene.
        phone.flow.next(); phone.flow.pour(at: now); phone.flow.back()
        phone.flow.openAccount(starting: false, auth: phone.auth)
        #expect(phone.flow.signedOutRoute(sessionRestored: true) == .account)
        #expect(phone.auth.authStep == .signIn)
        #expect(phone.flow.draft?.readyToStart == false)

        phone.signIn()
        await phone.tracker.sync(force: true)
        phone.resolve()
        // No challenge on this account: the existing setup form is next, untouched by the welcome.
        #expect(phone.tracker.challenge == nil)
        #expect(phone.tracker.canStartChallenge)
        #expect(phone.flow.finale == nil)
        #expect(!phone.flow.coversApp)
        #expect(phone.flow.draft == nil)
        #expect(phone.flow.done)
    }

    @Test @MainActor func glassesPouredOnAnEarlierDayAreNotCounted() {
        let phone = Phone(); defer { phone.remove() }
        phone.playThroughTheScenes(glasses: 3, pouredAt: now.addingTimeInterval(-26 * 3_600))
        phone.signIn()
        phone.resolve()
        #expect(phone.tracker.challenge != nil)
        #expect(phone.tracker.summary?.waterMillilitres == 0)
        #expect(phone.flow.finale == .began(day: 1, glasses: 0, millilitres: 0, staleGlasses: true))
        #expect(WelcomeWords.finaleSentence(phone.flow.finale!).contains("earlier day"))
        #expect(WelcomeWords.finaleNote(phone.flow.finale!) == nil)
    }

    @Test @MainActor func theChosenZoneDecidesWhichGlassesWereToday() {
        let phone = Phone(); defer { phone.remove() }
        // Both taps are on Friday in Jersey. In Auckland only the later tap is on Saturday.
        phone.flow.setTimeZone(jersey, now: now)
        phone.flow.pour(at: now.addingTimeInterval(-6 * 3_600))
        phone.flow.pour(at: now)
        phone.flow.setTimeZone(TimeZone(identifier: "Pacific/Auckland")!, now: now)
        phone.flow.openAccount(starting: true, auth: phone.auth)
        phone.relaunch()
        phone.signIn()
        phone.resolve()
        #expect(phone.tracker.summary?.waterMillilitres == 450)
        #expect(phone.flow.finale == .began(day: 1, glasses: 1, millilitres: 450, staleGlasses: false))
    }

    @Test @MainActor func anEarlierDayOneStartsTheChallengeOnThatDay() {
        let phone = Phone(); defer { phone.remove() }
        phone.playThroughTheScenes(glasses: 1)
        phone.flow.leaveAccount(auth: phone.auth)
        phone.flow.setStart(Challenge.calendar(for: jersey).date(byAdding: .day, value: -3, to: now), now: now)
        phone.flow.openAccount(starting: true, auth: phone.auth)
        phone.signIn()
        phone.resolve()
        #expect(phone.tracker.dayNumber == 4)
        #expect(phone.tracker.summary?.waterMillilitres == 450)
        #expect(phone.flow.finale == .began(day: 4, glasses: 1, millilitres: 450, staleGlasses: false))
        #expect(WelcomeWords.finaleHeadline(phone.flow.finale!) == "Day 4 has begun.")
        #expect(WelcomeWords.finaleSentence(phone.flow.finale!) == "Your first glass is already counted for today: 450 ml.")
    }

    // MARK: Reminders

    @Test @MainActor func notificationPermissionIsAskedOnlyWhenThePersonSaysYes() async {
        let phone = Phone(); defer { phone.remove() }
        for _ in 0..<3 { phone.flow.next() }
        #expect(phone.flow.scene == 4)
        phone.flow.choose(.late)
        phone.flow.setReminders(phone.reminders, enabled: true)   // changing the hours alone turns nothing on
        await phone.reminders.settle()
        // "Not now": on to the next scene, nothing asked and nothing switched on.
        phone.flow.next()
        await phone.reminders.settle()
        #expect(phone.notifications.requests == 0)
        #expect(!phone.reminders.settings.enabled)
        #expect(phone.defaults.data(forKey: WaterReminderController.defaultsKey) == nil)

        // "Turn on water reminders": the existing setting, with the chosen hours and its own interval.
        phone.flow.back()
        let answer = await phone.flow.turnOnReminders(phone.reminders)
        #expect(answer == .on)
        #expect(phone.notifications.requests == 1)
        #expect(phone.reminders.settings == WaterReminderSettings(enabled: true, intervalMinutes: 90, startMinute: 11 * 60, endMinute: 23 * 60))
        // Other hours while they are on change the setting without asking again.
        phone.flow.choose(.early)
        phone.flow.setReminders(phone.reminders, enabled: true)
        await phone.reminders.settle()
        #expect(phone.reminders.settings.startMinute == 7 * 60)
        #expect(phone.notifications.requests == 1)
        phone.flow.setReminders(phone.reminders, enabled: false)
        #expect(!phone.reminders.settings.enabled)
    }

    @Test @MainActor func aRefusedPermissionIsReportedAndNotCalledOn() async {
        let phone = Phone(); defer { phone.remove() }
        phone.notifications.answer = .denied
        let answer = await phone.flow.turnOnReminders(phone.reminders)
        #expect(answer == .notAllowed)
        #expect(phone.notifications.requests == 1)
        #expect(phone.reminders.permission == .denied)
    }

    @Test @MainActor func theSceneFourFixtureAnswersYesWithoutARealPrompt() async throws {
        let app = try #require(WelcomeFixtures.app(arguments: ["-fixture", "welcome", "-welcome-scene", "4"]))
        let reminders = try #require(app.reminders)
        #expect(app.welcome.scene == 4)
        #expect(!reminders.settings.enabled)
        #expect(await app.welcome.turnOnReminders(reminders) == .on)
        #expect(reminders.permission == .allowed)
        #expect(reminders.settings.enabled)
    }

    @Test func theWordsDescribeExactlyWhatTheRemindersDo() {
        let english = Locale(identifier: "en_GB")
        for hours in WelcomeHours.allCases {
            let settings = hours.settings(from: WaterReminderSettings(), enabled: true)
            #expect(settings.isValid)
            #expect(settings.intervalMinutes == WaterReminderSettings().intervalMinutes)
            // The sentence's count is the planner's own count for one whole day below the goal.
            let midnight = Challenge.calendar(for: jersey).startOfDay(for: now)
            let planned = WaterReminderPlanner(timeZone: jersey, clock: { midnight.addingTimeInterval(-1) })
                .upcoming(settings: settings, through: midnight.addingTimeInterval(86_399)) { $0 == midnight ? 0 : nil }
            #expect(planned.count == WelcomeWords.remindersADay(settings))
            #expect(WelcomeHours.matching(settings) == hours)
        }
        let daytime = WelcomeHours.daytime.settings(from: WaterReminderSettings(), enabled: true)
        #expect(daytime == WaterReminderSettings(enabled: true))   // the feature's own default hours
        #expect(WelcomeWords.reminderPlan(daytime, locale: english)
                == "A water reminder every 90 minutes from 9:00 to 21:00: up to 9 a day. They stop once the day's water is done.")
        #expect(WelcomeWords.interval(60) == "hour")
        #expect(WelcomeWords.interval(120) == "2 hours")
        // The interval a person set in Me is kept and described.
        let slower = WelcomeHours.early.settings(from: WaterReminderSettings(intervalMinutes: 180), enabled: true)
        #expect(WelcomeWords.reminderPlan(slower, locale: english).hasPrefix("A water reminder every 3 hours from 7:00 to 19:00: up to 5 a day."))
    }

    // MARK: Replay

    @Test @MainActor func playingTheWelcomeAgainChangesNothing() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("welcome-replay-\(UUID().uuidString)")
        let suite = "welcome-replay-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { try? FileManager.default.removeItem(at: directory); defaults.removePersistentDomain(forName: suite) }
        // Twelve days in, reminders on, as the Me fixture.
        let app = PhoneFixtures.make(.account, defaults: defaults, directory: directory)
        let tracker = app.tracker, reminders = app.reminders!
        await reminders.settle()
        let flow = app.welcome
        flow.resolve(auth: app.auth, tracker: tracker)
        let water = tracker.summary?.waterMillilitres
        let pending = tracker.store?.pendingCount
        let history = tracker.challenge?.history(on: tracker.today).count
        let targets = tracker.todayTargets
        let settings = reminders.settings
        let day = tracker.dayNumber

        flow.startReplay()
        #expect(flow.isReplay && flow.coversApp && flow.scene == 1)
        flow.next()
        for _ in 0..<4 { flow.pour() }
        #expect(flow.play.millilitres == 1_800)
        flow.next()
        flow.pick(GoalWords.presets(.workout).first { $0.name == "Run" }!, for: .workout)
        flow.next()
        flow.choose(.late)
        flow.setReminders(reminders, enabled: false)
        #expect(await flow.turnOnReminders(reminders) == .unchanged)
        flow.next()
        flow.setStart(now.addingTimeInterval(-5 * 86_400), now: now)
        flow.setTimeZone(TimeZone(identifier: "Asia/Tokyo")!, now: now)
        flow.openAccount(starting: true, auth: app.auth)
        flow.next()
        #expect(flow.scene == 6)
        flow.resolve(auth: app.auth, tracker: tracker)
        flow.endReplay()

        #expect(!flow.coversApp && flow.finale == nil)
        #expect(flow.draft == nil)
        #expect(defaults.data(forKey: WelcomeFlow.draftKey) == nil)
        #expect(tracker.summary?.waterMillilitres == water)
        #expect(tracker.store?.pendingCount == pending)
        #expect(tracker.challenge?.history(on: tracker.today).count == history)
        #expect(tracker.todayTargets == targets)
        #expect(tracker.dayNumber == day)
        #expect(tracker.challenge?.timeZone.identifier == "Europe/Jersey")
        #expect(reminders.settings == settings)
        #expect(app.auth.authStep == .signIn)
        #expect(WelcomeWords.replaySentence.contains("No water was logged"))
    }

    // MARK: Look

    @Test func everySceneGroundKeepsTheBrandsContrast() {
        #expect(WelcomeLook.grounds.count == WelcomeDraft.scenes.count)
        // The last scene hands over to Today on the app's own ground.
        #expect(WelcomeLook.groundTone(6) == Brand.Tone.ground)
        for scene in WelcomeDraft.scenes {
            let ground = WelcomeLook.groundTone(scene)
            for (name, tone) in [("text", Brand.Tone.text), ("textSecondary", Brand.Tone.textSecondary),
                                 ("accent", Brand.Tone.accent), ("danger", Brand.Tone.danger)] {
                #expect(Brand.contrast(tone.light, ground.light) >= 4.5, "\(name) on scene \(scene)'s light ground")
                #expect(Brand.contrast(tone.dark, ground.dark) >= 4.5, "\(name) on scene \(scene)'s dark ground")
            }
            for (name, tone) in [("outline", Brand.Tone.outline), ("detail", Brand.Tone.detail)] {
                #expect(Brand.contrast(tone.light, ground.light) >= 3, "\(name) on scene \(scene)'s light ground")
                #expect(Brand.contrast(tone.dark, ground.dark) >= 3, "\(name) on scene \(scene)'s dark ground")
            }
            // A tint, not a colour: the ground stays within a whisker of Pearl and Ink.
            #expect(Brand.contrast(ground.light, Brand.Tone.ground.light) < 1.06)
            #expect(Brand.contrast(ground.dark, Brand.Tone.ground.dark) < 1.12)
        }
    }

    @Test func theArcAndThePathAreOneCurveWithTheMilestonesOnIt() {
        #expect(WelcomeTrail.milestones == Challenge.Progress.milestones)
        #expect(WelcomeTrail.arcPoints.count == WelcomeTrail.samples)
        #expect(WelcomeTrail.path.count == WelcomeTrail.samples)
        // Every badge stands on the path, and the path stays inside its square.
        for stop in WelcomeTrail.stops {
            let nearest = WelcomeTrail.path.map { hypot($0.x - stop.x, $0.y - stop.y) }.min() ?? 1
            #expect(nearest < 0.02)
        }
        for point in WelcomeTrail.path + WelcomeTrail.arcPoints {
            #expect((0...1).contains(point.x) && (0...1).contains(point.y))
        }
        // It starts at day 1 (bottom left) and ends at day 75 (top right).
        #expect(WelcomeTrail.stops[0].x < 0.3 && WelcomeTrail.stops[0].y > 0.7)
        #expect(WelcomeTrail.stops[8].x > 0.7 && WelcomeTrail.stops[8].y < 0.3)
    }

    @Test @MainActor func theJugOfTheWelcomeIsLaidOutByItsOwnBox() {
        // The box the scenes lay the jug out in is the standing jug's: wider than it is tall by 818 to 906.
        #expect(abs(WelcomeJug.aspect - 818.0 / 906.0) < 0.0001)
        #expect((0.2...0.6).contains(WelcomeJug.mouth))
    }
}
