import BoardlyKit
import SwiftUI

/// How a sign-in attempt ended. Not a `Bool`: PLANKA can refuse credentials that are
/// perfectly valid and hand back a half-finished session to continue instead.
enum LoginOutcome {
    case authenticated
    /// Valid credentials, but the instance's terms have to be accepted first. The token
    /// identifies the pending sign-in and is short-lived.
    case termsRequired(pendingToken: String)
    case failed
}

@Observable
@MainActor
final class LoginViewModel {
    var email: String = ""
    var password: String = ""
    var isLoggingIn: Bool = false
    var error: String?

    /// OIDC config advertised by the instance (`Bootstrap.oidc`). When non-nil the
    /// SSO button is shown; when `isEnforced` the password form is hidden.
    var oidc: Bootstrap.OIDCConfig?
    /// Non-nil while the SSO web flow is presented.
    var oidcSession: OIDCSession?

    var canLogin: Bool {
        !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    var showsPasswordForm: Bool { oidc?.isEnforced != true }
    var showsSSO: Bool { oidc != nil }

    /// Fetch the instance bootstrap to learn whether OIDC is available/enforced.
    /// Best-effort — a failure just leaves the password form as the only option.
    func loadBootstrap(using client: PlankaClient) async {
        oidc = try? await client.validateInstance().oidc
    }

    func login(using client: PlankaClient) async -> LoginOutcome {
        isLoggingIn = true
        error = nil
        defer { isLoggingIn = false }

        do {
            try await client.login(
                emailOrUsername: email.trimmingCharacters(in: .whitespacesAndNewlines),
                password: password)
            return .authenticated
        } catch let apiError as PlankaAPIError {
            if case let .authRestriction(restriction) = apiError {
                return outcome(for: restriction)
            }
            switch apiError {
            case .unauthorized: error = String(localized: "Invalid email/username or password.")
            case .forbidden: error = String(localized: "Login is restricted. Check with your administrator.")
            case .untrustedCertificate: error = localizedErrorMessage(apiError)
            default: error = String(localized: "Network error. Please check your connection.")
            }
        } catch {
            self.error = localizedErrorMessage(error)
        }
        return .failed
    }

    /// PLANKA refuses a sign-in for one of several reasons, and only one of them is
    /// something the user can resolve here. Accepting terms continues the flow with the
    /// pending token; the rest are dead ends that at least deserve an honest explanation
    /// instead of being flattened into "contact your administrator".
    private func outcome(for restriction: AuthRestriction) -> LoginOutcome {
        if case .termsAcceptanceRequired = restriction.reason, let pendingToken = restriction.pendingToken {
            return .termsRequired(pendingToken: pendingToken)
        }
        error = localizedRestrictionMessage(restriction.reason)
        return .failed
    }

    /// Begin the OIDC/SSO leg by presenting the web flow (parsed from the
    /// instance's advertised authorization URL). `baseURL` lets us derive the
    /// redirect target when the instance keeps `redirect_uri` server-side.
    func startSSO(baseURL: URL) {
        error = nil
        guard let oidc else {
            error = OIDCError.notConfigured.errorDescription
            return
        }
        guard let session = OIDCSession(oidc: oidc, baseURL: baseURL) else {
            #if DEBUG
                // Surface the raw URL so we can diagnose a parsing failure.
                error = String(localized: "OIDC: authorization URL could not be parsed. authorizationUrl = \(oidc.authorizationUrl)")
            #else
                error = OIDCError.notConfigured.errorDescription
            #endif
            return
        }
        oidcSession = session
    }

    /// Finish SSO: exchange the captured `code` (+ the session's `nonce`) for a
    /// token. Returns whether login succeeded.
    func completeSSO(code: String, using client: PlankaClient) async -> LoginOutcome {
        guard let session = oidcSession else { return .failed }
        oidcSession = nil
        isLoggingIn = true
        error = nil
        defer { isLoggingIn = false }

        do {
            try await client.exchangeOIDC(code: code, nonce: session.nonce)
            return .authenticated
        } catch let apiError as PlankaAPIError {
            // Terms can be pending on the SSO leg too — same continuation applies.
            if case let .authRestriction(restriction) = apiError {
                return outcome(for: restriction)
            }
            switch apiError {
            case .unauthorized: error = String(localized: "SSO authentication failed (invalid code or nonce).")
            case .forbidden: error = String(localized: "SSO login was refused by the server.")
            case .untrustedCertificate: error = localizedErrorMessage(apiError)
            default: error = String(localized: "Network error during SSO login.")
            }
        } catch {
            self.error = localizedErrorMessage(error)
        }
        return .failed
    }

    func cancelSSO() {
        oidcSession = nil
    }
}

struct LoginView: View {
    let profile: ServerProfile
    @Binding var path: [OnboardingRoute]
    @Environment(ProfileStore.self) private var profileStore
    @State private var viewModel = LoginViewModel()
    @State private var showForgotPassword = false

