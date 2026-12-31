import AppKit
import ChallengeCore
import ChallengeSyncKit
import SwiftUI

/// Me: who is signed in and the state of sync, this Mac's settings, your data and account,
/// Sign out, then About, separated by rules. Quit is the round key at the top. Sign-in itself stays in `ProofView`.
struct AccountView: View {
    @Bindable var auth: ProofModel
    let tracker: TrackerModel
    var version: String? = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    @Environment(\.trackerReduceMotionOverride) private var reduceMotionOverride
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(SoftwareUpdates.self) private var updates: SoftwareUpdates?
    @State var showsAdvanced = false
    @State private var signOutError: String?
    @State var changingPassword = false
    @State private var passwordError: String?
    @State private var passwordSaved = false

    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }

    var body: some View {
        VStack(spacing: 0) {
            you
                .padding(.horizontal, Theme.Size.sectionHorizontal)
                .padding(.vertical, Theme.Size.sectionVertical)
            HairlineDivider()
            VStack(spacing: 4) {
                if let reminders = tracker.reminders { WaterReminderSettingsView(model: reminders) }
                LaunchAtLoginSettings()
                AppearanceSettings()
                MacWidgetSettings()
            }
            .padding(.horizontal, Theme.Size.sectionHorizontal)
            .padding(.vertical, 10)
            HairlineDivider()
            VStack(spacing: 4) {
                DailyGoalsSettings(model: tracker)
                ExtrasSettingRow(model: tracker)
                BackupSettingsView(model: tracker)
                account
            }
            .padding(.horizontal, Theme.Size.sectionHorizontal)
            .padding(.vertical, 10)
            HairlineDivider()
            leave
                .padding(.horizontal, Theme.Size.sectionHorizontal)
                .padding(.vertical, Theme.Space.s)
            HairlineDivider()
            about
                .padding(.horizontal, Theme.Size.sectionHorizontal)
                .padding(.vertical, Theme.Space.s)
            if showsAdvanced {
                HairlineDivider()
                AdvancedDiagnosticsView(model: auth)
                    .padding(.horizontal, Theme.Size.sectionHorizontal)
                    .padding(.vertical, Theme.Space.s)
            }
        }
        .onChange(of: auth.ownerID) { _, _ in
            showsAdvanced = false
            signOutError = nil
            closePasswordForm()
            passwordSaved = false
        }
    }

    private var you: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                AppMark(size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(auth.signedInEmail ?? "Signed in").font(Theme.Fonts.appName).foregroundStyle(Theme.textPrimary)
                        .lineLimit(1).truncationMode(.middle)
                        .textSelection(.enabled)
                    Text(progress)
                        .font(Theme.Fonts.caption).foregroundStyle(Theme.textSecondary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 4)
                QuitKey()
            }
            sync
            if let warning = tracker.syncState.clockWarningText {
                Label(warning, systemImage: "clock.badge.exclamationmark")
                    .font(Theme.Fonts.caption).foregroundStyle(Theme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let skipped = tracker.skippedNotice {
                Label(skipped, systemImage: "exclamationmark.icloud")
                    .font(Theme.Fonts.caption).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var progress: String {
        guard let challenge = tracker.challenge else { return "Challenge not started yet" }
        return Self.progress(day: tracker.dayNumber, startDate: challenge.startDate, bestStreak: tracker.streaks?.best ?? 0,
                             dates: tracker.dates)
    }

    /// "Day 12 of 75 · started Sat 27 Sep". Past 75 the day count keeps going, as
    /// tracking does; "75 reached" only appears once a 75-day streak has happened.
    static func progress(day: Int, startDate: Date, bestStreak: Int, dates: ChallengeDates) -> String {
        let started = "started \(dates.label(startDate, format: "EEE d MMM"))"
        guard day > 75 else { return "Day \(day) of 75 · \(started)" }
        return "Day \(day)\(bestStreak >= 75 ? " · 75 reached" : "") · \(started)"
    }

    /// The state of sync in words, on a quiet tile, and the Sync now key.
    private var sync: some View {
        let state = tracker.syncState
        let failing = if case .unavailable = state { true } else { false }
        return HStack(spacing: 10) {
            Image(systemName: Self.syncSymbol(state)).font(.system(size: 15, weight: .bold))
                .foregroundStyle(failing ? Theme.danger : Self.syncDone(state) ? Theme.accent : Theme.greyInk)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(state.plainText).font(Theme.Fonts.link).monospacedDigit()
                .foregroundStyle(failing ? Theme.danger : Theme.textPrimary)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 4)
            if tracker.syncActive {
                Button("Sync now") { Task { await tracker.sync(force: true) } }
                    .buttonStyle(KeyStyle.plain(height: 32))
                    .disabled(tracker.isSyncing)
                    .help("Sync your challenge now")
            }
        }
        .padding(.leading, 12).padding(.trailing, 8)
        .frame(minHeight: 46)
        .background(RoundedRectangle(cornerRadius: Theme.Size.keyRadius, style: .continuous).fill(Theme.surface))
        .help(errorDetail(state) ?? "\(state.plainText). Your entries are saved on this Mac first, then copied to the server.")
    }

    static func syncSymbol(_ state: SyncState) -> String {
        switch state {
        case .synced(_, true): "clock.badge.exclamationmark"
        case .synced: "checkmark.icloud.fill"
        case .checking, .savedLocally: "icloud.and.arrow.up"
        case .awaitingCheck: "icloud"
        case .unavailable: "exclamationmark.icloud.fill"
        case .localOnly: "icloud.slash"
        }
    }

    static func syncDone(_ state: SyncState) -> Bool {
        if case .synced(_, false) = state { true } else { false }
    }

    private func errorDetail(_ state: SyncState) -> String? {
        guard case let .unavailable(pending, error) = state else { return nil }
        return "\(state.plainText). \(pending) change\(pending == 1 ? "" : "s") waiting on this Mac. Details: \(error)"
    }

    private var account: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                if changingPassword { closePasswordForm() } else { openPasswordForm() }
            } label: {
                SettingRow(symbol: "key", title: "Change password") {
                    if passwordSaved && !changingPassword {
                        Badge(symbol: "checkmark", text: "Changed", fill: Theme.doneTint, foreground: Theme.doneText)
                    }
                    Image(systemName: changingPassword ? "chevron.down" : "chevron.right")
                        .font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.textSecondary)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(auth.isBusy)
            .accessibilityHint(changingPassword ? "Hides the new password form" : "Shows a form to choose a new password")
            .help("Choose a new password for this account. Your other Macs stay signed in.")
            if changingPassword { passwordForm }
        }
    }

    /// Sign out: the way out of the account, never of the app (Quit is at the top of Me).
    private var leave: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task {
                    await auth.signOut()
                    if auth.ownerID != nil { signOutError = auth.errorMessage }
                }
            } label: { Label("Sign out on this Mac", systemImage: "rectangle.portrait.and.arrow.right") }
                .buttonStyle(KeyStyle.plain(height: 40, ink: Theme.danger, expands: true))
                .disabled(auth.isBusy)
                .help("Your other Macs stay signed in. Nothing is deleted.")
            if let signOutError {
                FieldError(text: "Couldn't sign out. \(signOutError)")
            }
        }
    }

    private enum PasswordField: Hashable { case new, repeated }
    @FocusState private var passwordFocus: PasswordField?

    private var passwordForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            InputField(symbol: "lock", placeholder: "New password", text: $auth.newPassword, secure: true,
                       contentType: .newPassword, focus: $passwordFocus, equals: .new) { passwordFocus = .repeated }
            InputField(symbol: "lock.shield", placeholder: "Repeat password", text: $auth.passwordConfirmation, secure: true,
                       invalid: !auth.passwordConfirmation.isEmpty && auth.newPassword != auth.passwordConfirmation,
                       contentType: .newPassword, focus: $passwordFocus, equals: .repeated, onSubmit: savePassword)
            if !auth.passwordConfirmation.isEmpty, auth.newPassword != auth.passwordConfirmation {
                FieldError(text: "The passwords don't match yet.")
            }
            RuleChips(password: auth.newPassword, confirmation: auth.passwordConfirmation)
            if let passwordError {
                FieldError(text: passwordError)
            }
            HStack {
                Button("Cancel", action: closePasswordForm).buttonStyle(KeyStyle.plain(height: 36))
                Spacer()
                if auth.isBusy { ProgressView().controlSize(.small) }
                Button("Save password", action: savePassword)
                    .buttonStyle(KeyStyle.primary(height: 36, expands: false))
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSavePassword)
            }
        }
        .disabled(auth.isBusy)
        .padding(.vertical, 6)
        .onAppear { passwordFocus = .new }
    }

    /// Version, update state and the Advanced (wrench) diagnostics toggle.
    private var about: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle").font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.textSecondary)
                .frame(width: 24).accessibilityHidden(true)
            Text(version ?? "Development build").font(Theme.Fonts.pill).foregroundStyle(Theme.textSecondary)
                .help("Daily Challenge \(version.map { "version \($0)" } ?? "development build")")
                .accessibilityLabel("Daily Challenge \(version.map { "Version \($0)" } ?? "Development build")")
            SoftwareUpdateSettings(updates: updates)
            Button {
                withAnimation(reduceMotion ? nil : .default) { showsAdvanced.toggle() }
            } label: { Image(systemName: "wrench.and.screwdriver") }
                .buttonStyle(RoundKeyStyle(look: showsAdvanced ? .chosen : .plain, size: 36))
                .help("Advanced: sync diagnostics for troubleshooting")
                .accessibilityLabel("Advanced")
                .accessibilityValue(showsAdvanced ? "Expanded" : "Collapsed")
                .accessibilityHint("Sync diagnostics for troubleshooting")
        }
    }

    private var canSavePassword: Bool {
        ProofModel.passwordProblem(auth.newPassword) == nil && auth.newPassword == auth.passwordConfirmation
    }

    private func openPasswordForm() {
        auth.newPassword = ""
        auth.passwordConfirmation = ""
        passwordError = nil
        passwordSaved = false
        changingPassword = true
    }

    /// Never leaves a typed password behind in the model.
    private func closePasswordForm() {
        auth.newPassword = ""
        auth.passwordConfirmation = ""
        passwordError = nil
        changingPassword = false
    }

    private func savePassword() {
        guard canSavePassword else { return }
        Task {
            if await auth.changePassword(new: auth.newPassword) {
                closePasswordForm()
                passwordSaved = true
            } else {
                passwordError = auth.errorMessage
            }
        }
    }
}
