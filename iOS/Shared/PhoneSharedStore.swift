import ChallengeCore
import ChallengeSyncKit
import Darwin
import Foundation

/// Contains no credentials or user-facing account information.
struct PhoneSharedAccount: Codable, Equatable {
    let ownerID: UUID
    let generation: UUID
    let challengeID: UUID?
}

enum PhoneSharedStoreError: LocalizedError {
    case unavailable, staleAccount, relocationConflict, protectedData
    var errorDescription: String? {
        switch self {
        case .unavailable: "Shared storage is unavailable. Open Daily Challenge after unlocking your iPhone. The App Group capability must be enabled for this build."
        case .staleAccount: "The active account changed. Open Daily Challenge to continue."
        case .relocationConflict: "Storage recovery is needed: the old and shared histories differ. Both copies have been kept. Do not start a new challenge; retain both copies for recovery."
        case .protectedData: "Shared history is protected until your iPhone has been unlocked. Open Daily Challenge after unlocking."
        }
    }
}

/// The phone and future extension share this stable lock inode. flock handles
/// other processes; the static mutex serializes independent accessors in this one.
/// Neither the lock nor the mutex spans an async/network operation.
final class PhoneSharedStore: TrackerStoreAccess, @unchecked Sendable {
    static let groupID = "group.app.daily-challenge.ios"
    private let root: URL?
    private let legacy: URL?
    private let available: () -> Bool
    private let afterCopy: () throws -> Void
    private var binding: PhoneSharedAccount?
    /// The history as this accessor last read or wrote it, for `history(ownerID:root:)`.
    private var remembered: Remembered?
    /// How often `history(ownerID:root:)` had to read and decode the file. Tests pin it.
    private(set) var historyReads = 0
    /// What the folder held when this accessor last flushed it, for `transaction(ownerID:)`.
    private var flushed: [String: FileMark]?
    /// The app reloads the widgets here: after the account changes, and after a transaction that
    /// changed the history.
    var onCommitted: (() -> Void)?

    init(root: URL?, legacy: URL? = nil, available: @escaping () -> Bool = { true },
         afterCopy: @escaping () throws -> Void = {}) {
        self.root = root
        self.legacy = legacy
        self.available = available
        self.afterCopy = afterCopy
    }

    @MainActor static func production() -> PhoneSharedStore {
        let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
        return PhoneSharedStore(root: container?.appendingPathComponent("ChallengeHistory", isDirectory: true),
                                legacy: TrackerModel.defaultDirectory)
    }

    /// Clear visibility *before* attempting to open another account. A failed
    /// relocation/open never leaves a prior account visible to an extension.
    func activate(ownerID: UUID?) throws -> ChallengeStore? {
        defer { onCommitted?() }
        return try locked { root in
            binding = nil
            remembered = nil
            flushed = nil
            try writeAccount(nil, root: root)
            try relocate(root: root)
            guard let ownerID else { return nil }
            let store = try history(ownerID: ownerID, root: root)
            let account = PhoneSharedAccount(ownerID: ownerID, generation: UUID(), challengeID: store.record?.id)
            try protectFiles(root)
            remember(store, ownerID: ownerID, root: root)
            try writeAccount(account, root: root)
            flushed = folderState(root)
            binding = account
            return store
        }
    }

