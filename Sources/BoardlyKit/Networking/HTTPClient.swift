import Foundation

public protocol HTTPClient: Sendable {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)

    /// Like `data(for:)`, but to a temporary file the caller must move or delete.
    func download(for request: URLRequest) async throws -> (URL, URLResponse)
}

public extension HTTPClient {
    /// For clients that can only answer in memory.
    func download(for request: URLRequest) async throws -> (URL, URLResponse) {
        let (data, response) = try await data(for: request)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try data.write(to: file)
        return (file, response)
    }
}

public struct URLSessionHTTPClient: HTTPClient {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await session.data(for: request, delegate: RedirectGuard())
    }

    /// Straight to disk, so that a long video doesn't have to fit in memory.
    public func download(for request: URLRequest) async throws -> (URL, URLResponse) {
        try await session.download(for: request, delegate: RedirectGuard())
    }
}

/// Keeps the access token from following a redirect to another server.
final class RedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest request: URLRequest) async -> URLRequest?
    {
        Self.redirect(request, from: task.originalRequest?.url)
    }

    static func redirect(_ request: URLRequest, from origin: URL?) -> URLRequest {
        guard let origin, let target = request.url,
              origin.scheme?.lowercased() == target.scheme?.lowercased(),
              origin.host?.lowercased() == target.host?.lowercased(),
              origin.port == target.port
        else {
            var stripped = request
            stripped.setValue(nil, forHTTPHeaderField: "Authorization")
            stripped.setValue(nil, forHTTPHeaderField: "Cookie")
            return stripped
        }
        return request
    }
}
