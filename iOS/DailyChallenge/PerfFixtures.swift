#if DEBUG
import ChallengeCore
import ChallengeSyncKit
import Foundation
import WidgetKit

/// Debug builds only: what a fixture needs to be measured as the real app runs
/// (docs/ios-performance.md). The ordinary fixtures keep their history in a private folder with a
/// clock that stands still, which skips most of what a tap costs in the real app.
///
/// - `-fixture todayLived`: day 60 as a person logs it. Each of the 59 days behind today has nine
///   glasses and the four marks, so the history is about 780 entries, not the 60 of `todayStreak`.
/// - `-fixture todayLivedLong`: the same person on day 120, with a history twice that size (about
///   1,560 entries): what is still quick at 780 entries and slow at twice as many grows too fast.
/// - `-fixture-store shared` on any fixture with a challenge: the seeded history is opened as the
///   real app opens it, through `PhoneSharedStore` (the lock, the account file, a widget reload
///   after every commit), and the clock runs. Each use of the store is counted (`PerfProbe`).
/// - `-fixture-store reopen`: opens what the last `shared` launch left, without seeding. This is a
///   second launch: what a returning person's launch costs.
extension PhoneFixtures {
    enum StoreMode: String { case shared, reopen }

    static var storeMode: StoreMode? {
        let arguments = ProcessInfo.processInfo.arguments
        guard isFixtureLaunch, let index = arguments.firstIndex(of: "-fixture-store"), index + 1 < arguments.count else { return nil }
        return StoreMode(rawValue: arguments[index + 1])
    }

    static let fixtureOwner = UUID(uuidString: "6F1C2A43-0B55-4B5E-9F3D-2C1A7E9B4D10")!

    /// One folder for the shared-store fixtures, so `reopen` finds what `shared` left.
    static var sharedStoreDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("daily-challenge-fixture-shared", isDirectory: true)
    }

    /// How far the running clock has been moved on by hand: days that went by while a test watched
    /// (`PerfProbe.drive`).
    static var clockShift: TimeInterval = 0
    /// Days that go by the next time the app is in the background.
    static var daysAway = 0

    /// The fixture's afternoon, moving on with the real clock from the moment of launch.
    static func runningClock() -> () -> Date {
        let launched = Date()
        return { now.addingTimeInterval(clockShift + Date().timeIntervalSince(launched)) }
    }

    /// A tracker on `directory` that stores as the real app does.
    static func sharedTracker(directory: URL, clock: @escaping () -> Date) -> TrackerModel {
        let store = PhoneSharedStore(root: directory)
        // As `PhoneApp.production` does after every commit.
        store.onCommitted = { PhoneApp.widgetsNeedReload() }
        return TrackerModel(directory: directory, clock: clock, access: CountingStoreAccess(store))
    }

    /// `-fixture-store shared`: the app again, on the history `seeded` has just written.
    static func reopenShared(_ seeded: PhoneApp, defaults: UserDefaults, directory: URL) -> PhoneApp {
        let tracker = sharedTracker(directory: directory, clock: runningClock())
        let app = PhoneApp(auth: seeded.auth, tracker: tracker, reminders: seeded.reminders, defaults: defaults,
                           schedulesRefresh: false)
        app.tab = seeded.tab
        tracker.activate(ownerID: seeded.auth.ownerID)
        return app
    }

    /// `-fixture-store reopen`: no seeding, only what a launch does with a history already on disk.
    static func reopenedApp(defaults: UserDefaults) -> PhoneApp {
        let clock = runningClock()
        defaults.set(true, forKey: WelcomeFlow.doneKey)
        let auth = AuthModel(fixtureOwnerID: fixtureOwner, email: "sam@example.com", now: clock)
        let reminders = WaterReminderController(defaults: defaults, center: FixtureNotificationCenter(),
                                                wording: .iPhone, policy: .queued, clock: clock)
        let tracker = sharedTracker(directory: sharedStoreDirectory, clock: clock)
        let app = PhoneApp(auth: auth, tracker: tracker, reminders: reminders, defaults: defaults, schedulesRefresh: false)
        PerfProbe.mark("launch.beforeActivate")
        tracker.activate(ownerID: fixtureOwner)
        PerfProbe.mark("launch.activated")
        if let mode = syncMode, tracker.challenge != nil { connect(tracker, mode) }
        if let tab = requestedTab {
            app.tab = tab
            if tab == .history { tracker.selectHistoryDay(tracker.today) }
        }
        return app
    }

    /// The days behind `todayLived` (59 of them) and `todayLivedLong` (119): nine glasses and the
    /// four marks on each, one save a day.
    static func seedLivedHistory(into store: inout ChallengeStore, days: Int = 59, day: (Int) -> Date) {
        try? store.start(on: day(-days), timeZone: zone, at: day(-days))
        let lived: [Challenge.Action] = Array(repeating: .pour(450), count: 9)
            + [.setHabit(.workout, completed: true), .setHabit(.walk, completed: true), .setDiet(.clean),
               .setHabit(.bibleReading, completed: true)]
        for offset in -days ... -1 {
            _ = try? store.record(all: lived, on: day(offset), at: day(offset).addingTimeInterval(8 * 3_600))
        }
    }
}

/// Counts each use of the store on its way through, and changes nothing.
final class CountingStoreAccess: TrackerStoreAccess {
    private let store: PhoneSharedStore
    init(_ store: PhoneSharedStore) { self.store = store }

    private func note(_ name: StaticString) { MainActor.assumeIsolated { notePerf(name) } }

    func observeCompletion(ownerID: UUID, now: Date, localCompletionDay: Date?, localExtrasDay: Date?) throws -> CompletionCelebration? {
        note("store.observeCompletion")
        return try store.observeCompletion(ownerID: ownerID, now: now, localCompletionDay: localCompletionDay,
                                           localExtrasDay: localExtrasDay)
    }

    func activate(ownerID: UUID?) throws -> ChallengeStore? {
        note("store.activate")
        return try store.activate(ownerID: ownerID)
    }

    func transaction<Result>(ownerID: UUID, _ operation: (inout ChallengeStore) throws -> Result) throws -> (ChallengeStore, Result) {
        note("store.transaction")
        return try store.transaction(ownerID: ownerID, operation)
    }

    func removeAccountData(ownerID: UUID) throws { try store.removeAccountData(ownerID: ownerID) }
}
#endif