    func transaction<Result>(ownerID: UUID, _ operation: (inout ChallengeStore) throws -> Result) throws -> (ChallengeStore, Result) {
        try locked { root in
            guard let binding, binding.ownerID == ownerID,
                  try readAccount(root) == binding else { throw PhoneSharedStoreError.staleAccount }
            var store = try history(ownerID: ownerID, root: root)
            guard store.record?.id == binding.challengeID else { throw PhoneSharedStoreError.staleAccount }
            let before = Published(store)
            let result = try operation(&store)
            let updated = PhoneSharedAccount(ownerID: ownerID, generation: binding.generation, challengeID: store.record?.id)
            try protectFiles(root)
            // Only now: setting the files' attributes again is a change of the file's state too.
            // (If it throws, the older copy stays remembered with the older state, and the next
            // use reads the file.)
            remember(store, ownerID: ownerID, root: root)
            // Every transaction used to end by putting the published account in place again and
            // flushing it and the folder. That flush of the folder is also what carries a history
            // saved a moment ago (by this transaction, by a widget button, by anyone) to the disk,
            // so it stays wherever something was saved: a tick is flushed in its own transaction,
            // exactly as before. It is left out only when the folder holds what it held at this
            // accessor's last flush and the account, read at the top of this transaction and
            // found equal to `binding`, is left as it is: then there is nothing to carry to the
            // disk, four times in every sync that brings nothing.
            let holds = folderState(root)
            if updated != binding || holds == nil || holds != flushed {
                try writeAccount(updated, root: root)
                flushed = holds
            }
            self.binding = updated
            // One sync is four transactions, and most transactions only read: the widgets are
            // told when there is something new for them to draw, not every time.
            if Published(store) != before { onCommitted?() }
            return (store, result)
        }
    }

    /// What the widgets draw of a history. Entries are only ever added (a correction or an undo
    /// is one more entry), so their number, with the challenge they belong to, tells whether a
    /// transaction changed anything a widget shows. Uploads acknowledged by a sync do not.
    private struct Published: Equatable {
        let challenge: UUID?
        let entries: Int

        init(_ store: ChallengeStore) {
            challenge = store.record?.id
            entries = store.challenge?.allActivities.count ?? 0
        }
    }

    func observeCompletion(ownerID: UUID, now: Date, localCompletionDay: Date?, localExtrasDay: Date?) throws -> CompletionCelebration? {
        try locked { root in
            guard let binding, binding.ownerID == ownerID, try readAccount(root) == binding else {
                throw PhoneSharedStoreError.staleAccount
            }
            let store = try history(ownerID: ownerID, root: root)
            guard store.record?.id == binding.challengeID else { throw PhoneSharedStoreError.staleAccount }
            guard let challenge = store.challenge, let record = store.record else { return nil }
            let ledger = CelebrationLedger(file: root.appendingPathComponent("celebrations-\(ownerID.uuidString).json", isDirectory: false))
            let result = ledger.observe(challenge, challengeID: record.id, now: now,
                                        localCompletionDay: localCompletionDay, localExtrasDay: localExtrasDay)
            try protectFiles(root)
            remember(store, ownerID: ownerID, root: root)
            return result
        }
    }

    /// After the account is deleted on the server: unpublish it (widgets then show the
    /// signed-out state and refuse its pending taps), then remove its history, queue,
    /// backups and celebration ledger from the group, any relocation stage and the
    /// app's private pre-group folder. Other accounts' files stay.
    func removeAccountData(ownerID: UUID) throws {
        defer { onCommitted?() }
        try locked { root in
            if binding?.ownerID == ownerID { binding = nil }
            remembered = nil
            flushed = nil
            // Unreadable metadata is cleared too rather than leaving the removal undone.
            let published = try? readAccount(root)
            if published == nil || published?.ownerID == ownerID { try writeAccount(nil, root: root) }
            let stage = root.appendingPathComponent("relocation-stage", isDirectory: true)
            try TrackerModel.removeAccountFiles(ownerID: ownerID, in: [
                root, stage, stage.appendingPathComponent("originals", isDirectory: true)
            ] + (legacy.map { [$0] } ?? []))
        }
    }

    /// Future consumers receive only the published account; never enumerate files
    /// to select an owner. Stale actions must supply this exact opaque binding.
    func readActive() throws -> (PhoneSharedAccount, ChallengeStore)? {
        try locked { root in
            guard let account = try readAccount(root) else { return nil }
            let store = try ChallengeStore(ownerID: account.ownerID, directory: root)
            guard store.record?.id == account.challengeID else { throw PhoneSharedStoreError.staleAccount }
            return (account, store)
        }
    }

