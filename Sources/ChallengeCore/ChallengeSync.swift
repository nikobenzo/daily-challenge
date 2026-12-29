import Foundation

public enum ChallengeSyncError: LocalizedError {
    case conflictingChallenge, invalidRecord, wrongOwner, serverNeedsTimeZoneUpdate, serverNeedsCustomGoalsUpdate
    public var errorDescription: String? {
        switch self {
        case .serverNeedsCustomGoalsUpdate:
            "The server needs the update for custom goals and repeating extras before these changes can sync (see docs/production-sync.md). Nothing is lost: they stay saved here and upload once it is applied."
        case .serverNeedsTimeZoneUpdate:
            "The server needs the timezone update before this challenge can sync (see docs/production-sync.md). Your entries are safe on this Mac."
        case .conflictingChallenge: "Different challenges were found for this account. Sync stopped; both histories are preserved."
        case .invalidRecord: "A challenge sync record is invalid or conflicts with saved history. Nothing was replaced."
        case .wrongOwner: "The sync session or record belongs to another account. Nothing was merged."
        }
    }
}

/// Immutable account challenge settings. Appearance remains device-local.
public struct ChallengeRecord: Codable, Equatable, Sendable {
    public let id: UUID
    public let ownerID: UUID
    public let startTime: Double
    /// IANA identifier of the zone whose midnights bound every challenge day.
    public let timeZone: String
    public var startDate: Date { Date(timeIntervalSince1970: startTime) }
    public init(id: UUID = UUID(), ownerID: UUID, startDate: Date, timeZone: TimeZone) {
        self.id = id; self.ownerID = ownerID; startTime = startDate.timeIntervalSince1970
        self.timeZone = timeZone.identifier
    }
    enum CodingKeys: String, CodingKey {
        case id; case ownerID = "owner_id"; case startTime = "start_time"; case timeZone = "time_zone"
    }
    /// A server that has not been migrated, an older snapshot or an older export
    /// has no zone: those challenges were all Jersey days.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        ownerID = try values.decode(UUID.self, forKey: .ownerID)
        startTime = try values.decode(Double.self, forKey: .startTime)
        timeZone = try values.decodeIfPresent(String.self, forKey: .timeZone) ?? Challenge.legacyTimeZoneIdentifier
    }
    /// The challenge these settings describe, or nil for an impossible start or zone.
    public var emptyChallenge: Challenge? {
        guard startTime.isFinite, let zone = Challenge.canonicalTimeZone(timeZone) else { return nil }
        let challenge = Challenge(ownerID: ownerID, startDate: startDate, timeZone: zone)
        return challenge.startDate == startDate ? challenge : nil
    }
}

public struct ChallengeEvent: Codable, Sendable {
    public let id: UUID
    public let ownerID: UUID
    public let challengeID: UUID
    public let activity: Challenge.Activity
    public let receivedAt: String?
    public init(ownerID: UUID, challengeID: UUID, activity: Challenge.Activity, receivedAt: String? = nil) {
        id = activity.id; self.ownerID = ownerID; self.challengeID = challengeID
        self.activity = activity; self.receivedAt = receivedAt
    }
    enum CodingKeys: String, CodingKey {
        case id, activity
        case ownerID = "owner_id", challengeID = "challenge_id", receivedAt = "received_at"
    }
    var receiptDate: Date? {
        guard let receivedAt else { return nil }
        return ReceiptDates.shared.date(receivedAt)
    }
    /// True when the entry was recorded more than five minutes after the server
    /// received it, so the recording clock must be ahead of the server's. Late
    /// delivery (a sleeping or offline Mac, an unreachable server, a sync that runs
    /// a while after the edit) puts recordedAt *behind* receipt and is expected, so
    /// it is not flagged. A slow clock looks the same as late delivery from these
    /// two timestamps and cannot be detected here.
    public var hasClockWarning: Bool {
        guard let receiptDate else { return false }
        return activity.recordedAt.timeIntervalSince(receiptDate) > 300
    }
}

