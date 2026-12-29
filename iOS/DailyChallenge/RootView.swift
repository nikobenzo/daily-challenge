import ChallengeSyncKit
import SwiftUI

/// Signed out, the welcome or account screens. Signed in, the flat tab bar with Today,
/// Journey and Me. Me stays reachable before a challenge exists.
struct RootView: View {
    @Bindable var app: PhoneApp
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let _ = noteUpdate("RootView")
        Group {
            if !app.auth.configurationReady {
                PhoneScreen {
                    PhoneHeader()
                    NoticeCard(symbol: "gearshape", title: "Configuration unavailable",
                               detail: app.auth.errorMessage ?? "This build cannot reach the server.") { EmptyView() }
                }
            } else if app.auth.ownerID == nil {
                // The first-run welcome on an iPhone never signed in; otherwise the auth screens.
                WelcomeSignedOut(app: app)
            } else {
                tabs.modifier(WelcomeSignedIn(app: app))
            }
        }
        .tint(Brand.accent)
        .onOpenURL { app.openWidgetURL($0) }
        .sheet(isPresented: Binding(
            get: { app.manageExtrasRequested && app.auth.ownerID != nil && app.tracker.challenge != nil },
            set: { if !$0 { app.manageExtrasRequested = false } }
        )) { PhoneManageExtrasView(tracker: app.tracker) }
        // Presentation clocks (jug, celebration) run only while the app is on screen.
        .environment(\.trackerPopupVisible, phase == .active)
        .environment(\.calendar, app.tracker.dates.calendar)
        .environment(\.timeZone, app.tracker.dates.timeZone)
        .onChange(of: app.auth.ownerID) { _, _ in
            app.tab = .today
        }
        #if DEBUG
        .onAppear {
            // The first screen is laid out; one turn of the main thread later it has been handed over to be drawn.
            PerfProbe.mark("launch.firstLayout")
            DispatchQueue.main.async { PerfProbe.mark("launch.firstFrame") }
        }
        #endif
        .onChange(of: app.tab) { _, tab in
            if tab == .today { app.tracker.showToday() }
            if tab == .history { app.tracker.selectHistoryDay(app.tracker.today) }
        }
        // Midnight in the challenge's zone rolls Today over while the app stays open. The watch is
        // started again each time the app becomes active or stops being so. Started once, it kept
        // the scene phase of the moment it began, before the app was active, found the app "not
        // active" every half minute for good, and never looked at the clock: the day stayed
        // yesterday's until the next tap.
        //
        // It looks at least every half minute and at midnight itself, and refreshes only when the
        // day has changed. Nothing on a screen depends on the time within a day, and a refresh
        // works Today's progress and Journey's path out again from the whole history.
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                let current = Date()
                let midnight = app.tracker.dates.calendar.dateInterval(of: .day, for: current)!.end
                do { try await Task.sleep(for: .seconds(max(0.1, min(30, midnight.timeIntervalSince(current))))) }
                catch { return }
                if app.tracker.dayHasChanged { app.tracker.refresh() }
            }
        }
    }

    /// The system `TabView` still owns the three screens (each keeps its place and state), but
    /// its glass bar is hidden: `BrandTabBar` is the bar people see and VoiceOver reads.
    private var tabs: some View {
        // TabView can discard an outer safe-area inset when its system bar is hidden.
        // Reserve the custom bar's actual height so the last row can scroll fully into view.
        VStack(spacing: 0) {
            TabView(selection: $app.tab) {
                Tab(value: PhoneTab.today) {
                    TodayTab(app: app).toolbarVisibility(.hidden, for: .tabBar)
                }
                Tab(value: PhoneTab.history) {
                    HistoryTab(app: app).toolbarVisibility(.hidden, for: .tabBar)
                }
                Tab(value: PhoneTab.account) {
                    AccountScreen(app: app).toolbarVisibility(.hidden, for: .tabBar)
                }
            }
            BrandTabBar(selection: $app.tab)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .background(Brand.ground.ignoresSafeArea())
    }
}

/// Today, or what stands in for it before a challenge: setup, the server check, or an
/// unreadable local history (never reset).
struct TodayTab: View {
    let app: PhoneApp

    var body: some View {
        let _ = noteUpdate("TodayTab")
        let tracker = app.tracker
        if tracker.store == nil {
            PhoneScreen {
                PhoneHeader()
                NoticeCard(symbol: "exclamationmark.triangle", title: "History unavailable",
                           detail: tracker.errorMessage ?? "Your saved data has not been reset.") {
                    Button("Try again") { tracker.reload() }.buttonStyle(SecondaryPillStyle(size: .compact, expands: false))
                }
            }
        } else if tracker.challenge == nil {
            if tracker.canStartChallenge {
                SetupScreen(tracker: tracker)
            } else {
                CheckingScreen(tracker: tracker)
            }
        } else {
            TodayScreen(tracker: tracker, sync: app.syncStatus) { app.tab = .history }
        }
    }
}

/// Setup waits for a successful server check, so an existing challenge is adopted, never duplicated.
struct CheckingScreen: View {
    let tracker: TrackerModel

    var body: some View {
        PhoneScreen {
            PhoneHeader { SyncChip(tracker: tracker) }
            NoticeCard(symbol: "icloud.and.arrow.down", title: "Checking for your existing challenge",
                       detail: "Setup needs a successful server check. Your Mac or another device may already have a challenge, and this iPhone will use it.") {
                Button { Task { await tracker.sync(force: true) } } label: {
                    Label("Check again", systemImage: "arrow.clockwise")
                }
                .buttonStyle(SecondaryPillStyle(size: .compact, expands: false))
                .disabled(tracker.isSyncing)
            }
            if let error = tracker.syncError {
                Text(error).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct HistoryTab: View {
    let app: PhoneApp

    var body: some View {
        let _ = noteUpdate("HistoryTab")
        if app.tracker.store == nil {
            TodayTab(app: app)
        } else if app.tracker.challenge == nil {
            PhoneScreen {
                PhoneHeader(title: "Journey")
                NoticeCard(symbol: "map", title: "Your journey starts on day 1",
                           detail: "Your path, your badges and every day you log show here once your challenge starts. Set it up on Today.") {
                    Button("Go to Today") { app.tab = .today }.buttonStyle(SecondaryPillStyle(size: .compact, expands: false))
                }
            }
        } else {
            HistoryScreen(tracker: app.tracker)
        }
    }
}