    func transaction<Result>(account: PhoneSharedAccount, _ operation: (inout ChallengeStore) throws -> Result) throws -> (ChallengeStore, Result) {
        try locked { root in
            guard try readAccount(root) == account else { throw PhoneSharedStoreError.staleAccount }
            var store = try ChallengeStore(ownerID: account.ownerID, directory: root)
            guard store.record?.id == account.challengeID else { throw PhoneSharedStoreError.staleAccount }
            let result = try operation(&store)
            try protectFiles(root)
            try writeAccount(PhoneSharedAccount(ownerID: account.ownerID, generation: account.generation,
                                               challengeID: store.record?.id), root: root)
            return (store, result)
        }
    }

    /// Widget actions carry only the opaque generation and challenge identity from a
    /// rendered entry, never an owner: the owner comes from published metadata read
    /// under the same lock. Metadata is unchanged because events never change the record.
    func transaction<Result>(generation: UUID, challengeID: UUID, _ operation: (inout ChallengeStore) throws -> Result) throws -> (ChallengeStore, Result) {
        try locked { root in
            guard let account = try readAccount(root), account.generation == generation,
                  account.challengeID == challengeID else { throw PhoneSharedStoreError.staleAccount }
            var store = try ChallengeStore(ownerID: account.ownerID, directory: root)
            guard store.record?.id == challengeID else { throw PhoneSharedStoreError.staleAccount }
            let result = try operation(&store)
            try protectFiles(root)
            return (store, result)
        }
    }

    // MARK: The history, read once

    /// One tick used to read and decode the whole history twice, and the sync after it eight
    /// times more, each on the main thread. The file is replaced whole on every save, here and
    /// in the widgets' process, so a file that is still the one last read holds what was last
    /// read: only a changed file is read again. Always called under the lock.
    ///
    /// Who else writes the file, and how each is seen (SmoothnessTests):
    /// - a widget button (`WidgetActionRecorder`, in the widgets' process) and any other accessor
    ///   in this process save through `ChallengeStore`, which replaces the file: another inode;
    /// - this app in the background (a refresh) is this same accessor;
    /// - an account that is activated again, relocated or removed forgets the copy outright;
    /// - nothing in the app writes into the file in place. If something ever does, the file's
    ///   size, modification time or change time differs (the change time moves on any write and
    ///   cannot be put back), and it is read again.
    private struct Remembered {
        let ownerID: UUID
        let file: FileIdentity
        let store: ChallengeStore
    }

    /// Which file a path leads to, and its state: a save replaces the file (another inode, born
    /// at another time), and a write into it in place changes its size or its times. The change
    /// time is the one a writer cannot set: it moves on every write, also on one that keeps the
    /// size and puts the modification time back. It moves when the file's permissions or
    /// protection are set as well, which is why the state is taken after `protectFiles`.
    private struct FileIdentity: Equatable {
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let modifiedSeconds: Int
        let modifiedNanoseconds: Int
        let changedSeconds: Int
        let changedNanoseconds: Int
        let bornSeconds: Int
        let bornNanoseconds: Int

        init?(_ file: URL) {
            var status = stat()
            guard stat(file.path, &status) == 0 else { return nil }
            device = status.st_dev
            inode = status.st_ino
            size = status.st_size
            modifiedSeconds = status.st_mtimespec.tv_sec
            modifiedNanoseconds = status.st_mtimespec.tv_nsec
            changedSeconds = status.st_ctimespec.tv_sec
            changedNanoseconds = status.st_ctimespec.tv_nsec
            bornSeconds = status.st_birthtimespec.tv_sec
            bornNanoseconds = status.st_birthtimespec.tv_nsec
        }
    }

    /// The account's history file, as `ChallengeStore` names it. A different name would only
    /// mean nothing is remembered and every use reads the file, as before. (Here and for the
    /// other files of the folder the path is said to be a file's: left to find out, `URL` asks
    /// the disk each time whether the name is a folder, in every use of the store.)
    private func historyFile(ownerID: UUID, root: URL) -> URL {
        root.appendingPathComponent("challenge-\(ownerID.uuidString.lowercased()).json", isDirectory: false)
    }

