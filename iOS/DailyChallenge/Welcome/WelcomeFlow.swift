import ChallengeCore
import ChallengeSyncKit
import Foundation
import Observation

/// The first-run welcome: where a person is in it, what they chose, and how those choices become
/// a real challenge (docs/ios-welcome.md).
///
/// It decides nothing about accounts or sync. An account is still required, the server is still
/// checked before a challenge may start, and an existing challenge always wins: the welcome only
/// calls `TrackerModel.startChallenge` where the setup form's own button could, and logs water
/// with the + button's own call.
@MainActor @Observable
final class WelcomeFlow {
    /// The choices of a welcome in progress, kept on this iPhone until they are used or dropped.
    static let draftKey = "welcome.draft.v1"
    /// Set once this iPhone has been signed in or has finished the welcome: the scenes never open
    /// by themselves again, and sign-out shows the sign-in form as before.
    static let doneKey = "welcome.done.v1"

    /// The last scene, shown over Today once an account is signed in.
    enum Finale: Equatable {
        /// The challenge started with the welcome's choices. `glasses` of scene 2 were counted for
        /// today (`millilitres` in all); `staleGlasses` when they were poured on an earlier day and
        /// so were not.
        case began(day: Int, glasses: Int, millilitres: Int, staleGlasses: Bool)
        /// The account already had a challenge: it was adopted and the welcome's choices dropped.
        case welcomeBack(day: Int)
    }

    /// What the signed-out root shows.
    enum SignedOutRoute: Equatable {
        /// The saved session is still being read: a plain ground, so the welcome never flashes
        /// for someone who is about to be signed back in.
        case waiting
        case scenes
        /// The existing account screens, entered from the welcome.
        case account
        /// The sign-in form, as before the welcome existed.
        case signIn
    }

    private(set) var done: Bool
    /// The first run's choices. Nil before the first tap and once they are used or dropped.
    private(set) var draft: WelcomeDraft?
    /// "Play the welcome again": a demonstration kept in memory only. Nothing it holds is saved or used.
    private(set) var replay: WelcomeDraft?
    private(set) var finale: Finale?
    @ObservationIgnored private let defaults: UserDefaults
    /// The time a glass is poured at. Fixtures set their own fixed moment.
    @ObservationIgnored var clock: () -> Date = Date.init

    init(defaults: UserDefaults) {
        self.defaults = defaults
        done = defaults.bool(forKey: Self.doneKey)
        draft = defaults.data(forKey: Self.draftKey).flatMap { try? JSONDecoder().decode(WelcomeDraft.self, from: $0) }
    }

    // MARK: What is showing

    var isReplay: Bool { replay != nil }

    /// The draft the scenes show and change: the replay's while one runs, otherwise the first run's.
    var play: WelcomeDraft {
        var current = replay ?? draft ?? WelcomeDraft()
        if current.scene == 2, !current.pours.isEmpty { current.pours = current.poursToday(clock()) }
        return current
    }

    /// The scene showing: the last one while it covers Today, otherwise the draft's.
    var scene: Int { replay?.scene ?? (finale != nil ? 6 : play.scene) }

    /// True while a scene covers the signed-in app (the last scene, or a replay).
    var coversApp: Bool { finale != nil || replay != nil }

    func signedOutRoute(sessionRestored: Bool) -> SignedOutRoute {
        if done { return .signIn }
        if !sessionRestored { return .waiting }
        return draft?.atAccount == true ? .account : .scenes
    }

    // MARK: The scenes

    /// Moves to a scene. The first run stops at 5: its last scene comes after the account.
    func go(to scene: Int) {
        change { $0.scene = min(self.isReplay ? 6 : 5, max(1, scene)) }
    }

    func next() { go(to: play.scene + 1) }
    func back() { go(to: play.scene - 1) }

