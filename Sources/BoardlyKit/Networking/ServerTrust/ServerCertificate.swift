import CryptoKit
import Foundation
import Security

/// What a user needs to recognise a server certificate before trusting it.
public struct ServerCertificate: Equatable, Hashable, Sendable {
    /// SHA-256 of the DER certificate as `AB:CD:…` — the same format
    /// `openssl x509 -fingerprint -sha256` and browsers print, so it can be compared by eye.
    public let fingerprint: String
    /// The name the certificate claims (its common name, usually). Set by whoever made the
    /// certificate, so it identifies nothing on its own.
    public let subject: String?

    public init(fingerprint: String, subject: String?) {
        self.fingerprint = fingerprint
        self.subject = subject
    }

    init(_ certificate: SecCertificate) {
        self.init(
            fingerprint: Self.fingerprint(ofDER: SecCertificateCopyData(certificate) as Data),
            subject: SecCertificateCopySubjectSummary(certificate) as String?)
    }

    static func fingerprint(ofDER data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02X", $0) }.joined(separator: ":")
    }
}
