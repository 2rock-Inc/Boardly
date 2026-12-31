import BoardlyKit
import SwiftUI

@Observable
@MainActor
final class AddServerViewModel {
    var urlText: String = ""
    var name: String = ""
    var isValidating: Bool = false
    var error: String?
    /// The server answered with a certificate iOS doesn't trust; the user has to decide.
    var certificateChallenge: CertificateChallenge?

    /// The server being added, not in the store yet. Kept while its certificate is judged,
    /// since what the user accepts is tied to this profile's id.
    private var pendingProfile: ServerProfile?
    private let keychainStore: any KeychainStoring
    private let makeHTTPClient: (ServerProfile, CertificateTrustStore) -> any HTTPClient

    init(
        keychainStore: any KeychainStoring = KeychainStore(),
        makeHTTPClient: @escaping (ServerProfile, CertificateTrustStore) -> any HTTPClient = {
            ProfileHTTPClient(profile: $0, trustStore: $1)
        })
    {
        self.keychainStore = keychainStore
        self.makeHTTPClient = makeHTTPClient
    }

    var pendingHost: String { pendingProfile?.baseURL.host ?? "" }

    var canValidate: Bool {
        !urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The user explicitly typed an `http://` URL — the login token would travel in
    /// cleartext. We still allow it (a trusted LAN is a legitimate self-hosted case),
    /// but surface a warning.
    var isInsecureURL: Bool {
        let raw = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let scheme = URLComponents(string: raw)?.scheme else { return false }
        return scheme.lowercased() == "http"
    }

    func validateAndAdd(profileStore: ProfileStore) async -> ServerProfile? {
        let raw = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: raw) else {
            error = String(localized: "Invalid URL format.")
            return nil
        }
        if components.scheme == nil { components.scheme = "https" }
        guard let url = components.url else {
            error = String(localized: "Could not construct a valid URL.")
            return nil
        }

        let resolvedName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (url.host ?? raw)
            : name.trimmingCharacters(in: .whitespacesAndNewlines)

        let profile = ServerProfile(name: resolvedName, baseURL: url)
        return await validate(profile, profileStore: profileStore)
    }

    /// The user accepted the certificate: remember it for this server and try again.
    func trustCertificate() throws {
        guard let challenge = certificateChallenge else { return }
        try trustStore(for: challenge.profileID).trust(challenge.certificate)
        certificateChallenge = nil
    }

    func declineCertificate() {
        if let pendingProfile { try? trustStore(for: pendingProfile.id).clear() }
        certificateChallenge = nil
        pendingProfile = nil
        error = String(localized: "This server’s certificate isn’t trusted.")
    }

    func retryPending(profileStore: ProfileStore) async -> ServerProfile? {
        guard let profile = pendingProfile else { return nil }
        return await validate(profile, profileStore: profileStore)
    }

    private func trustStore(for profileID: UUID) -> CertificateTrustStore {
        CertificateTrustStore(profileID: profileID, keychainStore: keychainStore)
    }

    private func validate(_ profile: ServerProfile, profileStore: ProfileStore) async -> ServerProfile? {
        let trustStore = trustStore(for: profile.id)
        let client = PlankaClient(
            profile: profile,
            tokenStore: TokenStore(profileID: profile.id, keychainStore: keychainStore),
            httpClient: makeHTTPClient(profile, trustStore))

        isValidating = true
        error = nil
        defer { isValidating = false }

        do {
            _ = try await client.validateInstance()
            pendingProfile = nil
            profileStore.addProfile(profile)
            return profile
        } catch let PlankaAPIError.untrustedCertificate(certificate) {
            pendingProfile = profile
            certificateChallenge = CertificateChallenge(
                profileID: profile.id,
                certificate: certificate,
                replacesTrusted: trustStore.trustedFingerprint() != nil)
            return nil
        } catch PlankaAPIError.instanceUnreachable {
            error = String(localized: "Could not reach a PLANKA instance at that URL.")
        } catch PlankaAPIError.networkError {
            error = String(localized: "Network error. Check the URL and your connection.")
        } catch {
            self.error = localizedErrorMessage(error)
        }
        // The server isn't added after all, so nothing accepted for it may stay behind.
        try? trustStore.clear()
        pendingProfile = nil
        return nil
    }
}

struct AddServerView: View {
    @Environment(ProfileStore.self) private var profileStore
    @Binding var path: [OnboardingRoute]
    @State private var viewModel = AddServerViewModel()

    var body: some View {
        ZStack {
            Color.boardlyBackground.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("NEW SERVER")
                        .font(.boardlyMonoLabel)
                        .tracking(2)
                        .foregroundStyle(Color.boardlyTextTertiary)
                        .padding(.bottom, 8)

                    Text("Add a Server")
                        .font(.boardlyTitle)
                        .foregroundStyle(Color.boardlyInk)

                    Text("Connect Boardly to your self-hosted PLANKA instance.")
                        .font(.boardlyBody)
                        .foregroundStyle(Color.boardlyTextSecondary)
                        .padding(.top, 4)

                    VStack(alignment: .leading, spacing: 6) {
                        BoardlyFieldLabel("Server address")
                        TextField("https://planka.example.com", text: $viewModel.urlText)
                            .textContentType(.URL)
                            .keyboardType(.URL)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .boardlyField()
                        if viewModel.isInsecureURL {
                            Text("This connection isn’t encrypted — your login token will be sent in cleartext.")
                                .font(.boardlyCallout)
                                .foregroundStyle(Color.boardlyWarning)
                        }
                    }
                    .padding(.top, 28)

                    VStack(alignment: .leading, spacing: 6) {
                        BoardlyFieldLabel("Display name (optional)")
                        TextField("My server", text: $viewModel.name)
                            .autocorrectionDisabled()
                            .boardlyField()
                    }
                    .padding(.top, 16)

                    if let error = viewModel.error {
                        Text(error)
                            .font(.boardlyCallout)
                            .foregroundStyle(Color.boardlyDestructive)
                            .padding(.top, 16)
                    }

                    Button(action: handleConnect) {
                        if viewModel.isValidating {
                            ProgressView().tint(.white)
                        } else {
                            Text("Log In")
                        }
                    }
                    .buttonStyle(.boardlyPrimary)
                    .disabled(!viewModel.canValidate || viewModel.isValidating)
                    .opacity(viewModel.canValidate ? 1 : 0.5)
                    .padding(.top, 28)
                }
                .padding(24)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: Binding(
            get: { viewModel.certificateChallenge },
            // Swiped away. After a button, the challenge is already settled.
            set: { if $0 == nil, viewModel.certificateChallenge != nil { viewModel.declineCertificate() } }))
        { challenge in
            CertificateTrustSheet(
                host: viewModel.pendingHost,
                challenge: challenge,
                onTrust: {
                    try viewModel.trustCertificate()
                    connect { await viewModel.retryPending(profileStore: profileStore) }
                },
                onDecline: { viewModel.declineCertificate() })
        }
    }

    private func handleConnect() {
        connect { await viewModel.validateAndAdd(profileStore: profileStore) }
    }

    private func connect(_ attempt: @escaping () async -> ServerProfile?) {
        Task {
            if let profile = await attempt() {
                path.append(.login(profileID: profile.id))
            }
        }
    }
}
