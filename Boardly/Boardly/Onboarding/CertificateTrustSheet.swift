import BoardlyKit
import SwiftUI

/// Asks whether to trust a server certificate iOS can't verify: shows its fingerprint and
/// trusts it for that server only. Dismissing the sheet means no.
struct CertificateTrustSheet: View {
    let host: String
    let challenge: CertificateChallenge
    /// Throws if the decision can't be stored; the sheet then stays up and says so.
    let onTrust: () throws -> Void
    let onDecline: () -> Void

    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: challenge.replacesTrusted ? "exclamationmark.shield.fill" : "lock.shield")
                    .font(.largeTitle)
                    .foregroundStyle(challenge.replacesTrusted ? Color.boardlyDestructive : Color.boardlyWarning)
                    .accessibilityHidden(true)
                    .padding(.bottom, 14)

                Group {
                    if challenge.replacesTrusted { Text("Certificate Changed") } else { Text("Unverified Certificate") }
                }
                .font(.boardlyTitle)
                .foregroundStyle(Color.boardlyInk)
                .accessibilityAddTraits(.isHeader)

                Text(verbatim: host)
                    .font(.mono(15, .regular))
                    .foregroundStyle(Color.boardlyTextSecondary)
                    .padding(.top, 4)

                explanation
                    .font(.boardlyBody)
                    .foregroundStyle(Color.boardlyTextSecondary)
                    .padding(.top, 14)

                VStack(alignment: .leading, spacing: 14) {
                    if let subject = challenge.certificate.subject {
                        detail("Issued to", value: subject)
                    }
                    detail("SHA-256 fingerprint", value: challenge.certificate.fingerprint)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .boardlyCard()
                .padding(.top, 20)

                Text(
                    "Compare this fingerprint with the one on your server. Only this certificate will be accepted, and only for this server.")
                    .font(.boardlyCallout)
                    .foregroundStyle(Color.boardlyTextSecondary)
                    .padding(.top, 14)

                if let error {
                    Text(verbatim: error) // already localized
                        .font(.boardlyCallout)
                        .foregroundStyle(Color.boardlyDestructive)
                        .padding(.top, 14)
                }

                VStack(spacing: 12) {
                    Button("Cancel", action: onDecline)
                        .buttonStyle(.boardlyPrimary)
                    Button("Trust This Server", action: trust)
                        .buttonStyle(.boardlySecondary)
                }
                .padding(.top, 24)
            }
            .padding(24)
        }
        .background(Color.boardlyBackground)
        .presentationDragIndicator(.visible)
    }

    private var explanation: Text {
        if challenge.replacesTrusted {
            Text(
                "This server no longer presents the certificate you trusted. Unless it was renewed, someone may be intercepting the connection.")
        } else {
            Text("iOS can’t confirm this server’s identity. That is expected if its certificate is self-signed.")
        }
    }

    private func detail(_ label: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.boardlyCaption)
                .foregroundStyle(Color.boardlyTextTertiary)
            Text(verbatim: value)
                .font(.mono(14, .regular))
                .foregroundStyle(Color.boardlyInk)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    private func trust() {
        do {
            try onTrust()
        } catch {
            self.error = localizedErrorMessage(error)
        }
    }
}

extension View {
    /// Presents the certificate sheet for whatever server the current flow ran into.
    /// `isEnabled` keeps the onboarding and the session it covers from both presenting it.
    func certificateTrustPrompt(isEnabled: Bool) -> some View {
        modifier(CertificateTrustPrompt(isEnabled: isEnabled))
    }
}

private struct CertificateTrustPrompt: ViewModifier {
    let isEnabled: Bool
    @Environment(ProfileStore.self) private var profileStore

    func body(content: Content) -> some View {
        content.sheet(item: challenge) { challenge in
            CertificateTrustSheet(
                host: profileStore.profiles.first { $0.id == challenge.profileID }?.baseURL.host ?? "",
                challenge: challenge,
                onTrust: { try profileStore.trust(challenge) },
                onDecline: { profileStore.decline(challenge) })
        }
    }

    private var challenge: Binding<CertificateChallenge?> {
        Binding(
            get: { isEnabled ? profileStore.certificateChallenge : nil },
            set: { newValue in
                // Swiped away. After a button, the challenge is already settled.
                if newValue == nil, isEnabled, let pending = profileStore.certificateChallenge {
                    profileStore.decline(pending)
                }
            })
    }
}
