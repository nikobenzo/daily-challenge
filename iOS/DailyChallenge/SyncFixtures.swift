#if DEBUG
import ChallengeCore
import ChallengeSyncKit
import Foundation

/// Debug builds only: a server in memory for the fixtures, so the sync states can be seen and
/// tested without an account or a network (docs/ios-today.md).
///
/// `-fixture-sync <mode>` on any fixture that has a challenge:
/// - `synced`: the server answers in a third of a second, and every tick or pour syncs.
/// - `syncing`: the first sync never comes back.
/// - `waiting`: synced once, then three changes wait with no sync running.
/// - `failing`: the server cannot be reached; the first attempt and its retry both fail.
/// - `recovering`: the same two failures, then the server answers the next attempt.
/// - `clock`: the server receives this phone's entries ten minutes before they were written.
///
/// `-fixture-tab journey` or `-fixture-tab me` opens the fixture on that tab.
extension PhoneFixtures {
    enum SyncMode: String { case synced, syncing, waiting, failing, recovering, clock }

    static var syncMode: SyncMode? {
        guard isFixtureLaunch, let value = argument(after: "-fixture-sync") else { return nil }
        return SyncMode(rawValue: value)
    }

    static var requestedTab: PhoneTab? {
        guard isFixtureLaunch else { return nil }
        switch argument(after: "-fixture-tab") {
        case "today": return .today
        case "journey": return .history
        case "me": return .account
        default: return nil
        }
    }

    private static func argument(after flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    /// Gives the seeded tracker a fixture server and plays the mode's first moves. Returns the
    /// server, so a test can change what it does next.
    @discardableResult
    static func connect(_ tracker: TrackerModel, _ mode: SyncMode) -> FixtureServer {
        let server = FixtureServer()
        switch mode {
        case .synced: break
        case .syncing: server.delay = .seconds(3_600)
        case .waiting: server.delay = .zero
        case .failing: server.failuresLeft = .max
        case .recovering: server.failuresLeft = 2
        case .clock: server.receivedEarlier = 600
        }
        // Every tick asks for a sync, as in the app. Waiting is the state with none running.
        tracker.configureSync(server, automatic: mode != .waiting)
        Task {
            switch mode {
            case .waiting:
                await tracker.sync(force: true)
                // Three changes that leave the day as it was: an extra named, renamed and archived.
                _ = tracker.addExtra("Fixture")
                if let id = tracker.activeExtras.first(where: { $0.title == "Fixture" })?.id {
                    _ = tracker.renameExtra(id, to: "Fixture extra")
                    _ = tracker.archiveExtra(id)
                }
            case .failing, .recovering:
                // The app tries again after half a minute; a fixture does not wait that long.
                while tracker.retryAfter == nil { try? await Task.sleep(for: .milliseconds(50)) }
                await tracker.sync(force: true)
            case .synced, .syncing, .clock:
                break
            }
        }
        return server
    }
}

/// One account's server, kept in memory: one challenge, events stored once, everything returned
/// on read. Each sync attempt begins with `fetchChallenge`, which is where it waits and fails.
@MainActor final class FixtureServer: ChallengeTransport {
    private(set) var record: ChallengeRecord?
    private(set) var events: [UUID: ChallengeEvent] = [:]
    /// How long the server takes to answer an attempt.
    var delay = Duration.milliseconds(300)
    /// The attempts still to fail before the server answers.
    var failuresLeft = 0
    /// How long before an entry's own time the server says it received it. Over five minutes,
    /// the phone's clock looks ahead.
    var receivedEarlier: TimeInterval = 0
    /// Attempts begun, failed ones included.
    private(set) var attempts = 0

    func fetchChallenge(ownerID: UUID) async throws -> ChallengeRecord? {
        attempts += 1
        notePerf("sync.attempt")
        try await Task.sleep(for: delay)
        if failuresLeft > 0 {
            failuresLeft -= 1
            // What iOS itself says with no connection; an error made by hand carries only a code.
            throw URLError(.notConnectedToInternet,
                           userInfo: [NSLocalizedDescriptionKey: "The Internet connection appears to be offline."])
        }
        return record?.ownerID == ownerID ? record : nil
    }

    func insertChallenge(_ record: ChallengeRecord) async throws {
        if self.record == nil { self.record = record }
    }

    func upload(_ events: [ChallengeEvent], ownerID: UUID) async throws {
        PerfProbe.note("sync.uploadedEntries", by: events.count)
        for event in events where self.events[event.id] == nil {
            let received = event.activity.recordedAt.addingTimeInterval(-receivedEarlier)
            self.events[event.id] = ChallengeEvent(ownerID: event.ownerID, challengeID: event.challengeID,
                                                   activity: event.activity, receivedAt: Self.wire(received))
        }
    }

    /// A moment as the real server writes it, with microseconds and an offset:
    /// "2026-10-09T14:00:00.482915+00:00".
    private static func wire(_ date: Date) -> String {
        let whole = date.timeIntervalSince1970.rounded(.down)
        let micros = Int(((date.timeIntervalSince1970 - whole) * 1_000_000).rounded(.down))
        let stem = Date(timeIntervalSince1970: whole).ISO8601Format().dropLast()
        return "\(stem).\(String(format: "%06d", micros))+00:00"
    }

    func fetchEvents(ownerID: UUID, challengeID: UUID) async throws -> RemoteEvents {
        RemoteEvents(events: events.values.filter { $0.ownerID == ownerID && $0.challengeID == challengeID })
    }
}
#endif
