import BackgroundTasks
import ChallengeCore
import ChallengeSyncKit
import Observation
import SwiftUI
import WidgetKit

enum PhoneTab: Hashable { case today, history, account }

/// Device-local appearance: System follows iOS. Never synced.
enum AppearancePreference: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// The iPhone app's composition root: the shared auth, tracker and reminder models
/// (ChallengeSyncKit), wired to the phone's lifecycle.
@MainActor @Observable
final class PhoneApp {
    static let refreshTaskID = "app.daily-challenge.ios.refresh"
    /// The iPhone's own Keychain items; only session tokens are stored there.
    static let sessionStorage = SessionStorage(keychainService: "app.daily-challenge.ios.auth",
                                               storageKey: "daily-challenge-ios-session")
    static let appearanceKey = "appearancePreference"

    let auth: AuthModel
    let tracker: TrackerModel
    let reminders: WaterReminderController?
    /// What Today and Me say about sync (SyncStatus.swift).
    let syncStatus: SyncStatusModel
    var tab = PhoneTab.today
    var manageExtrasRequested = false

    func openWidgetURL(_ url: URL) {
        guard url.scheme == "daily-challenge", ["today", "extras"].contains(url.host) else { return }
        tab = .today
        manageExtrasRequested = url.host == "extras"
    }
    var appearance: AppearancePreference {
        didSet { defaults.set(appearance.rawValue, forKey: Self.appearanceKey) }
    }
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let schedulesRefresh: Bool
    /// The first-run welcome: its place and choices, kept in the same defaults (Welcome/WelcomeFlow.swift).
    let welcome: WelcomeFlow

    init(auth: AuthModel, tracker: TrackerModel, reminders: WaterReminderController?,
         defaults: UserDefaults, schedulesRefresh: Bool) {
        self.auth = auth
        self.tracker = tracker
        self.reminders = reminders
        syncStatus = SyncStatusModel(tracker: tracker)
        self.defaults = defaults
        welcome = WelcomeFlow(defaults: defaults)
        self.schedulesRefresh = schedulesRefresh
        appearance = AppearancePreference(rawValue: defaults.string(forKey: Self.appearanceKey) ?? "") ?? .system
        tracker.reminders = reminders
    }

    /// The real app: bundled configuration, the iPhone's Keychain items, local
    /// notifications that stay queued while the app is suspended.
    static func production() -> PhoneApp {
        let auth = AuthModel(storage: sessionStorage, missingConfiguration:
            "This build has no server configuration. Build it with .env.local at the repository root (docs/ios-testflight.md).")
        let reminders = WaterReminderController(
            defaults: .standard, center: NativeWaterNotificationCenter(wording: .iPhone),
            wording: .iPhone, policy: .queued)
        let shared = PhoneSharedStore.production()
        shared.onCommitted = { PhoneApp.widgetsNeedReload() }
        let app = PhoneApp(auth: auth, tracker: TrackerModel(access: shared), reminders: reminders,
                           defaults: .standard, schedulesRefresh: true)
        auth.onSessionChange { [weak app] owner in
            app?.tracker.activate(ownerID: owner)
            app?.tab = .today
        }
        auth.attachTracker(app.tracker)
        auth.start()
        return app
    }

    /// The shared history was committed: the widgets draw it again.
    nonisolated static func widgetsNeedReload() {
        WidgetCenter.shared.reloadAllTimelines()
        #if DEBUG
        if Thread.isMainThread { MainActor.assumeIsolated { notePerf("widgets.reload") } }
        #endif
    }

    /// Deletes the account on the server, then this iPhone's private and App Group copies
    /// of it; the widgets reload to the signed-out state. Nothing changes unless the
    /// server confirms (AuthModel.deleteAccount). Returns whether it was deleted.
    @discardableResult
    func deleteAccount() async -> Bool {
        let deleted = await auth.deleteAccount(removingLocalData: tracker.removeLocalData)
        if deleted {
            tab = .today
            WidgetCenter.shared.reloadAllTimelines()
        }
        return deleted
    }

    /// Foreground: catch up on the day, reminders and the server, as the Mac does when its popup opens.
    func becameActive() {
        reminders?.acknowledgeReminders()
        tracker.reload()
        tracker.refresh()
        tracker.requestSync()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Leaving the foreground: ask iOS for a later refresh so other devices' entries
    /// (and a goal met elsewhere) reach this phone and its queued reminders.
    func enteredBackground() {
        guard schedulesRefresh, auth.ownerID != nil else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// One background refresh: sync once, re-plan reminders, ask for the next refresh.
    func backgroundRefresh() async {
        enteredBackground()
        tracker.reload()
        tracker.refresh()
        await tracker.sync(force: true)
        WidgetCenter.shared.reloadAllTimelines()
        tracker.refreshReminders()
        await reminders?.settle()
    }
}
