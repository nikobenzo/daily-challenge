import ChallengeCore
import ChallengeSyncKit
import Foundation
import ReferenceCore
import ReferenceSyncKit
import Testing

// Does a sync pause between its fetch and its merge? At c419efb it never did: the merge followed
// the fetched history at once. Reading the receipt times on another thread added a wait there,
// and for a while every sync had it, also one with nothing to read, because the question was
// asked from a function that belongs to no actor. An independent reviewer found that with the
// probe below. These tests run the tracker with the `prepare` it comes with, which the stories
// of `TrackerSyncTests` replace.
//
// The probe: as the server hands over the history, a job is queued on the main actor. If the
// sync runs straight through, that job only gets its turn when the sync is over; if the sync
// waits anywhere before its merge, the job runs first and finds it still running.

/// A server that answers at once, without a wait of its own.
@MainActor private final class NewInline: ChallengeCore.ChallengeTransport {
    var record: ChallengeCore.ChallengeRecord?
    var rows: [ChallengeCore.ChallengeEvent] = []
    var onHistory: (() -> Void)?
    func fetchChallenge(ownerID: UUID) async throws -> ChallengeCore.ChallengeRecord? { record }
    func insertChallenge(_ record: ChallengeCore.ChallengeRecord) async throws { if self.record == nil { self.record = record } }
    func upload(_ events: [ChallengeCore.ChallengeEvent], ownerID: UUID) async throws {
        for event in events where !rows.contains(where: { $0.id == event.id }) {
            rows.append(.init(ownerID: event.ownerID, challengeID: event.challengeID, activity: event.activity,
                              receivedAt: serverTime(event.activity.recordedAt)))
        }
    }
    func fetchEvents(ownerID: UUID, challengeID: UUID) async throws -> ChallengeCore.RemoteEvents {
        onHistory?()
        return .init(events: rows, skipped: 0)
    }
}

@MainActor private final class OldInline: ReferenceCore.ChallengeTransport {
    var record: ReferenceCore.ChallengeRecord?
    var rows: [ReferenceCore.ChallengeEvent] = []
    var onHistory: (() -> Void)?
    func fetchChallenge(ownerID: UUID) async throws -> ReferenceCore.ChallengeRecord? { record }
    func insertChallenge(_ record: ReferenceCore.ChallengeRecord) async throws { if self.record == nil { self.record = record } }
    func upload(_ events: [ReferenceCore.ChallengeEvent], ownerID: UUID) async throws {
        for event in events where !rows.contains(where: { $0.id == event.id }) {
            rows.append(.init(ownerID: event.ownerID, challengeID: event.challengeID, activity: event.activity,
                              receivedAt: serverTime(event.activity.recordedAt)))
        }
    }
    func fetchEvents(ownerID: UUID, challengeID: UUID) async throws -> ReferenceCore.RemoteEvents {
        onHistory?()
        return .init(events: rows, skipped: 0)
    }
}

/// Today's tracker with a challenge, two glasses and everything sent: its next sync brings
/// nothing and has nothing to read.
@MainActor private func settled(at now: Date, in folder: URL) async -> (ChallengeSyncKit.TrackerModel, NewInline) {
    let model = ChallengeSyncKit.TrackerModel(directory: folder, clock: { now })
    let server = NewInline()
    model.configureSync(server)
    model.activate(ownerID: UUID())
    await model.sync(force: true)
    model.startChallenge(on: now, timeZone: jersey)
    model.addWater(); model.addWater()
    await model.sync(force: true)
    await model.sync(force: true)
    #expect(model.syncError == nil && model.store?.pendingCount == 0)
    return (model, server)
}

/// Whether a job queued on the main actor as the history arrives finds the sync still running.
@MainActor private func pausesBeforeItsMerge(_ model: ChallengeSyncKit.TrackerModel, _ server: NewInline) async -> Bool? {
    var midSync: Bool?
    server.onHistory = { Task { @MainActor in midSync = model.isSyncing } }
    await model.sync(force: true)
    server.onHistory = nil
    for _ in 0..<20 { await Task.yield() }
    #expect(model.syncError == nil)
    return midSync
}

