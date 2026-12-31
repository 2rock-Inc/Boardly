import Foundation
import Network
import Security

/// HTTP client for a server whose certificate iOS doesn't trust but the user does.
///
/// Why not `URLSession`: with App Transport Security on, a `URLSessionDelegate` can only
/// tighten server trust, never loosen it. Accepting a self-signed certificate there means
/// switching ATS off for every host (`NSAllowsArbitraryLoads`), since server addresses
/// aren't known in advance. Network.framework isn't covered by ATS, so this exception
/// stays confined to one server and one certificate, and `URLSession` keeps ATS
/// everywhere else. The price is a small HTTP/1.1 client: one request per connection, no
/// redirects, cookies or cache — none of which the PLANKA API relies on.
struct CertificatePinnedHTTPClient: HTTPClient {
    let policy: ServerTrustPolicy

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        guard let url = request.url, url.scheme?.lowercased() == "https" else { throw URLError(.unsupportedURL) }
        let head = try HTTPRequestSerializer.head(for: request)
        let exchange = try TLSExchange(
            url: url,
            policy: policy,
            timeout: request.timeoutInterval,
            isHeadRequest: request.httpMethod == "HEAD")
        let response = try await exchange.run(sending: head + (request.httpBody ?? Data()))
        guard let httpResponse = HTTPURLResponse(
            url: url,
            statusCode: response.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: response.headers)
        else { throw URLError(.badServerResponse) }
        return (response.body, httpResponse)
    }

    /// Complete a TLS handshake with `url`'s server, sending no request.
    /// Throws `PlankaAPIError.untrustedCertificate` if the policy refuses its certificate.
    func checkCertificate(of url: URL) async throws {
        let exchange = try TLSExchange(url: url, policy: policy, timeout: 15, isHeadRequest: false)
        _ = try await exchange.run(sending: nil)
    }
}

/// One TLS connection carrying at most one request. Every mutable member is confined to
/// `queue`, which is also the queue Network.framework calls back on.
private final class TLSExchange: @unchecked Sendable {
    private typealias Response = HTTPResponseParser.Response

    /// Uploads go out in pieces so that progress keeps resetting the idle timer.
    private static let sendChunkSize = 64 * 1024

    private let queue = DispatchQueue(label: "boardly.tls-exchange")
    private let connection: NWConnection
    private let verdict: VerdictBox
    private let timeout: TimeInterval
    private var parser: HTTPResponseParser
    private var continuation: CheckedContinuation<HTTPResponseParser.Response, any Error>?
    private var idleTimer: DispatchWorkItem?
    private var isOver = false

    /// The refused certificate, carried from the TLS verify block. Only used on `queue`.
    private final class VerdictBox: @unchecked Sendable {
        var refused: ServerCertificate?
    }

    init(url: URL, policy: ServerTrustPolicy, timeout: TimeInterval, isHeadRequest: Bool) throws {
        let port = url.port ?? 443
        guard let rawHost = url.host, !rawHost.isEmpty,
              let endpointPort = UInt16(exactly: port).flatMap(NWEndpoint.Port.init(rawValue:))
        else { throw URLError(.badURL) }
        let host = rawHost.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))

        let verdict = VerdictBox()
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, trust, complete in
            switch policy.evaluate(sec_trust_copy_ref(trust).takeRetainedValue(), host: host) {
            case .trusted:
                complete(true)
            case let .untrusted(certificate):
                verdict.refused = certificate
                complete(false)
            }
        }, queue)

        connection = NWConnection(host: NWEndpoint.Host(host), port: endpointPort, using: NWParameters(tls: tls))
        self.verdict = verdict
        self.timeout = timeout
        parser = HTTPResponseParser(isHeadRequest: isHeadRequest)
    }

    /// With `data` nil the exchange ends, with an empty response, once TLS is up.
    func run(sending data: Data?) async throws -> HTTPResponseParser.Response {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async { self.start(sending: data, continuation) }
            }
        } onCancel: {
            queue.async { self.end(.failure(URLError(.cancelled))) }
        }
    }

    private func start(sending data: Data?, _ continuation: CheckedContinuation<HTTPResponseParser.Response, any Error>) {
        // Cancelled before it began.
        guard !isOver else { return continuation.resume(throwing: URLError(.cancelled)) }
        self.continuation = continuation
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                guard let data else {
                    return self.end(.success(Response(statusCode: 0, headers: [:], body: Data())))
                }
                self.send(data[...])
                self.receive()
            // `.waiting` would retry once the network changes; `URLSession` fails at once
            // and so do we, the caller owns retries.
            case let .waiting(error), let .failed(error):
                self.end(.failure(self.failure(for: error)))
            default:
                break
            }
        }
        restartIdleTimer()
        connection.start(queue: queue)
    }

    private func send(_ data: Data.SubSequence) {
        guard !data.isEmpty else { return }
        connection.send(content: Data(data.prefix(Self.sendChunkSize)), completion: .contentProcessed { error in
            guard !self.isOver else { return }
            if error != nil {
                // The server may have answered and closed early (413, 401…): let `receive`
                // deliver that answer, or the failure.
                return
            }
            self.restartIdleTimer()
            self.send(data.dropFirst(Self.sendChunkSize))
        })
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { data, _, isComplete, error in
            guard !self.isOver else { return }
            self.restartIdleTimer()
            do {
                if let data, !data.isEmpty, let response = try self.parser.append(data) {
                    return self.end(.success(response))
                }
                if let error { return self.end(.failure(self.failure(for: error))) }
                if isComplete { return try self.end(.success(self.parser.finish())) }
                self.receive()
            } catch HTTPResponseParser.ParserError.truncated {
                self.end(.failure(URLError(.networkConnectionLost)))
            } catch {
                self.end(.failure(URLError(.badServerResponse)))
            }
        }
    }

    private func end(_ result: Result<HTTPResponseParser.Response, any Error>) {
        guard !isOver else { return }
        isOver = true
        idleTimer?.cancel()
        idleTimer = nil
        // Breaks the retain cycle through the handler, which keeps the exchange alive
        // while it runs.
        connection.stateUpdateHandler = nil
        connection.cancel()
        continuation?.resume(with: result)
        continuation = nil
    }

    private func restartIdleTimer() {
        idleTimer?.cancel()
        let timer = DispatchWorkItem { [weak self] in self?.end(.failure(URLError(.timedOut))) }
        idleTimer = timer
        queue.asyncAfter(deadline: .now() + timeout, execute: timer)
    }

    private func failure(for error: NWError) -> any Error {
        if let certificate = verdict.refused {
            return PlankaAPIError.untrustedCertificate(certificate)
        }
        switch error {
        case .tls: return URLError(.secureConnectionFailed)
        case .dns: return URLError(.cannotFindHost)
        case .posix(.ENETDOWN), .posix(.ENETUNREACH): return URLError(.notConnectedToInternet)
        case .posix(.ECONNRESET), .posix(.EPIPE): return URLError(.networkConnectionLost)
        default: return URLError(.cannotConnectToHost)
        }
    }
}