extension ChallengeEvent {
    /// Whether enough of these entries' receipt times are still unread for `readReceipts` to be
    /// worth another thread. Most syncs bring texts that were all read before; a handful of new
    /// ones (a tick's, a day's from another device) is left for the merge, each taking about a
    /// twentieth of a millisecond.
    ///
    /// This is not `async`, so that a caller on an actor can ask without leaving it.
    package static func hasReceiptsWorthAnotherThread(in events: [ChallengeEvent]) -> Bool {
        ReceiptDates.shared.hasUnread(in: events, atLeast: unreadWorthAnotherThread)
    }

    /// Reads when the server received each of these entries, on another thread, and returns
    /// when that is done. The answers are remembered (`ReceiptDates`), so a merge that follows
    /// finds them without reading a text itself. Nothing here touches a store.
    ///
    /// This belongs to no actor: calling it from one leaves that actor and comes back, also
    /// when there turns out to be nothing to read and it returns on its first line. That gives
    /// everything else on the caller's actor a turn. A caller that must not pause for nothing,
    /// as a sync must not between its fetch and its merge, asks
    /// `hasReceiptsWorthAnotherThread(in:)` first, where it stands.
    package static func readReceipts(of events: [ChallengeEvent]) async {
        guard hasReceiptsWorthAnotherThread(in: events) else { return }
        await Task.detached(priority: Task.currentPriority) {
            for event in events { _ = event.receiptDate }
        }.value
    }

    /// Twenty texts are about a millisecond of reading.
    package static let unreadWorthAnotherThread = 20
}

/// Reads the server's `received_at` texts: with fractional seconds, or else without.
///
/// Every sync fetches the whole history and a merge asks for each entry's receipt. Making a
/// parser for each one, as this did, held the main thread for a quarter of a second at 785
/// entries. The two parsers are made once, and a text read once is remembered: the answer for
/// a text never changes, and a history's texts come back the same at every sync.
final class ReceiptDates: @unchecked Sendable {
    static let shared = ReceiptDates()

    private let lock = NSLock()
    private let fractional = ISO8601DateFormatter()
    private let whole = ISO8601DateFormatter()
    private let limit: Int
    private var known: [String: Date?] = [:]
    private var worked = 0

    /// `limit`: how many texts are remembered. Past it all are forgotten, and read again when
    /// next asked for; 65,536 is more than a challenge of thirty years.
    init(limit: Int = 65_536) {
        self.limit = limit
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        whole.formatOptions = [.withInternetDateTime]
    }

    func date(_ text: String) -> Date? {
        // Two spellings of one character are equal as strings and would share a remembered
        // answer. Bytes below 128 have one spelling, and every text a parser accepts is made
        // of them; anything else is read afresh each time.
        let plain = text.utf8.allSatisfy { $0 < 128 }
        lock.lock()
        defer { lock.unlock() }
        if plain, let date = known[text] { return date }
        worked += 1
        let date = fractional.date(from: text) ?? whole.date(from: text)
        if plain {
            if known.count >= limit { known.removeAll(keepingCapacity: true) }
            known.updateValue(date, forKey: text)
        }
        return date
    }

    /// Whether at least `count` of these entries have a receipt text that has not been read.
    func hasUnread(in events: [ChallengeEvent], atLeast count: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        var unread = 0
        for event in events {
            guard let text = event.receivedAt, known[text] == nil else { continue }
            unread += 1
            if unread >= count { return true }
        }
        return false
    }

    /// How many texts had to be read, and how many are remembered. Tests count them.
    var parses: Int { lock.withLock { worked } }
    var remembered: Int { lock.withLock { known.count } }
}

/// An account's fetched event history. Server rows the app could not read are
/// counted and left out rather than failing the whole fetch.
public struct RemoteEvents: Sendable {
    public var events: [ChallengeEvent]
    public var skipped: Int
    public init(events: [ChallengeEvent], skipped: Int = 0) { self.events = events; self.skipped = skipped }
}

/// Transport seam shared by the SDK adapter and deterministic offline fixtures.
@MainActor public protocol ChallengeTransport {
    func fetchChallenge(ownerID: UUID) async throws -> ChallengeRecord?
    func insertChallenge(_ record: ChallengeRecord) async throws
    func upload(_ events: [ChallengeEvent], ownerID: UUID) async throws
    func fetchEvents(ownerID: UUID, challengeID: UUID) async throws -> RemoteEvents
}
