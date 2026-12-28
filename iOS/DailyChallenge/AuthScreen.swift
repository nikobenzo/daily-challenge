import ChallengeSyncKit
import SwiftUI

/// Signed out: sign in, create an account, or reset a password with an emailed code.
/// The same flow and rules as the Mac (`AuthModel`); passwords are never stored.
struct AuthScreen: View {
    @Bindable var auth: AuthModel
    let app: PhoneApp
    /// Entered from the first-run welcome: one sentence on why an account is asked for.
    var intro: String?
    @FocusState private var focus: Field?

    enum Field: Hashable { case email, password, confirmation, code, newPassword }

    var body: some View {
        PhoneScreen {
            BrandLogo(layout: .stacked, size: 30)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 20)
            VStack(alignment: .leading, spacing: 16) {
                if let intro, auth.authStep == .createAccount || auth.authStep == .signIn {
                    WelcomeAccountIntro(text: intro)
                }
                hero
                if let notice = auth.notice {
                    Label(notice, systemImage: auth.authStep.isCode ? "envelope.badge" : "info.circle")
                        .brandText(.footnote).foregroundStyle(Brand.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("auth-notice")
                }
                if let error = auth.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .brandText(.footnote).foregroundStyle(Brand.danger)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("Error: \(error)")
                        .accessibilityIdentifier("auth-error")
                }
                form
            }
            .disabled(auth.isBusy)
            .frame(maxWidth: .infinity, alignment: .leading)
            SectionSeparator()
            AppearanceSetting(selection: Bindable(app).appearance)
        }
        .onChange(of: auth.authStep) { _, _ in focus = nil }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(auth.authStep.title).brandText(.display)
                .foregroundStyle(Brand.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("auth-title")
            Text(auth.authStep.subtitle).brandText(.body).foregroundStyle(Brand.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var form: some View {
        switch auth.authStep {
        case .signIn:
            emailField
            PhoneField(symbol: "lock", placeholder: "Password", text: $auth.password, secure: true,
                       contentType: .password, focus: $focus, field: .password, submit: submitSignIn)
            primary("Sign in", enabled: !auth.email.isEmpty && !auth.password.isEmpty,
                    action: submitSignIn)
            links {
                Button("Create account") { auth.show(.createAccount) }.buttonStyle(TextLinkStyle())
                    .accessibilityIdentifier("auth-create-account")
            } trailing: {
                Button("Forgot password?") { auth.show(.forgotPassword) }.buttonStyle(TextLinkStyle())
            }
        case .createAccount:
            emailField
            PhoneField(symbol: "lock", placeholder: "Choose a password", text: $auth.password, secure: true,
                       contentType: .newPassword, focus: $focus, field: .password) { focus = .confirmation }
            PhoneField(symbol: "lock.shield", placeholder: "Repeat password", text: $auth.passwordConfirmation, secure: true,
                       contentType: .newPassword, focus: $focus, field: .confirmation, submit: submitSignUp)
            PasswordRules(password: auth.password, confirmation: auth.passwordConfirmation)
            primary("Create account", enabled: canCreateAccount, action: submitSignUp)
            backToSignIn
        case .forgotPassword:
            emailField
            primary("Send code", enabled: !auth.email.isEmpty, action: submitResetRequest)
            backToSignIn
        case .confirmSignUp:
            codeField(submit: submitConfirmation)
            primary("Confirm email", enabled: AuthModel.isCompleteCode(auth.code),
                    action: submitConfirmation)
            links {
                Button("Different email") { auth.show(.createAccount) }.buttonStyle(TextLinkStyle())
            } trailing: {
                ResendControl(auth: auth)
            }
        case .resetPassword:
            codeField { focus = .newPassword }
            PhoneField(symbol: "lock", placeholder: "New password", text: $auth.newPassword, secure: true,
                       contentType: .newPassword, focus: $focus, field: .newPassword) { focus = .confirmation }
            PhoneField(symbol: "lock.shield", placeholder: "Repeat password", text: $auth.passwordConfirmation, secure: true,
                       contentType: .newPassword, focus: $focus, field: .confirmation, submit: submitReset)
            PasswordRules(password: auth.newPassword, confirmation: auth.passwordConfirmation)
            primary("Save new password", enabled: canReset, action: submitReset)
            links {
                backToSignIn
            } trailing: {
                ResendControl(auth: auth)
            }
        }
    }

    private var emailField: some View {
        PhoneField(symbol: "envelope", placeholder: "Email", text: $auth.email, contentType: .username,
                   keyboard: .emailAddress, focus: $focus, field: .email) {
            if auth.authStep == .forgotPassword { submitResetRequest() } else { focus = .password }
        }
    }

    private func codeField(submit: @escaping () -> Void) -> some View {
        PhoneField(symbol: "number", placeholder: "Code from the email", text: $auth.code, contentType: .oneTimeCode,
                   keyboard: .numberPad, monospaced: true, focus: $focus, field: .code, submit: submit)
            .onChange(of: auth.code) { _, value in
                let digits = String(value.filter(\.isNumber).filter(\.isASCII).prefix(AuthModel.codeLengths.upperBound))
                if digits != value { auth.code = digits }
            }
            .accessibilityHint("\(AuthModel.codeLengths.lowerBound) to \(AuthModel.codeLengths.upperBound) digits")
    }

    private func primary(_ title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if auth.isBusy { ProgressView().tint(Brand.onAccent) }
                Text(title)
            }
        }
        .buttonStyle(PrimaryPillStyle(size: .large))
        .disabled(!enabled || auth.isBusy)
        .accessibilityIdentifier("auth-primary")
    }

