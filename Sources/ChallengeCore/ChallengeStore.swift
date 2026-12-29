import Foundation

public enum ChallengeStoreError: LocalizedError {
    case notStarted, alreadyStarted, wrongOwner, unsupportedVersion
    public var errorDescription: String? {
        switch self {
        case .notStarted: "Select a challenge start date first."
        case .alreadyStarted: "This account already has a challenge. Existing history was not replaced."
        case .wrongOwner: "The saved challenge belongs to another account. It has not been reset."
        case .unsupportedVersion: "The saved challenge uses an unsupported format. It has not been reset."
        }
    }
}

/// One serialized writer per account. History and its outbound queue commit in
/// one atomic file, including acknowledgments. No network is needed to record.
public struct ChallengeStore {
    private struct Snapshot: Codable {
        var version: Int
        var challenge: Challenge
        var record: ChallengeRecord?
        var deviceID: String?
        var pendingIDs: Set<UUID>?
        var headerPending: Bool?
        var clockWarning: Bool?
    }
    private var snapshot: Snapshot?
    public var challenge: Challenge? { snapshot?.challenge }
    public var record: ChallengeRecord? { snapshot?.record }
    public var hasClockWarning: Bool { snapshot?.clockWarning ?? false }
    public var pendingCount: Int { pending.count + ((snapshot?.headerPending ?? false) ? 1 : 0) }
    public var pending: [ChallengeEvent] {
        guard let snapshot, let record = snapshot.record else { return [] }
        return snapshot.challenge.allActivities.filter { snapshot.pendingIDs!.contains($0.id) }
            .map { ChallengeEvent(ownerID: ownerID, challengeID: record.id, activity: $0) }
    }
    private let ownerID: UUID
    private let fileURL: URL
    /// Renewed whenever this value is read from disk or saves. Two values with the same mark
    /// hold the same history, queue, settings and flags.
    private var mark = UUID()

    /// Whether `other` is this same store with nothing read or saved in between: there is
    /// then nothing in it that this one does not show.
    package func isSame(as other: ChallengeStore) -> Bool { mark == other.mark }

    /// The file as it was when it was last known to hold exactly what saving `snapshot` writes:
    /// after this value's last save, or after a merge compared the two. Nil when that is not
    /// known, which is the case for a history that has only been read.
    private var written: FileState?

    /// Which file a path leads to and its state. A save replaces the file, so the file last
    /// written is still there exactly when none of these has changed.
    private struct FileState: Equatable {
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let modified: [Int]
        let born: [Int]
        let permissions: mode_t

        init?(_ file: URL) {
            var status = stat()
            guard stat(file.path, &status) == 0 else { return nil }
            device = status.st_dev
            inode = status.st_ino
            size = status.st_size
            modified = [status.st_mtimespec.tv_sec, status.st_mtimespec.tv_nsec]
            born = [status.st_birthtimespec.tv_sec, status.st_birthtimespec.tv_nsec]
            permissions = status.st_mode & 0o7777
        }
    }

    public init(ownerID: UUID, directory: URL) throws {
        self.ownerID = ownerID
        fileURL = directory.appendingPathComponent("challenge-\(ownerID.uuidString.lowercased()).json")
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        let data = try Data(contentsOf: fileURL)
        var saved = try JSONDecoder().decode(Snapshot.self, from: data)
        guard saved.version == 1 || saved.version == 2 else { throw ChallengeStoreError.unsupportedVersion }
        guard saved.challenge.ownerID == ownerID else { throw ChallengeStoreError.wrongOwner }
        if saved.version == 1 {
            // Validate before backing up. Never mutate/reset a corrupt file. The
            // exclusive copy preserves the exact original bytes before migration.
            try recoveryBackup()
            var migrated = Challenge(ownerID: ownerID, startDate: saved.challenge.startDate,
                                     timeZone: saved.challenge.timeZone)
            // Legacy records had only local append order. Stable migration tie
            // metadata preserves that order without changing IDs or timestamps.
            try migrated.merge(saved.challenge.allActivities.enumerated().map { index, a in
                Challenge.Activity(id: a.id, day: a.day, recordedAt: a.recordedAt, action: a.action,
                                   undonePourID: a.undonePourID, deviceID: String(format: "legacy-%020d", index))
            })
            saved = Snapshot(version: 2, challenge: migrated,
                             record: ChallengeRecord(ownerID: ownerID, startDate: migrated.startDate,
                                                     timeZone: migrated.timeZone),
                             deviceID: UUID().uuidString, pendingIDs: Set(migrated.allActivities.map(\.id)),
                             headerPending: true, clockWarning: false)
            try commit(saved)
        } else {
            // A version-2 snapshot written before per-challenge timezones decodes
            // both its challenge and record as Jersey. The zone is an additive
            // field, so it is written on the next commit without a migration backup.
            guard let record = saved.record, record.ownerID == ownerID,
                  record.startDate == saved.challenge.startDate,
                  record.timeZone == saved.challenge.timeZone.identifier,
                  saved.deviceID?.isEmpty == false, let pending = saved.pendingIDs,
                  pending.isSubset(of: Set(saved.challenge.allActivities.map(\.id))),
                  saved.headerPending != nil, saved.clockWarning != nil,
                  saved.challenge.allActivities.allSatisfy({ $0.deviceID?.isEmpty == false }) else {
                throw ChallengeSyncError.invalidRecord
            }
            snapshot = saved
        }
    }

