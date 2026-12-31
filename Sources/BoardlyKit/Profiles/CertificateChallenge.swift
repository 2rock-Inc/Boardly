import Foundation

/// A server certificate waiting for the user's decision.
public struct CertificateChallenge: Hashable, Identifiable, Sendable {
    public let profileID: UUID
    public let certificate: ServerCertificate
    /// The user had accepted another certificate for this server. Either it was renewed or
    /// someone is intercepting the connection, so it calls for a stronger warning.
    public let replacesTrusted: Bool

    public init(profileID: UUID, certificate: ServerCertificate, replacesTrusted: Bool) {
        self.profileID = profileID
        self.certificate = certificate
        self.replacesTrusted = replacesTrusted
    }

    public var id: Self { self }
}