    /// Scene 2: one glass, as the + button pours it.
    func pour(at now: Date? = nil) {
        let now = now ?? clock()
        change {
            $0.pours = $0.poursToday(now)
            guard $0.canPour else { return }
            $0.pours.append(now)
        }
    }

    func unpour() {
        change {
            $0.pours = $0.poursToday(clock())
            _ = $0.pours.popLast()
        }
    }

    /// Scene 3: one of the alternatives the goal editors offer for that goal.
    func pick(_ preset: GoalWords.Preset, for slot: Challenge.TargetSlot) {
        change { $0.pick(preset.target, for: slot) }
    }

    func choose(_ hours: WelcomeHours) { change { $0.hours = hours } }

    /// Scene 5: another start day (today or earlier in the chosen zone), or nil for "today".
    func setStart(_ date: Date?, now: Date) {
        change { draft in
            let calendar = Challenge.calendar(for: draft.timeZone)
            guard let date, calendar.startOfDay(for: date) < calendar.startOfDay(for: now) else {
                draft.startDay = nil
                return
            }
            draft.startDay = WelcomeDay(date, in: calendar)
        }
    }

    /// Scene 5: where you live. A zone the challenge could not start in is not kept.
    func setTimeZone(_ zone: TimeZone, now: Date) {
        change { draft in
            guard Challenge.canonicalTimeZone(zone.identifier) != nil else { return }
            draft.timeZoneID = zone.identifier == TimeZone.current.identifier ? nil : zone.identifier
            // A chosen day that is not in the past there becomes "today".
            let calendar = Challenge.calendar(for: draft.timeZone)
            if let chosen = draft.startDay?.date(in: calendar),
               calendar.startOfDay(for: chosen) >= calendar.startOfDay(for: now) { draft.startDay = nil }
        }
    }

    // MARK: Reminders (scene 4)

    enum ReminderAnswer: Equatable { case on, notAllowed, unchanged }

    /// "Turn on water reminders": saves the existing reminder setting with the chosen hours, which
    /// asks for notification permission exactly as the switch in Me does. A replay changes nothing.
    func turnOnReminders(_ reminders: WaterReminderController?) async -> ReminderAnswer {
        guard !isReplay, let reminders else { return .unchanged }
        if !reminders.settings.enabled, play.previousReminders == nil {
            change { $0.previousReminders = reminders.settings }
        }
        reminders.update(play.hours.settings(from: reminders.settings, enabled: true))
        await reminders.settle()
        return reminders.permission == .allowed ? .on : .notAllowed
    }

    /// Turns them off again, or keeps the chosen hours in step while they are on.
    func setReminders(_ reminders: WaterReminderController?, enabled: Bool) {
        guard !isReplay, let reminders, reminders.settings.enabled else { return }
        reminders.update(play.hours.settings(from: reminders.settings, enabled: enabled))
    }

    // MARK: The account step

    /// After "Start day 1" (`starting`), or "I already have an account" on the first scene.
    func openAccount(starting: Bool, auth: AuthModel) {
        guard !isReplay else { return }
        change {
            $0.atAccount = true
            $0.readyToStart = starting
            $0.confirmingEmail = nil
        }
        auth.show(starting ? .createAccount : .signIn)
    }

    /// "Back" from the account step: the scenes again, with every choice as it was.
    func leaveAccount(auth: AuthModel) {
        change {
            $0.atAccount = false
            $0.readyToStart = false
            $0.confirmingEmail = nil
        }
        auth.show(.signIn)
    }

    /// Keeps the address a sign-up code went to, so a relaunch can return to the code screen.
    func noteAccountStep(_ step: AuthStep) {
        guard !isReplay, draft?.atAccount == true else { return }
        let email: String? = if case .confirmSignUp(let address) = step { address } else { nil }
        guard draft?.confirmingEmail != email else { return }
        change { $0.confirmingEmail = email }
    }

