import Foundation

/// The HTTP client of one server profile.
///
/// Requests go through `URLSession`, with ATS and the system's certificate checks. Only
/// when the user accepted a certificate for this profile do requests to that server, and
/// to no other host, go through `CertificatePinnedHTTPClient`.
///
/// A certificate problem on the profile's server surfaces as
/// `PlankaAPIError.untrustedCertificate`, with what the user needs to decide.
public struct ProfileHTTPClient: HTTPClient {
    private let baseURL: URL
    private let trustStore: CertificateTrustStore
    private let systemClient: any HTTPClient
    private let onUntrustedCertificate: @Sendable (ServerCertificate) -> Void

    public init(
        profile: ServerProfile,
        trustStore: CertificateTrustStore,
        systemClient: any HTTPClient = URLSessionHTTPClient(),
        onUntrustedCertificate: @escaping @Sendable (ServerCertificate) -> Void = { _ in })
    {
        baseURL = profile.baseURL
        self.trustStore = trustStore
        self.systemClient = systemClient
        self.onUntrustedCertificate = onUntrustedCertificate
    }

    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await perform(request) { try await $0.data(for: request) }
    }

    public func download(for request: URLRequest) async throws -> (URL, URLResponse) {
        try await perform(request) { try await $0.download(for: request) }
    }

    /// Runs `send` with the client that suits the request's server.
    private func perform<Body: Sendable>(
        _ request: URLRequest,
        _ send: (any HTTPClient) async throws -> (Body, URLResponse)) async throws -> (Body, URLResponse)
    {
        guard let url = request.url, isProfileServer(url) else {
            return try await send(systemClient)
        }
        do {
            // Read each time: the user may accept a certificate while this client is in use.
            if let fingerprint = trustStore.trustedFingerprint() {
                let policy = ServerTrustPolicy(trustedFingerprint: fingerprint)
                return try await send(CertificatePinnedHTTPClient(policy: policy))
            }
            do {
                return try await send(systemClient)
            } catch let error as URLError where Self.certificateErrors.contains(error.code) {
                // URLSession doesn't say which certificate it refused, so ask the server.
                // Nothing is sent, and the certificate is only reported, not accepted.
                try await reportCertificate(of: url)
                throw error
            }
        } catch let PlankaAPIError.untrustedCertificate(certificate) {
            BoardlyLog.tag(.network).icon("🔏").warning(
                "Untrusted server certificate",
                metadata: ["host": url.host ?? "?", "fingerprint": certificate.fingerprint])
            onUntrustedCertificate(certificate)
            throw PlankaAPIError.untrustedCertificate(certificate)
        }
    }

    /// Throws `untrustedCertificate` when the certificate is what's wrong. Returns when it
    /// isn't, or when the server can't be asked: the original error then tells more.
    private func reportCertificate(of url: URL) async throws {
        do {
            try await CertificatePinnedHTTPClient(policy: ServerTrustPolicy(trustedFingerprint: nil)).checkCertificate(of: url)
        } catch let error as PlankaAPIError {
            throw error
        } catch {}
    }

    private static let certificateErrors: Set<URLError.Code> = [
        .secureConnectionFailed, // what ATS reports, whatever the reason
        .serverCertificateUntrusted,
        .serverCertificateHasBadDate,
        .serverCertificateHasUnknownRoot,
        .serverCertificateNotYetValid,
    ]

    private func isProfileServer(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https"
            && baseURL.scheme?.lowercased() == "https"
            && url.host?.lowercased() == baseURL.host?.lowercased()
            && (url.port ?? 443) == (baseURL.port ?? 443)
    }
}