    /// The account's history: the copy in memory when the file on disk is still the one it came
    /// from, else read and checked afresh.
    private func history(ownerID: UUID, root: URL) throws -> ChallengeStore {
        if let remembered, remembered.ownerID == ownerID,
           FileIdentity(historyFile(ownerID: ownerID, root: root)) == remembered.file {
            return remembered.store
        }
        remembered = nil
        // Someone else wrote the file (also into it in place, which only its change time may
        // show): whatever the folder holds is owed a flush by the transaction that ends next.
        flushed = nil
        historyReads += 1
        let store = try ChallengeStore(ownerID: ownerID, directory: root)
        remember(store, ownerID: ownerID, root: root)
        return store
    }

    /// `store` is what the file holds now: it was just read, or just saved by a transaction
    /// (`ChallengeStore` keeps exactly what it wrote).
    private func remember(_ store: ChallengeStore, ownerID: UUID, root: URL) {
        remembered = FileIdentity(historyFile(ownerID: ownerID, root: root)).map {
            Remembered(ownerID: ownerID, file: $0, store: store)
        }
    }

    /// One file of the folder as a flush left it: which file the name leads to, its size and
    /// when it was last written. Not when its permissions were last set: they are set again in
    /// every use of the store, and that is nothing to flush.
    private struct FileMark: Equatable {
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let modifiedSeconds: Int
        let modifiedNanoseconds: Int
    }

