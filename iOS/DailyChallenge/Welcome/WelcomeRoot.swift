import ChallengeSyncKit
import SwiftUI

// Where the welcome meets the rest of the app (RootView): what a signed-out iPhone shows, and
// what happens once an account is signed in.

/// Signed out. An iPhone that has never been welcomed opens the scenes, and its account step is
/// the existing account screens; an iPhone that has been signed in before shows the sign-in form.
struct WelcomeSignedOut: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let app: PhoneApp

    var body: some View {
        let flow = app.welcome
        ZStack {
            switch flow.signedOutRoute(sessionRestored: app.auth.sessionRestored) {
            case .waiting:
                // The saved session is being read: the launch screen's own ground.
                Brand.ground.ignoresSafeArea()
            case .scenes:
                WelcomeView(app: app)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94, anchor: .bottom)))
            case .account:
                WelcomeAccountStep(app: app)
                    .transition(.opacity)
            case .signIn:
                AuthScreen(auth: app.auth, app: app)
            }
        }
        // A relaunch during the account step returns to the form (or the code screen) it left.
        .onChange(of: app.auth.sessionRestored, initial: true) { _, restored in
            if restored { flow.restoreAccountStep(auth: app.auth) }
        }
        .onChange(of: app.auth.authStep) { _, step in flow.noteAccountStep(step) }
    }
}

/// The existing account screens, entered from the welcome: Back returns to the scenes with every
/// choice kept, and one sentence says why an account is asked for.
struct WelcomeAccountStep: View {
    let app: PhoneApp
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let flow = app.welcome
        AuthScreen(auth: app.auth, app: app, intro: flow.draft?.readyToStart == true ? WelcomeWords.accountIntro : nil)
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack {
                    Button {
                        withAnimation(WelcomeLook.change(reduceMotion: reduceMotion)) { flow.leaveAccount(auth: app.auth) }
                    } label: {
                        Label("Back", systemImage: "chevron.left").labelStyle(.titleAndIcon)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(TextLinkStyle())
                    .disabled(app.auth.isBusy)
                    .accessibilityHint("Back to the welcome. Your choices are kept.")
                    .accessibilityIdentifier("welcome-account-back")
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Brand.Metric.margin)
                .background(Brand.ground)
            }
    }
}

/// Why the account is asked for, above the account form.
struct WelcomeAccountIntro: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BrandMark(height: 34, shadow: false)
                .accessibilityHidden(true)
            Text(text).brandText(.bodyStrong).foregroundStyle(Brand.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Brand.surface))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("welcome-account-intro")
    }
}

/// Signed in: hands the welcome's choices to the tracker when it may start a challenge, and
/// shows the last scene, a wait for the server check, or a replay, over the app.
struct WelcomeSignedIn: ViewModifier {
    let app: PhoneApp
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Everything the hand-over depends on: any change asks the flow to look again.
    private struct Moment: Equatable {
        var owner: UUID?
        var trackerOwner: UUID?
        var opened: Bool
        var started: Bool
        var mayStart: Bool
    }

    func body(content: Content) -> some View {
        let flow = app.welcome, tracker = app.tracker
        let moment = Moment(owner: app.auth.ownerID, trackerOwner: tracker.ownerID, opened: tracker.store != nil,
                            started: tracker.challenge != nil, mayStart: tracker.canStartChallenge)
        // The server check is running for choices that wait to start: it shows in the welcome's
        // own look. An unreadable history keeps Today's own notice in view instead.
        let waiting = flow.draft?.readyToStart == true && flow.finale == nil && tracker.store != nil
        content
            .allowsHitTesting(!flow.coversApp && !waiting)
            .accessibilityHidden(flow.coversApp || waiting)
            .overlay {
                ZStack {
                    if flow.coversApp {
                        WelcomeView(app: app)
                            // The last scene folds away into Today.
                            .transition(.asymmetric(insertion: .opacity,
                                                    removal: reduceMotion ? .opacity
                                                        : .opacity.combined(with: .scale(scale: 0.9, anchor: .top))))
                            .accessibilityElement(children: .contain)
                            .accessibilityAddTraits(.isModal)
                    } else if waiting {
                        WelcomeChecking(app: app)
                            .transition(.opacity)
                            .accessibilityElement(children: .contain)
                            .accessibilityAddTraits(.isModal)
                    }
                }
                // A scene that is folding away is only a picture of itself: it stays until its
                // spring has quite settled, nearly two seconds, and used to take every touch
                // meant for Today under it until then.
                .allowsHitTesting(flow.coversApp || waiting)
            }
            .onChange(of: moment, initial: true) { _, _ in
                flow.resolve(auth: app.auth, tracker: tracker)
            }
    }
}

/// Between the account and day 1: the existing server check, which decides whether this account
/// already has a challenge. Nothing starts until it has answered.
struct WelcomeChecking: View {
    let app: PhoneApp
    /// The jug walks on the spot while the check runs (it stands still with Reduce Motion).
    @State private var cue: JugCue? = JugCue(.walk)

    var body: some View {
        let tracker = app.tracker
        ZStack {
            Brand.ground.ignoresSafeArea()
            VStack(spacing: 16) {
                WelcomeJug(millilitres: 0, mood: .pouring, cue: cue)
                    .frame(width: 170 * WelcomeJug.aspect, height: 170)
                    .padding(.bottom, 16)
                Text("Checking your account").brandText(.title)
                    .foregroundStyle(Brand.text)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("We’ll look for a challenge on this account before starting yours. If we find one, you’ll carry on where you left off.")
                    .brandText(.body).foregroundStyle(Brand.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if let error = tracker.syncError {
                    FieldError(text: error)
                    Button { Task { await tracker.sync(force: true) } } label: {
                        Label("Check again", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(SecondaryPillStyle(size: .regular, expands: false))
                    .disabled(tracker.isSyncing)
                    .accessibilityIdentifier("welcome-check-again")
                } else {
                    ProgressView().tint(Brand.accent)
                }
            }
            .padding(.horizontal, Brand.Metric.margin * 1.5)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // A way out when the server cannot be reached: the app's own check and setup form.
            Button {
                withAnimation(WelcomeLook.crossFade) { app.welcome.abandon(reminders: app.reminders) }
            } label: { Text("Set up by hand instead").frame(minHeight: 48) }
                .buttonStyle(TextLinkStyle())
                .accessibilityHint("Drops the choices you made in the welcome and opens the app.")
                .accessibilityIdentifier("welcome-set-up-by-hand")
                .padding(.bottom, 8)
        }
        .onChange(of: tracker.syncError == nil) { _, running in
            cue = JugCue(running ? .walk : .idle)
        }
    }
}
