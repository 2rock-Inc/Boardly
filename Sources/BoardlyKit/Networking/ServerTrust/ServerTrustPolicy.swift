import Foundation
import Security

/// Decides whether a TLS server may be talked to: iOS trusts its certificate, or it
/// presents exactly the certificate the user accepted for this profile. Nothing else
/// passes, so there is no "accept anything" path to reach by mistake.
struct ServerTrustPolicy: Sendable {
    /// The fingerprint accepted for the profile, if any.
    let trustedFingerprint: String?

    enum Verdict: Equatable {
        case trusted
        /// Refused. The certificate is nil when the server presented none.
        case untrusted(ServerCertificate?)
    }

    func evaluate(_ trust: SecTrust, host: String?) -> Verdict {
        let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate]
        let certificate = chain?.first.map(ServerCertificate.init)
        // The accepted certificate wins over expiry and host-name mismatches: both are
        // usual for a home-made certificate, and the exact bytes are what was accepted.
        if let trustedFingerprint, certificate?.fingerprint == trustedFingerprint {
            return .trusted
        }
        SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, host as CFString?))
        return SecTrustEvaluateWithError(trust, nil) ? .trusted : .untrusted(certificate)
    }
}
