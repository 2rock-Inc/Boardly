import Foundation
import Testing
@testable import BoardlyKit

@Suite("HTTPResponseParser")
struct HTTPResponseParserTests {
    private typealias Response = HTTPResponseParser.Response

    /// Parse `text` whole, then byte by byte: how the network splits it must not matter.
    private func parse(_ text: String, isHeadRequest: Bool = false) throws -> Response? {
        var whole = HTTPResponseParser(isHeadRequest: isHeadRequest)
        let expected = try whole.append(Data(text.utf8))

        var split = HTTPResponseParser(isHeadRequest: isHeadRequest)
        var result: Response?
        for byte in Data(text.utf8) where result == nil {
            result = try split.append(Data([byte]))
        }
        #expect(result == expected)
        return expected
    }

    @Test("Body with an announced length")
    func contentLength() throws {
        let response = try parse("HTTP/1.1 401 Unauthorized\r\nContent-Type: application/json\r\ncontent-length: 5\r\n\r\nhello")
        #expect(response == Response(
            statusCode: 401,
            headers: ["content-type": "application/json", "content-length": "5"],
            body: Data("hello".utf8)))
    }

    @Test("Chunked body, with an extension and a trailer")
    func chunked() throws {
        let response = try parse(
            "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n4;x=1\r\nPLAN\r\nA\r\nKA\r\n123456\r\n0\r\nTrailer: x\r\n\r\n")
        #expect(response?.body == Data("PLANKA\r\n123456".utf8))
    }

    @Test("Incomplete responses ask for more", arguments: [
        "HTTP/1.1 200 OK\r\nContent-Le",
        "HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhell",
        "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello",
    ])
    func incomplete(text: String) throws {
        #expect(try parse(text) == nil)
        var parser = HTTPResponseParser()
        _ = try parser.append(Data(text.utf8))
        #expect(throws: HTTPResponseParser.ParserError.truncated) { try parser.finish() }
    }

    @Test("Without an announced length, the body ends with the connection")
    func untilClose() throws {
        var parser = HTTPResponseParser()
        #expect(try parser.append(Data("HTTP/1.1 200 OK\r\n\r\nhel".utf8)) == nil)
        #expect(try parser.append(Data("lo".utf8)) == nil)
        #expect(try parser.finish().body == Data("hello".utf8))
    }

    @Test("Interim responses are skipped")
    func interim() throws {
        let response = try parse("HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 204 No Content\r\n\r\n")
        #expect(response?.statusCode == 204)
        #expect(response?.body.isEmpty == true)
    }

    @Test("A HEAD response has no body, whatever length it announces")
    func head() throws {
        #expect(try parse("HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\n", isHeadRequest: true)?.body.isEmpty == true)
    }

    @Test("Garbage is refused", arguments: [
        "SSH-2.0-OpenSSH\r\n\r\n",
        "HTTP/1.1 200 OK\r\nno colon\r\n\r\n",
        "HTTP/1.1 200 OK\r\nContent-Length: -1\r\n\r\n",
        "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nzz\r\n",
        "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2\r\nabcd",
    ])
    func malformed(text: String) {
        var parser = HTTPResponseParser()
        #expect(throws: HTTPResponseParser.ParserError.malformed) { try parser.append(Data(text.utf8)) }
    }
}

@Suite("HTTPRequestSerializer")
struct HTTPRequestSerializerTests {
    private func head(_ url: String, configure: (inout URLRequest) -> Void = { _ in }) throws -> [String] {
        var request = URLRequest(url: URL(string: url)!)
        configure(&request)
        let text = try String(decoding: HTTPRequestSerializer.head(for: request), as: UTF8.self)
        #expect(text.hasSuffix("\r\n\r\n"))
        return text.dropLast(2) // "\r\n" is a single Character
            .components(separatedBy: "\r\n")
    }

    @Test("Keeps the encoded path and query, the port and the caller's headers")
    func get() throws {
        let lines = try head("https://planka.lan:8443/sub/api/x%20y?language=fr-FR&a=b%26c") {
            $0.setValue("Bearer abc", forHTTPHeaderField: "Authorization")
        }
        #expect(lines.first == "GET /sub/api/x%20y?language=fr-FR&a=b%26c HTTP/1.1")
        #expect(lines.contains("Host: planka.lan:8443"))
        #expect(lines.contains("Authorization: Bearer abc"))
        #expect(lines.contains("Connection: close"))
        #expect(!lines.contains { $0.hasPrefix("Content-Length") })
    }

    @Test("Announces the body length, zero included")
    func post() throws {
        #expect(try head("https://planka.lan") {
            $0.httpMethod = "POST"
            $0.httpBody = Data("{}".utf8)
        }.contains("Content-Length: 2"))
        let empty = try head("https://planka.lan") { $0.httpMethod = "POST" }
        #expect(empty.first == "POST / HTTP/1.1")
        #expect(empty.contains("Content-Length: 0"))
    }
}