@Test @MainActor func aSyncWithNothingToReadRunsFromItsFetchStraightIntoItsMergeAsItAlwaysDid() async {
    let now = Date(timeIntervalSince1970: 1_792_300_000)
    let newFolder = temporaryDirectory(), oldFolder = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: newFolder); try? FileManager.default.removeItem(at: oldFolder) }

    // Today's code, with the `prepare` it comes with, three syncs running.
    let (newModel, newServer) = await settled(at: now, in: newFolder)
    var today: [Bool?] = []
    for _ in 0..<3 { today.append(await pausesBeforeItsMerge(newModel, newServer)) }

    // The frozen copy of c419efb, the same way.
    let oldModel = ReferenceSyncKit.TrackerModel(directory: oldFolder, clock: { now })
    let oldServer = OldInline()
    oldModel.configureSync(oldServer)
    oldModel.activate(ownerID: UUID())
    await oldModel.sync(force: true)
    oldModel.startChallenge(on: now, timeZone: jersey)
    oldModel.addWater(); oldModel.addWater()
    await oldModel.sync(force: true)
    await oldModel.sync(force: true)
    #expect(oldModel.syncError == nil && oldModel.store?.pendingCount == 0)
    var before: Bool?
    oldServer.onHistory = { Task { @MainActor in before = oldModel.isSyncing } }
    await oldModel.sync(force: true)
    for _ in 0..<20 { await Task.yield() }

    // Neither pauses: the queued job found each sync over.
    #expect(before == false)
    #expect(today == [false, false, false], "a sync with nothing to read paused before its merge: \(today)")
}

@Test @MainActor func aGlassPouredAsTheHistoryArrivesWaitsForTheNextSyncOnlyAsItAlwaysDid() async {
    // What the pause cost: with nothing to read, nothing can come between the fetch and the merge,
    // so a tap can only land before the fetch returns (then it is merged over, kept, and sent by
    // the next sync, as at c419efb) or after the sync. Here a tap is queued as the history
    // arrives: it runs when the sync is over, and the sync it asks for sends it.
    let now = Date(timeIntervalSince1970: 1_792_300_000)
    let folder = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (model, server) = await settled(at: now, in: folder)
    var syncingAtTheTap: Bool?
    server.onHistory = {
        Task { @MainActor in
            syncingAtTheTap = model.isSyncing
            model.addWater()
        }
    }
    await model.sync(force: true)
    server.onHistory = nil
    for _ in 0..<20 { await Task.yield() }
    #expect(syncingAtTheTap == false, "the tap found the sync still running")
    #expect(model.store?.pendingCount == 1 && model.summary?.waterMillilitres == 1_350)
    await model.sync(force: true)
    #expect(model.syncError == nil && model.store?.pendingCount == 0 && server.rows.count == 3)
}

@Test @MainActor func aSyncWithMuchToReadWaitsWhileItIsReadOnAnotherThread() async throws {
    // The other side of the same probe, so that it is known to see a wait: thirty entries from
    // another device whose receipt times nothing has read yet (their moments are this test's own)
    // are worth another thread, and while they are read there the main actor is free.
    let now = Date(timeIntervalSince1970: 1_792_300_000)
    let folder = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (model, server) = await settled(at: now, in: folder)
    let owner = try #require(model.ownerID), record = try #require(model.store?.record)
    let day = try #require(model.challenge?.startDate)
    #expect(ChallengeCore.ChallengeEvent.unreadWorthAnotherThread <= 30)
    for number in 0..<30 {
        let recorded = now.addingTimeInterval(10 + Double(number) * 7)
        let received = Date(timeIntervalSince1970: 1_951_413_577 + Double(number) * 61.25)
        let activity = ChallengeCore.Challenge.Activity(id: UUID(), day: day, recordedAt: recorded, action: .pour(100 + number),
                                                        undonePourID: nil, deviceID: "another-device")
        server.rows.append(.init(ownerID: owner, challengeID: record.id, activity: activity, receivedAt: serverTime(received)))
    }
    #expect(ChallengeCore.ChallengeEvent.hasReceiptsWorthAnotherThread(in: server.rows))
    #expect(await pausesBeforeItsMerge(model, server) == true)
    // They were merged all the same, and are read now: nothing is left to go to another thread for.
    #expect(model.challenge?.allActivities.count == 32 && model.store?.pendingCount == 0)
    #expect(!ChallengeCore.ChallengeEvent.hasReceiptsWorthAnotherThread(in: server.rows))
}

@Test @MainActor func readingReceiptsWithoutAskingFirstIsAWaitEvenWithNothingToRead() async {
    // Why the question is asked on the main actor: `readReceipts` belongs to no actor, so only
    // calling it, as the tracker's `prepare` once did, leaves the main actor and comes back,
    // though it returns on its first line. Whoever makes `prepare` simpler again meets this.
    let now = Date(timeIntervalSince1970: 1_792_300_000)
    let folder = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let (model, server) = await settled(at: now, in: folder)
    #expect(!ChallengeCore.ChallengeEvent.hasReceiptsWorthAnotherThread(in: server.rows))
    #expect(await pausesBeforeItsMerge(model, server) == false)
    model.prepare = { await ChallengeCore.ChallengeEvent.readReceipts(of: $0) }
    #expect(await pausesBeforeItsMerge(model, server) == true)
}
