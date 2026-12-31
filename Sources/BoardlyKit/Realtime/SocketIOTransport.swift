import Foundation
import Security
import SocketIO

// Not a dependency of ours: SocketIO's own WebSocket library, resolved with it. Imported
// only for the `CertificatePinning` protocol that SocketIO's `.security` option takes.
import Starscream

/// The real Socket.IO transport for PLANKA (Socket.IO v4 / Engine.IO 4). This is
/// the only file that imports the third-party SocketIO dependency.
///
/// PLANKA hosts the socket at `<basePath>/socket.io/` on the same origin as the
/// REST API and speaks the Sails virtual-request protocol: emit the lowercased
/// HTTP method as the event name with `{ method, url, headers, data }`, and read
/// the JWR (`{ statusCode, body }`) from the ack.
public final class SocketIOTransport: SocketTransport, @unchecked Sendable {
    private let manager: SocketManager
    private let socket: SocketIOClient
    private let ackTimeout: Double

    /// `trustedFingerprint` is the certificate the user accepted for this profile, if any
    /// (see `CertificateTrustStore`).
    public init(baseURL: URL, trustedFingerprint: String? = nil, ackTimeout: Double = 15) {
        self.ackTimeout = ackTimeout

        // Split the user-supplied base URL into origin + subpath, since PLANKA
        // supports subpath hosting (e.g. https://example.com/planka).
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        let basePath = components?.path.hasSuffix("/") == true
            ? String(components!.path.dropLast())
            : (components?.path ?? "")
        components?.path = ""
        let origin = components?.url ?? baseURL

        manager = SocketManager(
            socketURL: origin,
            config: Self.configuration(basePath: basePath, trustedFingerprint: trustedFingerprint))
        socket = manager.defaultSocket
    }

    static func configuration(basePath: String, trustedFingerprint: String?) -> SocketIOClientConfiguration {
        var config: SocketIOClientConfiguration = [
            .path("\(basePath)/socket.io/"),
            .reconnects(true),
            .log(false),
            .compress,
            // Never leave this out: without it the WebSocket accepts *any* certificate.
            .security(SocketCertificateValidator(policy: ServerTrustPolicy(trustedFingerprint: trustedFingerprint))),
        ]
        if trustedFingerprint != nil {
            // The initial long-polling leg uses URLSession, where ATS refuses the
            // certificate whatever the user accepted. PLANKA's web client skips it too.
            config.insert(.forceWebsockets(true))
        }
        return config
    }

    public func connect() { socket.connect() }
    public func disconnect() { socket.disconnect() }

    public func onConnect(_ handler: @escaping @Sendable () -> Void) {
        socket.on(clientEvent: .connect) { _, _ in handler() }
    }

    public func onDisconnect(_ handler: @escaping @Sendable () -> Void) {
        socket.on(clientEvent: .disconnect) { _, _ in handler() }
    }

    public func on(event: String, _ handler: @escaping @Sendable (Data) -> Void) {
        socket.on(event) { data, _ in
            guard let payload = data.first,
                  let json = try? JSONSerialization.data(withJSONObject: payload)
            else { return }
            handler(json)
        }
    }

    public func request(_ request: SailsRequest) async throws -> SailsResponse {
        let envelope: [String: Any] = [
            "method": request.method,
            "url": request.url,
            "headers": request.headers,
            "data": [String: Any](),
        ]

        return try await withCheckedThrowingContinuation { continuation in
            socket.emitWithAck(request.method, envelope).timingOut(after: ackTimeout) { ack in
                // Timeout / no ack → SocketIO yields a marker rather than a JWR.
                guard let ctx = ack.first as? [String: Any] else {
                    continuation.resume(throwing: PlankaAPIError.networkError(URLError(.timedOut)))
                    return
                }
                let status = ctx["statusCode"] as? Int ?? 0
                let bodyObject = ctx["body"] ?? [String: Any]()
                let body = (try? JSONSerialization.data(withJSONObject: bodyObject)) ?? Data()
                continuation.resume(returning: SailsResponse(statusCode: status, body: body))
            }
        }
    }
}

/// Applies the same certificate rule to the WebSocket as to REST calls.
final class SocketCertificateValidator: CertificatePinning {
    private let policy: ServerTrustPolicy

    init(policy: ServerTrustPolicy) {
        self.policy = policy
    }

    func evaluateTrust(trust: SecTrust, domain: String?, completion: (PinningState) -> Void) {
        completion(policy.evaluate(trust, host: domain) == .trusted ? .success : .failed(nil))
    }
}