    /// After a relaunch during the account step: the code screen if a code was on its way,
    /// otherwise the form the person came for.
    func restoreAccountStep(auth: AuthModel) {
        guard !done, let draft, draft.atAccount, auth.ownerID == nil, auth.authStep == .signIn else { return }
        if let email = draft.confirmingEmail {
            auth.show(.confirmSignUp(email: email))
        } else if draft.readyToStart {
            auth.show(.createAccount)
        }
    }

    // MARK: Signed in

    /// Call whenever the account, the server check or the local challenge may have changed.
    /// Signed in, this iPhone counts as welcomed. Choices that were confirmed with "Start day 1"
    /// then wait for the tracker: an existing challenge wins and they are dropped; otherwise the
    /// challenge starts with them as soon as setup would be allowed to start one.
    func resolve(auth: AuthModel, tracker: TrackerModel) {
        guard let ownerID = auth.ownerID else { return }
        if !done {
            done = true
            defaults.set(true, forKey: Self.doneKey)
        }
        guard let pending = draft else { return }
        guard pending.readyToStart, pending.ownerID == nil || pending.ownerID == ownerID else {
            // Direct sign-in, an unfinished welcome, or a different account after a failed check.
            abandon(reminders: tracker.reminders)
            return
        }
        if pending.ownerID == nil {
            change {
                $0.ownerID = ownerID
                $0.atAccount = false
                $0.confirmingEmail = nil
            }
        }
        // An unreadable history is never reset, and the tracker must be on this account.
        guard tracker.ownerID == auth.ownerID, tracker.store != nil else { return }
        if tracker.challenge != nil {
            abandon(reminders: tracker.reminders)
            finale = .welcomeBack(day: tracker.dayNumber)
            return
        }
        // The existing server check is still running or has failed: the checking screen shows.
        guard tracker.canStartChallenge else { return }

        tracker.refresh()
        let now = tracker.now
        tracker.startChallenge(on: pending.startDate(now: now), timeZone: pending.timeZone, targets: pending.targets)
        guard tracker.challenge != nil else {
            // Not started, and the tracker says why: the setup form takes over, as for any
            // account without a challenge.
            drop()
            return
        }
        // Scene 2's glasses count for today when they were poured today, through the + button's call.
        let before = tracker.summary?.waterMillilitres ?? 0
        var counted = 0
        let todaysPours = pending.poursToday(now)
        for _ in todaysPours {
            let level = tracker.summary?.waterMillilitres ?? 0
            tracker.addWater()
            guard (tracker.summary?.waterMillilitres ?? 0) > level else { break }
            counted += 1
        }
        drop()
        finale = .began(day: tracker.dayNumber, glasses: counted,
                        millilitres: (tracker.summary?.waterMillilitres ?? 0) - before,
                        staleGlasses: pending.glasses > 0 && todaysPours.isEmpty)
    }

    /// "Go to Today" on the last scene.
    func finish() { finale = nil }

    /// "Set up by hand instead", while the choices wait for the server check: they are dropped,
    /// and the app's own check and setup form take over, as for any account without a challenge.
    func abandon(reminders: WaterReminderController?) {
        if let previous = draft?.previousReminders, !previous.enabled {
            reminders?.update(previous)
        }
        drop()
    }

    // MARK: Replay

    /// "Play the welcome again" in Me: the scenes as a demonstration that changes nothing.
    func startReplay(scene: Int = 1) {
        var demonstration = WelcomeDraft()
        demonstration.scene = min(6, max(1, scene))
        replay = demonstration
    }

    func endReplay() { replay = nil }

    // MARK: Keeping

    private func change(_ body: (inout WelcomeDraft) -> Void) {
        if var demonstration = replay {
            body(&demonstration)
            replay = demonstration
            return
        }
        var next = draft ?? WelcomeDraft()
        body(&next)
        guard next != draft else { return }
        draft = next
        defaults.set(try? JSONEncoder().encode(next), forKey: Self.draftKey)
    }

    private func drop() {
        draft = nil
        defaults.removeObject(forKey: Self.draftKey)
    }
}