    var body: some View {
        ZStack {
            Color.boardlyBackground.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Login")
                        .font(.boardlyTitle)
                        .foregroundStyle(Color.boardlyInk)
                        .padding(.bottom, 24)

                    if profileStore.expiredProfileID == profile.id {
                        Text("Your session has expired. Please log in again.")
                            .font(.boardlyCallout)
                            .foregroundStyle(Color.boardlyTextSecondary)
                            .padding(.bottom, 18)
                    }

                    // Server (read-only)
                    BoardlyFieldLabel("Server").padding(.bottom, 6)
                    HStack(spacing: 10) {
                        Image(systemName: "globe")
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 20)
                        Text(profile.baseURL.host ?? profile.baseURL.absoluteString)
                            .font(.mono(15, .regular))
                            .foregroundStyle(Color.boardlyInk)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 14)
                    .background(Color.boardlySurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.boardlySeparator, lineWidth: 1))

                    // Credentials (grouped) — hidden when the instance enforces OIDC
                    if viewModel.showsPasswordForm {
                        BoardlyFieldLabel("Credentials").padding(.top, 18).padding(.bottom, 6)
                        VStack(spacing: 0) {
                            HStack(spacing: 10) {
                                Image(systemName: "envelope").foregroundStyle(Color.boardlyTextTertiary).frame(width: 20)
                                TextField("email or username", text: $viewModel.email)
                                    .textContentType(.emailAddress)
                                    .keyboardType(.emailAddress)
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 14)
                            Divider().padding(.leading, 44)
                            HStack(spacing: 10) {
                                Image(systemName: "lock").foregroundStyle(Color.boardlyTextTertiary).frame(width: 20)
                                SecureField("••••••••", text: $viewModel.password)
                                    .textContentType(.password)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 14)
                        }
                        .font(.boardlyBody)
                        .foregroundStyle(Color.boardlyInk)
                        .background(Color.boardlySurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.boardlySeparator, lineWidth: 1))

                        HStack {
                            Spacer()
                            Button("Forgot password?") { showForgotPassword = true }
                                .font(.boardlyCallout)
                                .foregroundStyle(Color.accentColor)
                        }
                        .padding(.top, 12)
                    }

                    if let errorMessage = viewModel.error {
                        Text(errorMessage)
                            .font(.boardlyCallout)
                            .foregroundStyle(Color.boardlyDestructive)
                            .padding(.top, 12)
                    }

                    if viewModel.showsPasswordForm {
                        Button(action: handleSignIn) {
                            if viewModel.isLoggingIn { ProgressView().tint(.white) }
                            else { Text("Log In") }
                        }
                        .buttonStyle(.boardlyPrimary)
                        .disabled(!viewModel.canLogin || viewModel.isLoggingIn)
                        .opacity(viewModel.canLogin ? 1 : 0.5)
                        .padding(.top, 18)
                    }

                    // Divider — only when both password and SSO are offered
                    if viewModel.showsPasswordForm, viewModel.showsSSO {
                        HStack(spacing: 12) {
                            Rectangle().fill(Color.boardlySeparator).frame(height: 1)
                            Text("or").font(.boardlyMonoLabel).foregroundStyle(Color.boardlyTextTertiary)
                            Rectangle().fill(Color.boardlySeparator).frame(height: 1)
                        }
                        .padding(.vertical, 18)
                    }

                    // SSO (OIDC) — shown only when the instance advertises it
                    if viewModel.showsSSO {
                        Button(action: handleSSO) {
                            if viewModel.isLoggingIn, !viewModel.showsPasswordForm {
                                ProgressView().tint(Color.boardlyInk)
                            } else {
                                Label("Continue with SSO", systemImage: "rectangle.portrait.and.arrow.right")
                            }
                        }
                        .buttonStyle(.boardlySecondary)
                        .disabled(viewModel.isLoggingIn)
                        .padding(.top, viewModel.showsPasswordForm ? 0 : 18)
                    }
                }
                .padding(24)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        // Again once a certificate gets trusted: the first attempt was refused.
        .task(id: profileStore.trustRevision) {
            profileStore.reconsiderCertificates(for: profile.id)
            await viewModel.loadBootstrap(using: profileStore.makeClient(for: profile))
        }
        // PLANKA has no password reset to send the user to: only an admin can set a new one.
        .alert("Forgot password?", isPresented: $showForgotPassword) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("PLANKA can’t reset a password by email. Ask your server’s administrator to set a new one for you.")
        }
        .fullScreenCover(item: $viewModel.oidcSession) { session in
            OIDCWebFlow(
                session: session,
                onCode: { code in
                    Task {
                        let client = profileStore.makeClient(for: profile)
                        let outcome = await viewModel.completeSSO(code: code, using: client)
                        handle(outcome)
                    }
                },
                onCancel: { viewModel.cancelSSO() })
        }
    }

    private func handleSignIn() {
        profileStore.reconsiderCertificates(for: profile.id)
        Task {
            let client = profileStore.makeClient(for: profile)
            let outcome = await viewModel.login(using: client)
            handle(outcome)
        }
    }

    private func handle(_ outcome: LoginOutcome) {
        switch outcome {
        case .authenticated:
            // RootView swaps to MainView when activeProfile becomes non-nil
            profileStore.setActiveProfile(id: profile.id)
        case let .termsRequired(pendingToken):
            path.append(.terms(profileID: profile.id, pendingToken: pendingToken))
        case .failed:
            break // the view model already set `error`
        }
    }

    private func handleSSO() {
        viewModel.startSSO(baseURL: profile.baseURL)
    }
}
