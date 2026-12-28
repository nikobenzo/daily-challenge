import ChallengeSyncKit
import Foundation
import Observation

/// What the screens say about sync, worked out from the tracker's `SyncState` without changing
/// it. Today says nothing while sync works and one steady line once it has kept failing; Me
/// shows the state in words, and keeps the last settled one on screen while a sync finishes
/// quickly (docs/ios-today.md).
///
/// A value with no clock of its own: every look at the tracker is handed in with its moment, so
/// each rule has a test.
struct SyncCalm: Equatable {
    /// A problem that has lasted, for Today's one line. It carries no count, so the line reads
    /// the same however many changes are waiting.
    enum Problem: Equatable {
        /// Sync has failed, and so has the retry.
        case cannotSync
        /// The server received entries stamped more than five minutes ahead of its own clock.
        case clockAhead
    }

    /// How long a passing state (syncing, checking, a change waiting) must last before Me shows it.
    static let patience: TimeInterval = 1
    /// How many attempts in a row must fail before Today says so: the first failure and its retry.
    static let lastingFailures = 2

    /// What Me shows.
    private(set) var shown: SyncState
    /// What Today shows: nil while sync is working, and for a phone that only saves locally.
    private(set) var problem: Problem?

    /// When the passing states now running began; nil while the state is settled.
    private var passingSince: Date?
    /// The last settled state. Only a synced one is worth keeping on screen through a quick sync:
    /// after "only on this iPhone" or at launch there is nothing calmer to keep.
    private var settled: SyncState?
    private var failures = 0
    private var lastFailure: Date?
    /// The next clean sync shows the clock is right again: it delivered entries, or was asked for.
    private var proves = false
    private var clockAhead = false
    /// The person asked for this sync, so it shows at once: a tap deserves an answer.
    private var askedFor = false

    /// - Parameters:
    ///   - state: The tracker's state at the first look.
    ///   - failure: The tracker's `retryAfter`: set anew by every failed attempt, nil after a success.
    init(_ state: SyncState, failure: Date? = nil) {
        shown = state
        settled = Self.isSettled(state) ? state : nil
        note(state, failure: failure)
    }

    /// Synced, failed and local-only stay until something happens; the rest pass by themselves.
    static func isSettled(_ state: SyncState) -> Bool {
        switch state {
        case .synced, .unavailable, .localOnly: true
        case .checking, .savedLocally, .awaitingCheck: false
        }
    }

    /// Takes one look at the tracker. Returns the moment to look again, when a passing state that
    /// is still running by then should be shown; nil when nothing is waiting.
    mutating func observe(_ state: SyncState, failure: Date?, at now: Date) -> Date? {
        note(state, failure: failure)
        guard !Self.isSettled(state) else {
            shown = state
            settled = state
            passingSince = nil
            askedFor = false
            return nil
        }
        let since = passingSince ?? now
        passingSince = since
        guard case .synced? = settled, !askedFor, now.timeIntervalSince(since) < Self.patience else {
            shown = state
            return nil
        }
        return since.addingTimeInterval(Self.patience)
    }

    /// The person asked for a sync ("Sync now", "Try again"). Me says "Syncing" without the wait,
    /// and if the sync comes back clean a clock warning has been answered, even with nothing to send.
    mutating func asked() {
        proves = true
        askedFor = true
    }

    /// Counts failed attempts in a row and follows the clock warning, then names the problem.
    private mutating func note(_ state: SyncState, failure: Date?) {
        if case .unavailable = state {
            if failures == 0 || failure != lastFailure { failures += 1 }
            lastFailure = failure
        } else {
            failures = 0
            lastFailure = nil
        }
        switch state {
        case .synced(_, true):
            clockAhead = true
            proves = false
        case .synced(_, false):
            // The warning belongs to the entries one sync delivered, so the next sync with
            // nothing to send would drop it. It stays until entries arrive on time again.
            if proves { clockAhead = false }
            proves = false
        case .localOnly, .awaitingCheck:
            // No server, or an account that has not synced yet: there is no warning to keep.
            clockAhead = false
            proves = false
        case let .unavailable(pending, _), let .checking(pending), let .savedLocally(pending):
            if pending > 0 { proves = true }
        }
        if case .unavailable = state, failures >= Self.lastingFailures {
            problem = .cannotSync
        } else {
            problem = clockAhead ? .clockAhead : nil
        }
    }
}

