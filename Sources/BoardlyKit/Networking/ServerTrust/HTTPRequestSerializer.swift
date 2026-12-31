import Foundation

/// Writes a `URLRequest` as an HTTP/1.1 request head, for `CertificatePinnedHTTPClient`.
enum HTTPRequestSerializer {
    static func head(for request: URLRequest) throws -> Data {
        guard let url = request.url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let host = components.encodedHost, !host.isEmpty
        else { throw URLError(.badURL) }

        let method = request.httpMethod ?? "GET"
        let path = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
        let target = components.percentEncodedQuery.map { "\(path)?\($0)" } ?? path

        var headers = request.allHTTPHeaderFields ?? [:]
        // Ours to decide: one request per connection, and a body we can read as is.
        for name in headers.keys where managedHeaders.contains(name.lowercased()) {
            headers[name] = nil
        }
        headers["Host"] = components.port.map { "\(host):\($0)" } ?? host
        headers["Connection"] = "close"
        headers["Accept-Encoding"] = "identity"
        if let body = request.httpBody {
            headers["Content-Length"] = "\(body.count)"
        } else if ["POST", "PUT", "PATCH"].contains(method) {
            headers["Content-Length"] = "0"
        }

        let lines = ["\(method) \(target) HTTP/1.1"] + headers.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
        // A line break inside a value would let it forge extra headers.
        guard !lines.contains(where: { $0.unicodeScalars.contains { $0 == "\r" || $0 == "\n" } }) else {
            throw URLError(.badURL)
        }
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }

    private static let managedHeaders: Set<String> = ["host", "connection", "accept-encoding", "content-length", "transfer-encoding"]
}