    private var backToSignIn: some View {
        Button { auth.show(.signIn) } label: { Label("Back to sign in", systemImage: "chevron.left") }
            .buttonStyle(TextLinkStyle())
    }

    /// Two links at either end of a row; one above the other when they do not fit (large text).
    private func links<Leading: View, Trailing: View>(@ViewBuilder _ leading: () -> Leading,
                                                      @ViewBuilder trailing: () -> Trailing) -> some View {
        let first = leading(), second = trailing()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { first; Spacer(minLength: 12); second }
            VStack(alignment: .leading, spacing: 4) { first; second }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private var canCreateAccount: Bool {
        !auth.email.isEmpty && AuthModel.passwordProblem(auth.password) == nil && auth.password == auth.passwordConfirmation
    }

    private var canReset: Bool {
        AuthModel.isCompleteCode(auth.code) && AuthModel.passwordProblem(auth.newPassword) == nil
            && auth.newPassword == auth.passwordConfirmation
    }

    private func submitSignIn() {
        guard !auth.email.isEmpty, !auth.password.isEmpty else { return }
        Task { await auth.signIn() }
    }

    private func submitSignUp() {
        guard canCreateAccount else { return }
        Task { await auth.signUp(email: auth.email, password: auth.password) }
    }

    private func submitResetRequest() {
        guard !auth.email.isEmpty else { return }
        Task { await auth.requestPasswordReset(email: auth.email) }
    }

    private func submitConfirmation() {
        guard AuthModel.isCompleteCode(auth.code) else { return }
        Task { await auth.confirmSignUp(code: auth.code) }
    }

    private func submitReset() {
        guard canReset else { return }
        Task { await auth.completePasswordReset(code: auth.code, newPassword: auth.newPassword) }
    }
}

extension AuthStep {
    var title: String {
        switch self {
        case .signIn: "Sign in"
        case .createAccount: "Create account"
        case .forgotPassword: "Reset password"
        case .confirmSignUp: "Enter the code"
        case .resetPassword: "New password"
        }
    }

    var subtitle: String {
        switch self {
        case .signIn: "Use your Daily Challenge email and password. The same account works on your iPhone and your Macs."
        case .createAccount: "Choose the email and password you'll use on every device. We'll email you a code to confirm it's yours."
        case .forgotPassword: "Enter the email you signed up with and we'll send you a code."
        case .confirmSignUp(let email), .resetPassword(let email):
            "We sent a code to \(email). Codes expire, so use the one in the newest email. Check your spam folder if it hasn't arrived."
        }
    }