    /// Everything in the folder that a flush of the folder carries to the disk: the histories,
    /// the celebrations, backups, whatever is added later. Not the published account, which is
    /// only ever written together with its own flush (`durableWrite`), nor the lock, which holds
    /// nothing. A file that cannot be read counts as a difference each time.
    private func folderState(_ root: URL) -> [String: FileMark]? {
        let folder = root.path
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return nil }
        var state: [String: FileMark] = [:]
        for name in names where name != "active-account.json" && name != "shared.lock" {
            var status = stat()
            guard stat("\(folder)/\(name)", &status) == 0 else { return nil }
            state[name] = FileMark(device: status.st_dev, inode: status.st_ino, size: status.st_size,
                                   modifiedSeconds: status.st_mtimespec.tv_sec, modifiedNanoseconds: status.st_mtimespec.tv_nsec)
        }
        return state
    }

    private func locked<Result>(_ body: (URL) throws -> Result) throws -> Result {
        guard available() else { throw PhoneSharedStoreError.protectedData }
        guard let root else { throw PhoneSharedStoreError.unavailable }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication,
                                                             .posixPermissions: 0o700])
        return try TrackerStoreLock(file: root.appendingPathComponent("shared.lock", isDirectory: false)).withLock {
            try body(root)
        }
    }

    private func readAccount(_ root: URL) throws -> PhoneSharedAccount? {
        let file = root.appendingPathComponent("active-account.json", isDirectory: false)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try JSONDecoder().decode(PhoneSharedAccount?.self, from: Data(contentsOf: file))
    }

    private func writeAccount(_ account: PhoneSharedAccount?, root: URL) throws {
        try durableWrite(JSONEncoder().encode(account), to: root.appendingPathComponent("active-account.json", isDirectory: false))
    }

    private func durableWrite(_ data: Data, to file: URL) throws {
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        let fd = open(file.path, O_RDONLY)
        guard fd >= 0 else { throw POSIXError(.EIO) }
        defer { close(fd) }
        guard fsync(fd) == 0 else { throw POSIXError(.EIO) }
        let dir = open(file.deletingLastPathComponent().path, O_RDONLY)
        guard dir >= 0 else { throw POSIXError(.EIO) }
        defer { close(dir) }
        guard fsync(dir) == 0 else { throw POSIXError(.EIO) }
    }

    private func protectFiles(_ root: URL) throws {
        for file in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication,
                                                  .posixPermissions: 0o600], ofItemAtPath: file.path)
        }
    }

    /// Stage exact originals, validate/migrate only the stage, then copy validated
    /// bytes without replacing any differing destination. Keep the stage across
    /// interruptions (especially version-1 migration's generated identities).
    /// Originals are never modified. Appearance/reminder UserDefaults stay local.
    private func relocate(root: URL) throws {
        let marker = root.appendingPathComponent("relocation-complete.json")
        if FileManager.default.fileExists(atPath: marker.path) { return }
        let stage = root.appendingPathComponent("relocation-stage", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: stage, withIntermediateDirectories: true,
                               attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        let stagedMarker = stage.appendingPathComponent("validated.json")
        if !fm.fileExists(atPath: stagedMarker.path) {
            // An incomplete preparation is safe to repeat: no destination commits
            // happen until the full staged snapshot set has validated.
            for file in try fm.contentsOfDirectory(at: stage, includingPropertiesForKeys: nil) { try fm.removeItem(at: file) }
            let originals = stage.appendingPathComponent("originals", isDirectory: true)
            try fm.createDirectory(at: originals, withIntermediateDirectories: true,
                                   attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            if let legacy, fm.fileExists(atPath: legacy.path) {
                for source in try fm.contentsOfDirectory(at: legacy, includingPropertiesForKeys: nil)
                    where relevant(source.lastPathComponent) {
                    let data = try Data(contentsOf: source)
                    try durableWrite(data, to: originals.appendingPathComponent(source.lastPathComponent))
                    try durableWrite(data, to: stage.appendingPathComponent(source.lastPathComponent))
                }
            }
            try validateStores(stage)
            // ChallengeStore can migrate a legacy snapshot during validation.
            // Flush those resulting bytes before marking this stage reusable.
            for file in try fm.contentsOfDirectory(at: stage, includingPropertiesForKeys: nil) where relevant(file.lastPathComponent) {
                try durableWrite(Data(contentsOf: file), to: file)
            }
            try durableWrite(Data("true".utf8), to: stagedMarker)
        }
        // Do not silently use an older stage if an older app changed its private
        // history during recovery. Preserve everything and require recovery.
        if let legacy, fm.fileExists(atPath: legacy.path) {
            let originals = stage.appendingPathComponent("originals", isDirectory: true)
            let oldFiles = try fm.contentsOfDirectory(at: legacy, includingPropertiesForKeys: nil).filter { relevant($0.lastPathComponent) }
            let savedFiles = try fm.contentsOfDirectory(at: originals, includingPropertiesForKeys: nil)
            guard Set(oldFiles.map(\.lastPathComponent)) == Set(savedFiles.map(\.lastPathComponent)) else {
                throw PhoneSharedStoreError.relocationConflict
            }
            for source in oldFiles {
                guard try Data(contentsOf: source) == Data(contentsOf: originals.appendingPathComponent(source.lastPathComponent)) else {
                    throw PhoneSharedStoreError.relocationConflict
                }
            }
        }
        let files = try fm.contentsOfDirectory(at: stage, includingPropertiesForKeys: nil).filter { relevant($0.lastPathComponent) }
        // Preflight every file before committing any of them.
        for source in files {
            let destination = root.appendingPathComponent(source.lastPathComponent)
            if fm.fileExists(atPath: destination.path), try Data(contentsOf: source) != Data(contentsOf: destination) {
                throw PhoneSharedStoreError.relocationConflict
            }
        }
        for source in files {
            let destination = root.appendingPathComponent(source.lastPathComponent)
            if !fm.fileExists(atPath: destination.path) {
                try durableWrite(Data(contentsOf: source), to: destination)
                try afterCopy()
            }
        }
        try validateStores(root)
        try durableWrite(Data("true".utf8), to: marker)
        try fm.removeItem(at: stage)
    }

    private func relevant(_ name: String) -> Bool {
        name.hasPrefix("challenge-") || name.hasPrefix("celebrations-")
    }

    private func validateStores(_ directory: URL) throws {
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            let name = file.lastPathComponent
            guard name.hasPrefix("challenge-"), name.hasSuffix(".json") else { continue }
            let identifier = String(name.dropFirst("challenge-".count).dropLast(".json".count))
            guard let owner = UUID(uuidString: identifier) else { throw ChallengeSyncError.invalidRecord }
            _ = try ChallengeStore(ownerID: owner, directory: directory)
        }
    }
}