    /// Targets other than the standard five become one `setWater` or `setTarget` event
    /// per changed value, dated the start day and committed with the settings, so setup
    /// is never half written. `now` is when they are recorded.
    public mutating func start(on date: Date, timeZone: TimeZone, targets: Challenge.Targets = .standard,
                               at now: Date = Date()) throws {
        guard challenge == nil else { throw ChallengeStoreError.alreadyStarted }
        guard Challenge.canonicalTimeZone(timeZone.identifier) != nil else { throw ChallengeSyncError.invalidRecord }
        let challenge = Challenge(ownerID: ownerID, startDate: date, timeZone: timeZone)
        var next = Snapshot(version: 2, challenge: challenge,
                            record: ChallengeRecord(ownerID: ownerID, startDate: challenge.startDate,
                                                    timeZone: challenge.timeZone),
                            deviceID: UUID().uuidString, pendingIDs: [], headerPending: true, clockWarning: false)
        for action in targets.changes() {
            let id = nextID(at: now, snapshot: next)
            try next.challenge.record(action, on: challenge.startDate, at: now, id: id, deviceID: next.deviceID)
            next.pendingIDs!.insert(id)
        }
        try commit(next)
    }

    @discardableResult
    public mutating func record(
        _ action: Challenge.Action, on date: Date, at now: Date, id: UUID? = nil
    ) throws -> UUID? {
        guard var next = snapshot else { throw ChallengeStoreError.notStarted }
        // Ordered IDs preserve explicit local order when the clock has identical
        // resolution for consecutive edits. Distributed ordering still uses only
        // (timestamp, device ID, event ID); explicit retry IDs are never changed.
        let eventID = id ?? nextID(at: now, snapshot: next)
        let result = try next.challenge.record(action, on: date, at: now, id: eventID, deviceID: next.deviceID)
        if let result {
            if !snapshot!.challenge.allActivities.contains(where: { $0.id == result }) {
                next.pendingIDs!.insert(result)
            }
            try commit(next)
        }
        return result
    }

    /// Several actions on one day in one commit: all of them are saved, or none (the
    /// Daily goals editor changes water and a slot together). Returns the recorded IDs;
    /// an action that changes nothing records nothing.
    @discardableResult
    public mutating func record(all actions: [Challenge.Action], on date: Date, at now: Date) throws -> [UUID] {
        guard var next = snapshot else { throw ChallengeStoreError.notStarted }
        var recorded: [UUID] = []
        for action in actions {
            let eventID = nextID(at: now, snapshot: next)
            if let result = try next.challenge.record(action, on: date, at: now, id: eventID, deviceID: next.deviceID) {
                next.pendingIDs!.insert(result)
                recorded.append(result)
            }
        }
        if !recorded.isEmpty { try commit(next) }
        return recorded
    }