/// Watches the tracker's sync state for the whole app, so Today and Me read one calm answer
/// whichever tab is in view.
@MainActor @Observable
final class SyncStatusModel {
    /// What Me shows.
    private(set) var shown: SyncState
    /// What Today shows; nil while sync is working.
    private(set) var problem: SyncCalm.Problem?

    @ObservationIgnored private let tracker: TrackerModel
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var calm: SyncCalm
    @ObservationIgnored private var wake: Task<Void, Never>?

    init(tracker: TrackerModel, now: @escaping () -> Date = Date.init) {
        self.tracker = tracker
        self.now = now
        let calm = SyncCalm(tracker.syncState, failure: tracker.retryAfter)
        self.calm = calm
        shown = calm.shown
        problem = calm.problem
        watch()
    }

    /// Syncs now, as "Sync now" and "Try again" ask. One attempt at a time.
    func syncNow() {
        guard tracker.syncActive, !tracker.isSyncing else { return }
        calm.asked()
        Task { await tracker.sync(force: true) }
    }

    /// Reads the tracker and asks to be told of its next change. Several changes made together
    /// arrive as one look at how things stand afterwards.
    private func watch() {
        let (state, failure) = withObservationTracking {
            (tracker.syncState, tracker.retryAfter)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.watch() }
        }
        look(state, failure)
    }

    private func look(_ state: SyncState, _ failure: Date?) {
        wake?.cancel()
        wake = nil
        let again = calm.observe(state, failure: failure, at: now())
        if calm.shown != shown { shown = calm.shown }
        if calm.problem != problem { problem = calm.problem }
        guard let again else { return }
        let wait = max(0, again.timeIntervalSince(now()))
        wake = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self else { return }
            self.look(self.tracker.syncState, self.tracker.retryAfter)
        }
    }
}

/// The words Me and Today use for sync. Words only, so every line has a test.
enum SyncStatusWords {
    /// What Me says when the clock warning stands, in the words the Mac uses.
    static let clockAhead = SyncState.synced(at: .distantPast, clockWarning: true).clockWarningText(on: .iPhone) ?? ""

    /// The state's glyph, with the clock in place of the tick while the clock warning stands.
    static func symbol(_ state: SyncState, clockAhead: Bool) -> String {
        if case let .synced(date, _) = state { return SyncWords.symbol(.synced(at: date, clockWarning: clockAhead)) }
        return SyncWords.symbol(state)
    }

    /// The state in a few words, with the time once synced: "Synced at 19:27".
    static func line(_ state: SyncState) -> String {
        switch state {
        case let .synced(date, _): "Synced at \(date.formatted(date: .omitted, time: .shortened))"
        case .checking: "Syncing"
        case let .savedLocally(pending): waiting(pending)
        case .awaitingCheck: "Waiting to sync"
        case .unavailable: "Can't sync"
        case .localOnly: "Saved on this iPhone only"
        }
    }

    /// "1 change waiting", "3 changes waiting".
    static func waiting(_ pending: Int) -> String {
        pending == 1 ? "1 change waiting" : "\(pending) changes waiting"
    }

    /// What Me adds under a failed sync: what is waiting, that it is safe, and the reason given.
    static func failureDetail(pending: Int, error: String) -> String {
        let safe = switch pending {
        case 0: "Nothing is waiting on this iPhone."
        case 1: "1 change is saved on this iPhone and will sync when the connection is back."
        default: "\(pending) changes are saved on this iPhone and will sync when the connection is back."
        }
        return "\(safe) Details: \(error)"
    }

    /// Today's one line for a problem that has lasted.
    static func problemLine(_ problem: SyncCalm.Problem) -> String {
        switch problem {
        case .cannotSync: "Can't sync. Your entries are safe."
        case .clockAhead: "This iPhone's clock looks ahead. Check Date & Time in Settings."
        }
    }

    /// The action beside that line.
    static func problemAction(_ problem: SyncCalm.Problem) -> String {
        switch problem {
        case .cannotSync: "Try again"
        case .clockAhead: "Sync now"
        }
    }
}
