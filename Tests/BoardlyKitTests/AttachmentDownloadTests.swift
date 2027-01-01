import Foundation
import Testing
@testable import BoardlyKit

private func attachment(
    id: String = "at1",
    type: String = "file",
    name: String = "Report.pdf",
    data: String = #"{ "url": "https://planka.example.com/attachments/at1/download/Report.pdf" }"#) throws -> BoardlyKit.Attachment
{
    let json = #"{ "id": "\#(id)", "cardId": "c1", "type": "\#(type)", "name": "\#(name)", "data": \#(data) }"#
    return try JSONDecoder.planka.decode(BoardlyKit.Attachment.self, from: Data(json.utf8))
}

@Suite("Attachment — typed data")
struct AttachmentContentTests {
    @Test("a file exposes its address, format, size and renditions")
    func file() throws {
        let photo = try attachment(name: "Beach.jpg", data: """
        {
          "url": "https://planka.example.com/attachments/at1/download/Beach.jpg",
          "mimeType": "image/jpeg", "size": 20480, "encoding": null,
          "image": { "width": 800, "height": 600 },
          "thumbnailUrls": {
            "outside360": "https://planka.example.com/attachments/at1/download/thumbnails/outside-360.jpg",
            "outside720": "https://planka.example.com/attachments/at1/download/thumbnails/outside-720.jpg"
          }
        }
        """)
        #expect(!photo.isLink)
        #expect(photo.webURL == nil)
        #expect(photo.mimeType == "image/jpeg")
        #expect(photo.byteCount == 20480)
        #expect(photo.contentType?.conforms(to: .image) == true)
        #expect(photo.smallThumbnailRawURL?.hasSuffix("outside-360.jpg") == true)
        #expect(photo.mediumThumbnailRawURL?.hasSuffix("outside-720.jpg") == true)
    }

    @Test("null and missing fields don't hide the attachment")
    func sparse() throws {
        let file = try attachment(data: #"{ "mimeType": null, "size": null, "thumbnailUrls": null }"#)
        #expect(file.rawURL == nil)
        #expect(file.mimeType == nil)
        #expect(file.byteCount == nil)
        #expect(file.smallThumbnailRawURL == nil)
        #expect(file.fileName == "Report.pdf")
    }

    @Test("a link only opens web addresses", arguments: [
        ("https://example.com/a", true), ("HTTP://example.com", true),
        ("tel:123", false), ("shortcuts://run", false), ("example.com", false),
    ])
    func links(url: String, opens: Bool) throws {
        let link = try attachment(type: "link", data: #"{ "url": "\#(url)" }"#)
        #expect(link.isLink)
        #expect((link.webURL != nil) == opens)
    }

    @Test("the local name keeps the stored file's extension", arguments: [
        ("Report.pdf", "Report.pdf", "Report.pdf"),
        ("Invoice", "scan.PDF", "Invoice.PDF"),
        ("Plan v1.2", "plan.docx", "Plan v1.2.docx"),
        ("Été 50%", "ete 50%.png", "Été 50%.png"),
        ("../../secret/x.txt", "x.txt", "-..-secret-x.txt"),
        (".hidden", "a.md", "hidden.md"),
        ("...", "a.csv", "attachment.csv"),
        ("notes.txt", "blob", "notes.txt"),
    ])
    func fileNames(name: String, stored: String, expected: String) throws {
        let file = try attachment(
            name: name,
            data: #"{ "url": "https://planka.example.com/attachments/at1/download/\#(stored)" }"#)
        #expect(file.fileName == expected)
    }

    @Test("without any extension, the MIME type gives one")
    func fileNameFromMIMEType() throws {
        let file = try attachment(
            name: "Scan",
            data: #"{ "url": "https://planka.example.com/attachments/at1/download/scan", "mimeType": "application/pdf" }"#)
        #expect(file.fileName == "Scan.pdf")
    }

    @Test("an overlong name still fits in a file system")
    func longName() throws {
        let file = try attachment(name: String(repeating: "é", count: 300) + ".pdf")
        #expect(file.fileName.utf8.count < 255)
        #expect(file.fileName.hasSuffix(".pdf"))
    }
}

@Suite("PlankaClient — attachment files")
struct AttachmentDownloadTests {
    private let http = MockHTTPClient()
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    private func client(base: String = "https://planka.example.com") throws -> PlankaClient {
        let profile = makeProfile(baseURL: URL(string: base)!)
        let store = TokenStore(profileID: profile.id, keychainStore: MockKeychainStore())
        try store.saveToken("jwt")
        return PlankaClient(profile: profile, tokenStore: store, httpClient: http)
    }

    @Test("saves the file, signed in through the cookie PLANKA expects")
    func download() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        http.stub(data: Data("%PDF".utf8))
        let file = try await client().downloadAttachment(attachment(), to: directory)

        #expect(try Data(contentsOf: file) == Data("%PDF".utf8))
        #expect(file.lastPathComponent == "Report.pdf")
        let request = try #require(http.lastRequest)
        #expect(request.value(forHTTPHeaderField: "Cookie") == "accessToken=jwt")
        #expect(!request.httpShouldHandleCookies)
        #expect(request.url?.absoluteString == "https://planka.example.com/attachments/at1/download/Report.pdf")
    }

    @Test("a second opening reuses the local copy")
    func reuse() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        http.stub(data: Data("one".utf8))
        let first = try await client().downloadAttachment(attachment(), to: directory)
        http.stubbedError = URLError(.notConnectedToInternet)
        let second = try await client().downloadAttachment(attachment(), to: directory)
        #expect(first == second)
    }

    @Test("asks the profile's address, whatever BASE_URL the server is set to")
    func rebased() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        http.stub(data: Data())
        let file = try attachment(data: #"{ "url": "http://localhost:3000/attachments/at1/download/my plan#2.pdf" }"#)
        _ = try await client(base: "https://example.com/planka").downloadAttachment(file, to: directory)
        let request = try #require(http.lastRequest)
        #expect(request.url?.absoluteString == "https://example.com/planka/attachments/at1/download/my%20plan%232.pdf")
        #expect(request.value(forHTTPHeaderField: "Cookie") == "accessToken=jwt")
    }

    @Test("a refusal is a typed error and leaves no file", arguments: [(401, PlankaAPIError.unauthorized), (404, .notFound)])
    func refused(status: Int, expected: PlankaAPIError) async throws {
        http.stub(json: "{}", statusCode: status)
        let client = try client()
        let file = try attachment()
        await #expect(throws: expected) { try await client.downloadAttachment(file, to: directory) }
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test("the token never goes to another host")
    func foreignHost() async throws {
        http.stub(data: Data())
        _ = try await client().imageData(url: #require(URL(string: "https://cdn.example.org/x.png")))
        let request = try #require(http.lastRequest)
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test("a redirect keeps the token on the same server only", arguments: [
        ("https://planka.example.com/other", true),
        ("https://evil.example.org/", false),
        ("http://planka.example.com/", false),
        ("https://planka.example.com:8443/", false),
    ])
    func redirect(target: String, keeps: Bool) throws {
        var request = try URLRequest(url: #require(URL(string: target)))
        request.setValue("accessToken=jwt", forHTTPHeaderField: "Cookie")
        request.setValue("Bearer jwt", forHTTPHeaderField: "Authorization")
        let result = RedirectGuard.redirect(request, from: URL(string: "https://planka.example.com/attachments/1"))
        #expect((result.value(forHTTPHeaderField: "Cookie") != nil) == keeps)
        #expect((result.value(forHTTPHeaderField: "Authorization") != nil) == keeps)
    }
}
