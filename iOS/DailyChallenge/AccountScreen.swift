import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// Me (the Account tab): who is signed in and the challenge's progress, sync, the device's water
/// reminders and appearance, and sign out. Reminders and appearance stay on this iPhone. The sync
/// state lives here and nowhere else once a challenge is running (docs/ios-today.md).
struct AccountScreen: View {
    @Bindable var app: PhoneApp
    @State private var managingExtras = false
    @State private var managingGoals = false
    @State private var showingGuide = false
    @State private var confirmingSignOut = false
    @State private var deletingAccount = false
    @State private var signOutError: String?

    private var auth: AuthModel { app.auth }
    private var tracker: TrackerModel { app.tracker }

    var body: some View {
        let _ = noteUpdate("AccountScreen")
        PhoneScreen(spacing: 16) {
            PhoneHeader(title: "Me")
            RowGroup {
                you.padding(.bottom, 16)
                SectionSeparator()
                MeSyncRow(status: app.syncStatus, tracker: tracker).padding(.vertical, 8)
                    .id("fixture-account-sync")
                SectionSeparator()
                if let reminders = app.reminders {
                    PhoneReminderSettings(model: reminders).padding(.vertical, 6)
                    SectionSeparator()
                }
                AppearanceSetting(selection: $app.appearance).padding(.vertical, 12)
                SectionSeparator()
                Button { managingGoals = true } label: {
                    SettingRow(symbol: "target", title: "Daily goals") { RowChevron() }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(tracker.challenge == nil)
                .accessibilityHint("Change your water goal, glass size, activities, diet and reading from today")
                .accessibilityIdentifier("account-goals")
                .id("fixture-account-goals")
                SectionSeparator()
                Button { managingExtras = true } label: {
                    SettingRow(symbol: "checklist", title: "Extras") {
                        Text("\(tracker.activeExtras.count)/10").brandText(.body).monospacedDigit()
                            .foregroundStyle(Brand.textSecondary)
                        RowChevron()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(tracker.challenge == nil)
                .accessibilityLabel("Manage extras, \(tracker.activeExtras.count) of 10")
                .accessibilityIdentifier("account-extras")
                .id("fixture-account-extras")
                SectionSeparator()
                Button { showingGuide = true } label: {
                    SettingRow(symbol: "questionmark.circle", title: ProgressGuide.title) { RowChevron() }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(tracker.challenge == nil)
                .accessibilityHint(ProgressGuide.hint)
                .accessibilityIdentifier("account-guide")
                SectionSeparator()
                Button { app.welcome.startReplay() } label: {
                    SettingRow(symbol: "play.circle", title: "Play the welcome again") { RowChevron() }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Replays the first-run scenes. Nothing is changed.")
                .accessibilityIdentifier("account-welcome-replay")
                SectionSeparator()
                signOut
                if let signOutError {
                    FieldError(text: "Couldn't sign out. \(signOutError)")
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 12)
                }
                SectionSeparator()
                deleteAccount
                SectionSeparator()
                SettingRow(symbol: "info.circle", title: "Version") {
                    Text(version).brandText(.body).monospacedDigit().foregroundStyle(Brand.textSecondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .sheet(isPresented: $managingExtras) { PhoneManageExtrasView(tracker: tracker) }
        .sheet(isPresented: $managingGoals) { PhoneDailyGoalsView(tracker: tracker) }
        .sheet(isPresented: $deletingAccount) { DeleteAccountView(app: app) }
        .sheet(isPresented: $showingGuide) {
            if let progress = tracker.challenge?.progress(asOf: tracker.now) { ProgressGuideSheet(progress: progress) }
        }
        #if DEBUG
        .onAppear {
            deletingAccount = PhoneFixtures.showingDeletion
            managingGoals = PhoneFixtures.showingGoals
        }
        #endif
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    // MARK: You

    private var you: some View {
        HStack(spacing: 14) {
            Circle().fill(Brand.accent)
                .frame(width: 56, height: 56)
                .overlay { Text(initial).brandText(.title).fontWeight(.heavy).foregroundStyle(Brand.onAccent) }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(auth.signedInEmail ?? "Signed in").brandText(.headline).foregroundStyle(Brand.text)
                    .lineLimit(1).minimumScaleFactor(0.7).truncationMode(.middle)
                    .accessibilityIdentifier("account-email")
                Text(progress).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var initial: String {
        auth.signedInEmail?.first(where: \.isLetter).map { String($0).uppercased() } ?? "?"
    }

    /// "Day 12 of 75 · started Sat 27 Sep", worded as on the Mac.
    private var progress: String {
        guard let challenge = tracker.challenge else { return "Challenge not started yet" }
        let started = "started \(tracker.dates.label(challenge.startDate, format: "EEE d MMM"))"
        let day = tracker.dayNumber
        guard day > 75 else { return "Day \(day) of 75 · \(started)" }
        return "Day \(day)\((tracker.streaks?.best ?? 0) >= 75 ? " · 75 reached" : "") · \(started)"
    }

    // MARK: Sign out and delete account

    private var signOut: some View {
        Button { confirmingSignOut = true } label: {
            SettingRow(symbol: "rectangle.portrait.and.arrow.right", title: "Sign out on this iPhone", tint: Brand.danger) {
                if auth.isBusy { ProgressView() }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(auth.isBusy)
        .accessibilityHint("Your other devices stay signed in. Nothing is deleted.")
        .accessibilityIdentifier("account-sign-out")
        .confirmationDialog("Sign out on this iPhone?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) {
                Task {
                    await auth.signOut()
                    signOutError = auth.ownerID != nil ? auth.errorMessage : nil
                }
            }
        } message: {
            Text("Your entries stay on the server and on your other devices. Entries not yet synced stay on this iPhone until you sign in again.")
        }
    }

    private var deleteAccount: some View {
        Button { deletingAccount = true } label: {
            SettingRow(symbol: "trash", title: "Delete account", tint: Brand.danger) { RowChevron() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(auth.isBusy || auth.accountDeletion == nil)
        .accessibilityHint("Permanently deletes your account and all its challenge history. Asks you to confirm twice.")
        .accessibilityIdentifier("account-delete")
        .id("fixture-account-delete")
    }
}

/// Sync on Me: the state in words with the time, and "Sync now". It shows `SyncStatusModel`'s
/// calm reading of the tracker: a sync that finishes quickly leaves "Synced at 19:27" standing, and
/// "Syncing" shows only once one has run for about a second, or when the person asked for it.
struct MeSyncRow: View {
    let status: SyncStatusModel
    let tracker: TrackerModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var iconColumn = 28.0

    var body: some View {
        let _ = noteUpdate("MeSyncRow")
        let state = status.shown
        let clockAhead = status.problem == .clockAhead
        let failing = if case .unavailable = state { true } else { false }
        let synced = if case .synced = state { !clockAhead } else { false }
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        VStack(alignment: .leading, spacing: 8) {
            layout {
                HStack(spacing: 14) {
                    Image(systemName: SyncStatusWords.symbol(state, clockAhead: clockAhead))
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(synced ? Brand.accent : failing || clockAhead ? Brand.detail : Brand.text)
                        .frame(width: iconColumn)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sync").brandText(.bodyStrong).foregroundStyle(Brand.text)
                        Text(SyncStatusWords.line(state)).brandText(.footnote).monospacedDigit()
                            .foregroundStyle(failing ? Brand.danger : Brand.textSecondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Sync: \(SyncStatusWords.line(state))")
                    .accessibilityIdentifier("sync-status")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if tracker.syncActive {
                    // It keeps its look while a sync runs, so nothing here blinks every half minute.
                    Button("Sync now") { status.syncNow() }
                        .buttonStyle(SecondaryPillStyle(size: .compact, expands: false))
                        .accessibilityHint("Syncs your challenge now")
                        .accessibilityIdentifier("sync-now")
                }
            }
            .frame(minHeight: 48)
            if case let .unavailable(pending, error) = state {
                Text(SyncStatusWords.failureDetail(pending: pending, error: error))
                    .brandText(.footnote).foregroundStyle(Brand.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("sync-detail")
            }
            if clockAhead {
                Label(SyncStatusWords.clockAhead, systemImage: "clock.badge.exclamationmark").brandText(.footnote)
                    .foregroundStyle(Brand.danger).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("sync-clock")
            }
            if let skipped = tracker.skippedNotice {
                Label(skipped, systemImage: "exclamationmark.triangle").brandText(.footnote)
                    .foregroundStyle(Brand.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Delete account, step one of two: what is deleted and where, before the final alert.
/// Nothing is deleted anywhere unless the server confirms; a failure keeps the account,
/// this iPhone's session and every local entry, and says so.
struct DeleteAccountView: View {
    let app: PhoneApp
    @Environment(\.dismiss) private var dismiss
    @State private var confirming = false
    @State private var failure: String?
    @ScaledMetric(relativeTo: .body) private var iconWidth = 24.0

    private var auth: AuthModel { app.auth }
    private var email: String { auth.signedInEmail ?? "This account" }

    var body: some View {
        NavigationStack {
            PhoneScreen {
                VStack(alignment: .leading, spacing: 16) {
                    IconDisc(symbol: "trash", tint: Brand.danger)
                        .padding(.top, 8)
                    Text("Delete your account?").brandText(.title)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(email).brandText(.body).foregroundStyle(Brand.textSecondary)
                        .lineLimit(1).truncationMode(.middle)
                        .accessibilityIdentifier("delete-account-email")
                    VStack(alignment: .leading, spacing: 14) {
                        point("person.crop.circle.badge.xmark", "Your account is deleted. You can't sign in to it again.")
                        point("icloud.slash", "All your synced challenge history (every day, pour, habit, diet mark and extra) "
                              + "is permanently deleted from the server, for every device.")
                        point("iphone", "This iPhone's copy is removed now, \(unsynced).")
                        point("laptopcomputer", "Your other devices can no longer sync it and are signed out.")
                    }
                    Label("This can't be undone.", systemImage: "exclamationmark.triangle.fill")
                        .brandText(.bodyStrong).foregroundStyle(Brand.danger)
                    if let failure {
                        FieldError(text: failure).accessibilityIdentifier("delete-account-error")
                    }
                    Button(role: .destructive) { failure = nil; confirming = true } label: {
                        HStack(spacing: 8) {
                            if auth.isBusy { ProgressView() }
                            Text(auth.isBusy ? "Deleting account…" : "Delete account…")
                        }
                    }
                    .buttonStyle(SecondaryPillStyle(tone: .danger))
                    .disabled(auth.isBusy)
                    .accessibilityIdentifier("delete-account-continue")
                    Button("Keep my account") { dismiss() }
                        .buttonStyle(PrimaryPillStyle())
                        .disabled(auth.isBusy)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Delete account").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(auth.isBusy) }.sharedBackgroundVisibility(.hidden)
            }
            .alert("Delete your account permanently?", isPresented: $confirming) {
                Button("Delete account", role: .destructive) {
                    Task {
                        if await app.deleteAccount() { dismiss() } else { failure = auth.errorMessage }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("\(email) and all its challenge history will be deleted from the server and from this iPhone. "
                     + "This can't be undone.")
            }
        }
        .brandSheet()
        .interactiveDismissDisabled(auth.isBusy)
        #if DEBUG
        // The alert can present only once the sheet has finished presenting.
        .task {
            guard PhoneFixtures.showingDeletionConfirmation else { return }
            try? await Task.sleep(for: .milliseconds(800))
            confirming = true
        }
        #endif
    }

    private var unsynced: String {
        let pending = app.tracker.store?.pendingCount ?? 0
        return switch pending {
        case 0: "including anything not yet synced"
        case 1: "including 1 change not yet synced"
        default: "including \(pending) changes not yet synced"
        }
    }

    private func point(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).brandText(.body).foregroundStyle(Brand.text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Brand.textSecondary).frame(width: iconWidth)
        }
    }
}

/// Water reminders on this iPhone: on/off, interval and the daily window, in the
/// challenge's zone. Permission is asked only when reminders are turned on.
struct PhoneReminderSettings: View {
    @Bindable var model: WaterReminderController

    var body: some View {
        let interval = model.settings.intervalMinutes
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: setting(\.enabled)) {
                HStack(spacing: 14) {
                    Image(systemName: "bell").font(.system(size: 19, weight: .semibold)).frame(width: 28)
                        .accessibilityHidden(true)
                    Text("Water reminders").brandText(.bodyStrong)
                }
                .foregroundStyle(Brand.text)
            }
            .toggleStyle(BrandToggleStyle())
            .frame(minHeight: 48)
            .accessibilityHint(Self.details(timeZone: model.timeZone))
            .accessibilityIdentifier("reminders-toggle")
            if model.settings.enabled {
                let dailyLimit = WelcomeWords.remindersADay(model.settings)
                BrandStepper(value: setting(\.intervalMinutes), range: model.policy.intervalRange, step: 15) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Every \(interval) min").brandText(.body).foregroundStyle(Brand.text)
                            .monospacedDigit()
                        Text("Up to \(dailyLimit) a day").brandText(.footnote).foregroundStyle(Brand.textSecondary)
                    }
                }
                .accessibilityValue("Every \(interval) minutes, up to \(dailyLimit) a day")
                DatePicker(selection: time(\.startMinute), displayedComponents: .hourAndMinute) {
                    Text("From").brandText(.body).foregroundStyle(Brand.text)
                }
                DatePicker(selection: time(\.endMinute), displayedComponents: .hourAndMinute) {
                    Text("Until").brandText(.body).foregroundStyle(Brand.text)
                }
            }
            Text(model.status).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("reminders-status")
            Text(Self.details(timeZone: model.timeZone)).brandText(.footnote).foregroundStyle(Brand.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let error = model.errorMessage { FieldError(text: error) }
        }
        .environment(\.timeZone, model.timeZone)
        .environment(\.calendar, Challenge.calendar(for: model.timeZone))
    }

    static func details(timeZone: TimeZone) -> String {
        "Times are \(ChallengeDates.city(timeZone)) time, your challenge's time zone. Reminders stop for the day once "
            + "that day's water goal is met; a goal met on another device stops them here once this iPhone syncs. This setting stays on this iPhone."
    }

    private func setting<Value>(_ keyPath: WritableKeyPath<WaterReminderSettings, Value>) -> Binding<Value> {
        Binding(get: { model.settings[keyPath: keyPath] }, set: { value in
            var settings = model.settings
            settings[keyPath: keyPath] = value
            model.update(settings)
        })
    }

    private func time(_ keyPath: WritableKeyPath<WaterReminderSettings, Int>) -> Binding<Date> {
        // A fixed day without a transition in the zone represents a wall-clock preference.
        let calendar = Challenge.calendar(for: model.timeZone)
        let day = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        return Binding(get: {
            calendar.date(byAdding: .minute, value: model.settings[keyPath: keyPath], to: day)!
        }, set: { date in
            let components = calendar.dateComponents([.hour, .minute], from: date)
            var settings = model.settings
            settings[keyPath: keyPath] = components.hour! * 60 + components.minute!
            model.update(settings)
        })
    }
}
