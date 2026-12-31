import Foundation

/// Incremental HTTP/1.1 response parser for `CertificatePinnedHTTPClient`.
struct HTTPResponseParser {
    struct Response: Equatable {
        let statusCode: Int
        let headers: [String: String]
        let body: Data
    }

    enum ParserError: Error { case malformed, truncated }

    private enum Framing { case none, length(Int), chunked, untilClose }

    private static let lineEnd = Data("\r\n".utf8)
    private static let headEnd = Data("\r\n\r\n".utf8)
    private static let maxHeadSize = 64 * 1024

    private let isHeadRequest: Bool
    private var buffer = Data()
    private var head: (statusCode: Int, headers: [String: String], framing: Framing)?
    private var body = Data()
    /// Bytes left in the chunk being read; nil when a chunk-size line comes next.
    private var chunkRemaining: Int?

    init(isHeadRequest: Bool = false) {
        self.isHeadRequest = isHeadRequest
    }

    /// Feed bytes as they arrive. Returns the response once it is complete.
    mutating func append(_ data: Data) throws -> Response? {
        buffer.append(data)
        while head == nil {
            guard try parseHead() else { return nil }
        }
        guard let head else { return nil }

        switch head.framing {
        case .none:
            return finished(head.statusCode, head.headers)
        case let .length(length):
            drainBuffer()
            guard body.count >= length else { return nil }
            body = Data(body.prefix(length))
            return finished(head.statusCode, head.headers)
        case .chunked:
            return try parseChunks() ? finished(head.statusCode, head.headers) : nil
        case .untilClose:
            drainBuffer()
            return nil
        }
    }

    /// The server closed the connection: only a body without announced length may end so.
    func finish() throws -> Response {
        guard let head, case .untilClose = head.framing else { throw ParserError.truncated }
        return finished(head.statusCode, head.headers)
    }

    private func finished(_ statusCode: Int, _ headers: [String: String]) -> Response {
        Response(statusCode: statusCode, headers: headers, body: body)
    }

    private mutating func drainBuffer() {
        body.append(buffer)
        buffer = Data()
    }

    /// Returns false when more bytes are needed.
    private mutating func parseHead() throws -> Bool {
        guard let end = buffer.range(of: Self.headEnd) else {
            guard buffer.count <= Self.maxHeadSize else { throw ParserError.malformed }
            return false
        }
        // Latin-1 never fails to decode, and header bytes beyond ASCII are legal but opaque.
        let text = String(data: buffer[buffer.startIndex ..< end.lowerBound], encoding: .isoLatin1) ?? ""
        buffer = Data(buffer[end.upperBound...])

        var lines = text.components(separatedBy: "\r\n")
        let status = lines.removeFirst().split(separator: " ", maxSplits: 2)
        guard status.count >= 2, status[0].hasPrefix("HTTP/1."),
              let statusCode = Int(status[1]), (100 ... 599).contains(statusCode)
        else { throw ParserError.malformed }
        // Interim responses (100 Continue, 103 Early Hints) precede the real one.
        guard statusCode >= 200 else { return true }

        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { throw ParserError.malformed }
            let name = line[..<colon].lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[name] = headers[name].map { "\($0), \(value)" } ?? value
        }
        head = try (statusCode, headers, framing(statusCode: statusCode, headers: headers))
        return true
    }

    private func framing(statusCode: Int, headers: [String: String]) throws -> Framing {
        if isHeadRequest || statusCode == 204 || statusCode == 304 { return .none }
        if let encoding = headers["transfer-encoding"] {
            guard encoding.lowercased() == "chunked" else { throw ParserError.malformed }
            return .chunked
        }
        if let raw = headers["content-length"] {
            guard let length = Int(raw), length >= 0 else { throw ParserError.malformed }
            return .length(length)
        }
        return .untilClose
    }

    /// Returns true once the terminating chunk has been read. Trailers are ignored: the
    /// connection is used for one request only, so nothing after them matters.
    private mutating func parseChunks() throws -> Bool {
        while true {
            if let remaining = chunkRemaining {
                let taken = min(remaining, buffer.count)
                body.append(buffer.prefix(taken))
                buffer = Data(buffer.dropFirst(taken))
                chunkRemaining = remaining - taken
                guard taken == remaining, buffer.count >= Self.lineEnd.count else { return false }
                guard buffer.starts(with: Self.lineEnd) else { throw ParserError.malformed }
                buffer = Data(buffer.dropFirst(Self.lineEnd.count))
                chunkRemaining = nil
            }
            guard let end = buffer.range(of: Self.lineEnd) else {
                guard buffer.count <= Self.maxHeadSize else { throw ParserError.malformed }
                return false
            }
            let line = String(data: buffer[buffer.startIndex ..< end.lowerBound], encoding: .isoLatin1) ?? ""
            let digits = line.prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces)
            guard let size = Int(digits, radix: 16), size >= 0 else { throw ParserError.malformed }
            buffer = Data(buffer[end.upperBound...])
            if size == 0 { return true }
            chunkRemaining = size
        }
    }
}