    var isCode: Bool {
        switch self {
        case .confirmSignUp, .resetPassword: true
        case .signIn, .createAccount, .forgotPassword: false
        }
    }
}

/// The brand's field with a leading glyph, and an eye to show a password.
struct PhoneField: View {
    let symbol: String
    let placeholder: String
    @Binding var text: String
    var secure = false
    var contentType: UITextContentType?
    var keyboard: UIKeyboardType = .default
    var monospaced = false
    let focus: FocusState<AuthScreen.Field?>.Binding
    let field: AuthScreen.Field
    var submit: () -> Void = {}
    @State private var reveal = false

    var body: some View {
        let focused = focus.wrappedValue == field
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(focused ? Brand.accent : Brand.textSecondary)
                .frame(width: 24)
                .accessibilityHidden(true)
            Group {
                if secure && !reveal {
                    SecureField(placeholder, text: $text, prompt: Text(placeholder).foregroundStyle(Brand.textSecondary))
                } else {
                    TextField(placeholder, text: $text, prompt: Text(placeholder).foregroundStyle(Brand.textSecondary))
                }
            }
            .font(monospaced ? Brand.Font.body.monospaced() : Brand.Font.body)
            .foregroundStyle(Brand.text)
            .textContentType(contentType)
            .keyboardType(keyboard)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.next)
            .focused(focus, equals: field)
            .onSubmit(submit)
            .accessibilityLabel(placeholder)
            if secure {
                Button { reveal.toggle() } label: { Image(systemName: reveal ? "eye.slash" : "eye") }
                    .buttonStyle(.plain)
                    .foregroundStyle(Brand.textSecondary)
                    .frame(width: 44, height: 44)
                    .accessibilityLabel(reveal ? "Hide password" : "Show password")
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, secure ? 6 : 18)
        .brandField(focused: focused)
        .onTapGesture { focus.wrappedValue = field }
    }
}

/// 10+ · Aa · 0–9 · Match: each chip fills and takes a check as its rule is met.
struct PasswordRules: View {
    let password: String
    let confirmation: String

    var body: some View {
        let rules: [(String, String, Bool)] = [
            ("10+", "at least \(AuthModel.minimumPasswordLength) characters", password.count >= AuthModel.minimumPasswordLength),
            ("Aa", "a letter", password.contains { $0.isASCII && $0.isLetter }),
            ("0-9", "a number", password.contains { $0.isASCII && $0.isNumber }),
            ("Match", "both passwords match", !confirmation.isEmpty && password == confirmation)
        ]
        FlowLayout(spacing: 8) {
            ForEach(rules, id: \.0) { text, _, met in
                Chip(symbol: met ? "checkmark" : nil, text: text, tone: met ? .soft : .quiet)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Password rules: " + rules.map { "\($0.1), \($0.2 ? "met" : "not met")" }.joined(separator: "; "))
    }
}

/// Shows the wait instead of a dead button while the 60-second resend limit applies.
struct ResendControl: View {
    let auth: AuthModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let wait = auth.resendWait(at: context.date)
            if wait > 0 {
                Label("\(wait)s", systemImage: "arrow.clockwise")
                    .brandText(.bodyStrong).monospacedDigit()
                    .foregroundStyle(Brand.textSecondary)
                    .padding(.horizontal, 18).frame(minHeight: Brand.Metric.pillCompact)
                    .background(Capsule(style: .circular).fill(Brand.surface))
                    .accessibilityLabel("You can request a new code in \(wait) seconds")
            } else {
                Button { Task { await auth.resendCode() } } label: { Label("Resend", systemImage: "arrow.clockwise") }
                    .buttonStyle(SecondaryPillStyle(size: .compact, expands: false, tone: .accent))
                    .accessibilityLabel("Resend code")
            }
        }
    }
}

/// Appearance (System, Light, Dark), saved on this iPhone only: on sign-in and in Me.
struct AppearanceSetting: View {
    @Binding var selection: AppearancePreference

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingRow(symbol: "circle.lefthalf.filled", title: "Appearance") { EmptyView() }
                .frame(minHeight: 0)
            BrandSegmented(title: "Appearance", selection: $selection,
                           options: [(.system, "System"), (.light, "Light"), (.dark, "Dark")])
                .accessibilityHint("System follows iOS. Saved only on this iPhone.")
        }
    }
}
