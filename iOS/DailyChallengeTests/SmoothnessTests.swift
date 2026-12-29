import ChallengeCore
import ChallengeSyncKit
import Foundation
import Testing
@testable import Daily_Challenge

// What keeps the app smooth, pinned as counts (docs/ios-performance.md). Nothing here reads a
// clock: a count that grows is a cause coming back, whatever the machine.

private final class Count: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func add() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}

/// One phone on the storage the real app uses, in a folder of its own, counting what it asks of
/// the widgets.
@MainActor private final class Phone {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("smooth-\(UUID().uuidString)")
    let shared: PhoneSharedStore
    let tracker: TrackerModel
    let widgetReloads = Count()

    init(owner: UUID) {
        shared = PhoneSharedStore(root: directory.appendingPathComponent("group"))
        tracker = TrackerModel(directory: directory, clock: { PhoneFixtures.now }, access: shared)
        shared.onCommitted = { [widgetReloads] in widgetReloads.add() }
        tracker.activate(ownerID: owner)
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }
}

@MainActor private func server() -> FixtureServer {
    let server = FixtureServer()
    server.delay = .zero
    return server
}

@Test @MainActor func aTickReloadsTheWidgetsOnceAndASyncWithNothingNewReloadsNone() async throws {
    let phone = Phone(owner: UUID()); defer { phone.remove() }
    phone.tracker.startChallenge(on: PhoneFixtures.now, timeZone: PhoneFixtures.zone)
    // Not automatic: the test asks for each sync, so nothing here depends on timing.
    phone.tracker.configureSync(server())
    await phone.tracker.sync(force: true)
    let before = phone.widgetReloads.value

    phone.tracker.toggle(.walk)
    #expect(phone.widgetReloads.value == before + 1)

    // The sync uploads the tick and hears it back: four transactions, nothing new to draw.
    await phone.tracker.sync(force: true)
    #expect(phone.tracker.syncError == nil && phone.tracker.store?.pendingCount == 0)
    #expect(phone.widgetReloads.value == before + 1)
    await phone.tracker.sync(force: true)
    phone.tracker.reload()
    #expect(phone.widgetReloads.value == before + 1)

    phone.tracker.addWater()
    phone.tracker.undoWater()
    #expect(phone.widgetReloads.value == before + 3)
}

@Test @MainActor func anEntryFromAnotherDeviceReloadsTheWidgetsOnce() async throws {
    let owner = UUID(), remote = server()
    let phone = Phone(owner: owner), other = Phone(owner: owner); defer { phone.remove(); other.remove() }
    phone.tracker.startChallenge(on: PhoneFixtures.now, timeZone: PhoneFixtures.zone)
    phone.tracker.configureSync(remote)
    other.tracker.configureSync(remote)
    await phone.tracker.sync(force: true)
    await other.tracker.sync(force: true)
    #expect(other.tracker.challenge != nil)
    other.tracker.addWater()
    await other.tracker.sync(force: true)
    let before = phone.widgetReloads.value

    await phone.tracker.sync(force: true)
    #expect(phone.tracker.summary?.waterMillilitres == 450)
    #expect(phone.widgetReloads.value == before + 1)
}

@Test @MainActor func startingAChallengeAndChangingAccountReloadTheWidgets() throws {
    let owner = UUID()
    let phone = Phone(owner: owner); defer { phone.remove() }
    let opened = phone.widgetReloads.value
    #expect(opened == 1)
    phone.tracker.startChallenge(on: PhoneFixtures.now, timeZone: PhoneFixtures.zone)
    #expect(phone.widgetReloads.value == opened + 1)
    phone.tracker.activate(ownerID: nil)
    #expect(phone.widgetReloads.value == opened + 2)
    phone.tracker.activate(ownerID: owner)
    #expect(phone.widgetReloads.value == opened + 3)
}
