import Foundation

/// The certificate a user explicitly accepted for one server profile.
///
/// Kept in the Keychain, keyed by profile, so that nothing else can plant a trusted
/// fingerprint and so that trusting one server never extends to another.
public struct CertificateTrustStore: Sendable {
    private let keychainStore: any KeychainStoring
    private let profileID: UUID

    public init(profileID: UUID, keychainStore: any KeychainStoring = KeychainStore()) {
        self.profileID = profileID
        self.keychainStore = keychainStore
    }

    private var key: String { "certificate.\(profileID.uuidString)" }

    /// The accepted fingerprint. An unreadable Keychain counts as "nothing accepted":
    /// the connection is then refused rather than let through.
    public func trustedFingerprint() -> String? {
        (try? keychainStore.load(for: key)) ?? nil
    }

    public func trust(_ certificate: ServerCertificate) throws {
        try keychainStore.save(certificate.fingerprint, for: key)
        BoardlyLog.tag(.auth).icon("🔏").info(
            "Server certificate trusted by the user",
            metadata: ["fingerprint": certificate.fingerprint])
    }

    public func clear() throws {
        try keychainStore.delete(for: key)
    }
}
