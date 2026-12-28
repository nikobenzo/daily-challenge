import ChallengeCore
import ChallengeSyncKit
import Foundation
import Testing
@testable import Daily_Challenge

/// What Today and Me say about sync: the wait before "Syncing", when Today's problem line shows,
/// and the words. `SyncCalm` has no clock of its own, so every moment here is handed in.
@MainActor struct SyncStatusTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }
    private func synced(_ seconds: TimeInterval = 0, clock: Bool = false) -> SyncState {
        .synced(at: at(seconds), clockWarning: clock)
    }
    private let offline = "The Internet connection appears to be offline."

    // MARK: Me: no flicker

    @Test func aTickThatSyncsQuicklyLeavesTheSettledStateStanding() {
        var calm = SyncCalm(synced())
        // A glass is poured: one change waits, a sync starts, and it is back within half a second.
        #expect(calm.observe(.savedLocally(pending: 1), failure: nil, at: at(10)) == at(11))
        #expect(calm.shown == synced())
        #expect(calm.observe(.checking(pending: 1), failure: nil, at: at(10.05)) == at(11))
        #expect(calm.shown == synced())
        #expect(calm.observe(synced(10.4), failure: nil, at: at(10.4)) == nil)
        #expect(calm.shown == synced(10.4))
        #expect(calm.problem == nil)
    }

    @Test func aSyncThatRunsLongerThanASecondShowsAsSyncing() {
        var calm = SyncCalm(synced())
        #expect(calm.observe(.checking(pending: 0), failure: nil, at: at(30)) == at(31))
        #expect(calm.observe(.checking(pending: 0), failure: nil, at: at(30.9)) == at(31))
        #expect(calm.shown == synced())
        // The look it asked for, a second after the sync began.
        #expect(calm.observe(.checking(pending: 0), failure: nil, at: at(31)) == nil)
        #expect(calm.shown == .checking(pending: 0))
        #expect(SyncStatusWords.line(calm.shown) == "Syncing")
        // Once shown, what follows shows as it is, and the sync's end settles it.
        #expect(calm.observe(.savedLocally(pending: 2), failure: nil, at: at(31.2)) == nil)
        #expect(SyncStatusWords.line(calm.shown) == "2 changes waiting")
        #expect(calm.observe(synced(33), failure: nil, at: at(33)) == nil)
        #expect(calm.shown == synced(33))
    }

    @Test func eachRunOfPassingStatesGetsItsOwnSecond() {
        var calm = SyncCalm(synced())
        _ = calm.observe(.checking(pending: 0), failure: nil, at: at(30))
        _ = calm.observe(synced(30.3), failure: nil, at: at(30.3))
        // Half a minute later the next sync starts its own wait.
        #expect(calm.observe(.checking(pending: 0), failure: nil, at: at(60)) == at(61))
        #expect(calm.shown == synced(30.3))
    }

    @Test func withNothingSyncedToKeepTheStateShowsAtOnce() {
        // At launch, and when a phone that only saved locally is given a server.
        var launch = SyncCalm(.awaitingCheck)
        #expect(SyncStatusWords.line(launch.shown) == "Waiting to sync")
        #expect(launch.observe(.checking(pending: 0), failure: nil, at: at(0)) == nil)
        #expect(SyncStatusWords.line(launch.shown) == "Syncing")
        var local = SyncCalm(.localOnly)
        #expect(SyncStatusWords.line(local.shown) == "Saved on this iPhone only")
        #expect(local.problem == nil)
        #expect(local.observe(.checking(pending: 4), failure: nil, at: at(0)) == nil)
        #expect(local.shown == .checking(pending: 4))
    }

    @Test func askingForASyncShowsItWithoutTheWait() {
        var calm = SyncCalm(synced())
        calm.asked()
        #expect(calm.observe(.checking(pending: 0), failure: nil, at: at(5)) == nil)
        #expect(SyncStatusWords.line(calm.shown) == "Syncing")
        _ = calm.observe(synced(5.3), failure: nil, at: at(5.3))
        // Only the sync that was asked for: the next automatic one waits again.
        #expect(calm.observe(.checking(pending: 0), failure: nil, at: at(35)) == at(36))
        #expect(calm.shown == synced(5.3))
    }

    // MARK: Today: a problem that has lasted

    @Test func oneFailedAttemptIsNotYetAProblemOnToday() {
        var calm = SyncCalm(synced())
        _ = calm.observe(.checking(pending: 1), failure: nil, at: at(0))
        #expect(calm.observe(.unavailable(pending: 1, error: offline), failure: at(10), at: at(0.2)) == nil)
        // Me says so at once; Today waits for the retry.
        #expect(SyncStatusWords.line(calm.shown) == "Can't sync")
        #expect(calm.problem == nil)
        // More entries while offline are the same failed attempt.
        _ = calm.observe(.unavailable(pending: 3, error: offline), failure: at(10), at: at(4))
        #expect(calm.problem == nil)
        // The retry works: there never was a line.
        _ = calm.observe(synced(30), failure: nil, at: at(30))
        #expect(calm.problem == nil)
        #expect(calm.shown == synced(30))
    }

    @Test func theProblemLineShowsWhenTheRetryFailsTooAndGoesOnRecovery() {
        var calm = SyncCalm(synced())
        _ = calm.observe(.unavailable(pending: 1, error: offline), failure: at(10), at: at(0))
        #expect(calm.problem == nil)
        _ = calm.observe(.unavailable(pending: 1, error: offline), failure: at(50), at: at(30))
        #expect(calm.problem == .cannotSync)
        // It stays put through more entries and more failed retries.
        _ = calm.observe(.unavailable(pending: 2, error: offline), failure: at(50), at: at(40))
        _ = calm.observe(.unavailable(pending: 2, error: offline), failure: at(100), at: at(60))
        #expect(calm.problem == .cannotSync)
        #expect(SyncStatusWords.problemLine(.cannotSync) == "Can't sync. Your entries are safe.")
        #expect(SyncStatusWords.problemAction(.cannotSync) == "Try again")
        // A sync that works takes it away, whether or not everything went up with it.
        _ = calm.observe(.savedLocally(pending: 1), failure: nil, at: at(90))
        #expect(calm.problem == nil)
        // The next failure counts from one again.
        _ = calm.observe(.unavailable(pending: 1, error: offline), failure: at(130), at: at(120))
        #expect(calm.problem == nil)
    }

    @Test func aPhoneThatStartsFailedCountsThatAttempt() {
        var calm = SyncCalm(.unavailable(pending: 0, error: offline), failure: at(10))
        #expect(calm.problem == nil)
        _ = calm.observe(.unavailable(pending: 0, error: offline), failure: at(30), at: at(12))
        #expect(calm.problem == .cannotSync)
    }

    @Test func theClockWarningStaysUntilEntriesArriveOnTimeAgain() {
        var calm = SyncCalm(synced())
        _ = calm.observe(.savedLocally(pending: 1), failure: nil, at: at(0))
        _ = calm.observe(synced(0.3, clock: true), failure: nil, at: at(0.3))
        #expect(calm.problem == .clockAhead)
        // The tracker drops its warning at the next sync with nothing to send. The line stays.
        _ = calm.observe(.checking(pending: 0), failure: nil, at: at(30))
        _ = calm.observe(synced(30.3), failure: nil, at: at(30.3))
        #expect(calm.problem == .clockAhead)
        // An entry that arrives on time answers it.
        _ = calm.observe(.savedLocally(pending: 1), failure: nil, at: at(40))
        _ = calm.observe(synced(40.3), failure: nil, at: at(40.3))
        #expect(calm.problem == nil)
    }

    @Test func aSyncThePersonAskedForAnswersTheClockWarning() {
        var calm = SyncCalm(synced(clock: true))
        #expect(calm.problem == .clockAhead)
        #expect(SyncStatusWords.symbol(calm.shown, clockAhead: true) == "clock.badge.exclamationmark")
        calm.asked()
        _ = calm.observe(.checking(pending: 0), failure: nil, at: at(5))
        _ = calm.observe(synced(5.3), failure: nil, at: at(5.3))
        #expect(calm.problem == nil)
        #expect(SyncStatusWords.symbol(calm.shown, clockAhead: false) == "checkmark.icloud")
    }

    // MARK: Words

    @Test func meSaysEachStateInAFewWords() {
        let time = at(0).formatted(date: .omitted, time: .shortened)
        #expect(SyncStatusWords.line(synced()) == "Synced at \(time)")
        #expect(SyncStatusWords.line(.checking(pending: 3)) == "Syncing")
        #expect(SyncStatusWords.line(.savedLocally(pending: 1)) == "1 change waiting")
        #expect(SyncStatusWords.line(.savedLocally(pending: 3)) == "3 changes waiting")
        #expect(SyncStatusWords.line(.awaitingCheck) == "Waiting to sync")
        #expect(SyncStatusWords.line(.unavailable(pending: 2, error: offline)) == "Can't sync")
        #expect(SyncStatusWords.line(.localOnly) == "Saved on this iPhone only")
        #expect(SyncStatusWords.failureDetail(pending: 0, error: offline) == "Nothing is waiting on this iPhone. Details: \(offline)")
        #expect(SyncStatusWords.failureDetail(pending: 1, error: offline)
            == "1 change is saved on this iPhone and will sync when the connection is back. Details: \(offline)")
        #expect(SyncStatusWords.failureDetail(pending: 3, error: offline).hasPrefix("3 changes are saved on this iPhone"))
        #expect(SyncStatusWords.clockAhead.contains("Settings > General > Date & Time"))
        #expect(SyncStatusWords.problemAction(.clockAhead) == "Sync now")
    }

    // MARK: The model on a tracker

    /// Waits for something the sync tasks will make true, a twentieth of a second at a time.
    private func eventually(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds * 20) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    private func phone(_ scene: PhoneFixtures.Screen = .todayStreak) throws -> (PhoneApp, () -> Void) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sync-status-\(UUID())")
        let suite = "sync-status-tests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let app = PhoneFixtures.make(scene, defaults: defaults, directory: directory)
        return (app, {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: suite)
        })
    }

    @Test func aLocalOnlyPhoneIsNoAlarm() throws {
        let (app, remove) = try phone()
        defer { remove() }
        #expect(app.syncStatus.shown == .localOnly)
        #expect(app.syncStatus.problem == nil)
    }

    @Test func tickingAndPouringWhileSyncRunsNeverReachesTodayOrMe() async throws {
        let (app, remove) = try phone()
        defer { remove() }
        let server = PhoneFixtures.connect(app.tracker, .synced)
        server.delay = .milliseconds(100)
        #expect(await eventually { if case .synced = app.tracker.syncState { true } else { false } })
        #expect(await eventually { if case .synced = app.syncStatus.shown { true } else { false } })
        let settled = app.syncStatus.shown
        var seen: Set<String> = []
        // A glass and a tick, each followed by its own sync, watched at every step.
        for change in [{ app.tracker.addWater() }, { app.tracker.toggle(.walk) }] {
            change()
            let before = server.attempts
            for _ in 0..<12 {
                seen.insert(SyncStatusWords.line(app.syncStatus.shown))
                #expect(app.syncStatus.problem == nil)
                try await Task.sleep(for: .milliseconds(25))
            }
            #expect(await eventually { app.tracker.store?.pendingCount == 0 && !app.tracker.isSyncing })
            #expect(server.attempts > before)
        }
        #expect(seen == [SyncStatusWords.line(settled)])
        #expect(app.syncStatus.problem == nil)
    }

    @Test func theProblemReachesTodayAfterTheRetryAndLeavesWhenSyncWorks() async throws {
        let (app, remove) = try phone()
        defer { remove() }
        let server = PhoneFixtures.connect(app.tracker, .recovering)
        server.delay = .milliseconds(100)
        // The fixture plays the first attempt and its retry; both fail.
        #expect(await eventually { app.syncStatus.problem == .cannotSync })
        #expect(server.attempts == 2)
        #expect(SyncStatusWords.line(app.syncStatus.shown) == "Can't sync")
        // Logging on does not move the line.
        app.tracker.addWater()
        try await Task.sleep(for: .milliseconds(200))
        #expect(app.syncStatus.problem == .cannotSync)
        // "Try again": the server answers now.
        app.syncStatus.syncNow()
        #expect(await eventually { app.syncStatus.problem == nil })
        #expect(await eventually { if case .synced = app.syncStatus.shown { true } else { false } })
        #expect(app.tracker.store?.pendingCount == 0)
    }

    @Test func aSyncThatHangsShowsAsSyncingOnlyAfterItsSecond() async throws {
        let (app, remove) = try phone()
        defer { remove() }
        let server = PhoneFixtures.connect(app.tracker, .synced)
        server.delay = .milliseconds(50)
        #expect(await eventually { if case .synced = app.syncStatus.shown { true } else { false } })
        server.delay = .seconds(4)
        app.tracker.addWater()
        try await Task.sleep(for: .milliseconds(500))
        #expect(app.tracker.isSyncing)
        #expect(SyncStatusWords.line(app.syncStatus.shown).hasPrefix("Synced at"))
        #expect(await eventually(3) { SyncStatusWords.line(app.syncStatus.shown) == "Syncing" })
        #expect(app.syncStatus.problem == nil)
    }
}