    public mutating func merge(record remote: ChallengeRecord, events: [ChallengeEvent]) throws {
        guard remote.ownerID == ownerID else { throw ChallengeSyncError.wrongOwner }
        guard let adopted = remote.emptyChallenge else { throw ChallengeSyncError.invalidRecord }
        if let record, record != remote { throw ChallengeSyncError.conflictingChallenge }
        var next = snapshot ?? Snapshot(version: 2, challenge: adopted,
                                        record: remote, deviceID: UUID().uuidString, pendingIDs: [],
                                        headerPending: false, clockWarning: false)
        for event in events {
            guard event.ownerID == ownerID else { throw ChallengeSyncError.wrongOwner }
            guard event.challengeID == remote.id, event.id == event.activity.id,
                  event.activity.deviceID?.isEmpty == false, event.receiptDate != nil else {
                throw ChallengeSyncError.invalidRecord
            }
        }
        let historyChanged = try next.challenge.merging(events.map(\.activity))
        // Every sync refetches the full history, so the warning reflects only this
        // Mac's uploads that this merge acknowledges. It clears on the next merge
        // whose acknowledged uploads are clean, including a flag from an older file.
        let acknowledged = events.filter { next.pendingIDs!.contains($0.id) }
        for event in events { next.pendingIDs!.remove(event.id) }
        let settingsWerePending = next.headerPending
        let hadClockWarning = next.clockWarning
        next.headerPending = false
        next.clockWarning = acknowledged.contains(where: \.hasClockWarning)
        // Most syncs bring nothing: the history, the queue, the settings flag and the warning
        // are all as they were, so `next` is `snapshot`. If the file still holds that, saving it
        // again would write the same bytes over themselves.
        if snapshot != nil, !historyChanged, acknowledged.isEmpty, settingsWerePending == false,
           hadClockWarning == next.clockWarning, fileHolds(next) { return }
        try commit(next)
    }

    /// Whether the file is known to hold, byte for byte, what saving `next` would write, with
    /// the permissions a save leaves. True right after this value's own save while the file is
    /// untouched. A history that was only read is compared with its file once: an older file
    /// can differ (one from before challenges had a timezone gains it on its next save), and
    /// then the save goes ahead as it always did.
    private mutating func fileHolds(_ next: Snapshot) -> Bool {
        guard let state = FileState(fileURL), state.permissions == 0o600 else { return false }
        if let written { return written == state }
        guard let saved = try? Data(contentsOf: fileURL), let fresh = try? Self.encoded(next), saved == fresh,
              FileState(fileURL) == state else { return false }
        written = state
        return true
    }

    public func exportData() throws -> Data {
        guard let record, let challenge else { throw ChallengeStoreError.notStarted }
        return try ChallengeBackup(settings: record, activities: challenge.allActivities).encoded()
    }

    public func previewImport(_ data: Data) throws -> ChallengeBackup.Plan {
        guard let record, let challenge else { throw ChallengeStoreError.notStarted }
        return try ChallengeBackup.decode(data).plan(for: record, challenge: challenge)
    }

    /// Revalidate at confirmation time: sync or account state may have changed
    /// since preview. Import never acknowledges events or replaces device state.
    @discardableResult
    public mutating func importData(_ data: Data) throws -> URL {
        let plan = try previewImport(data)
        guard var next = snapshot else { throw ChallengeStoreError.notStarted }
        next.challenge = plan.merged
        next.pendingIDs!.formUnion(plan.newIDs)
        let backup = try recoveryBackup()
        try commit(next)
        return backup
    }

    @discardableResult
    private func recoveryBackup() throws -> URL {
        let stamp = Date().ISO8601Format().replacingOccurrences(of: ":", with: "-")
        let backup = fileURL.deletingLastPathComponent().appendingPathComponent(
            "\(fileURL.lastPathComponent).backup-\(stamp)-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: fileURL, to: backup)
        return backup
    }

    private func nextID(at date: Date, snapshot: Snapshot) -> UUID {
        let last = snapshot.challenge.allActivities.filter { $0.recordedAt == date && $0.deviceID == snapshot.deviceID }
            .map(\.id).max { $0.uuidString < $1.uuidString }
        guard let last else { return UUID() }
        var bytes = withUnsafeBytes(of: last.uuid) { Array($0) }
        for index in bytes.indices.reversed() {
            if bytes[index] < 255 { bytes[index] += 1; break }
            bytes[index] = 0
        }
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    private mutating func commit(_ next: Snapshot) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        try Self.encoded(next).write(to: fileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        snapshot = next
        mark = UUID()
        written = FileState(fileURL)
    }

    private static func encoded(_ snapshot: Snapshot) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(snapshot)
    }
}
