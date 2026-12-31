import BoardlyKit
import Foundation
import Testing
@testable import Boardly

private final class FileStubHTTP: HTTPClient, @unchecked Sendable {
    var status = 200

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data("hello".utf8), response)
    }
}

private final class NoKeychain: KeychainStoring, @unchecked Sendable {
    func save(_: String, for _: String) throws {}
    func load(for _: String) throws -> String? { nil }
    func delete(for _: String) throws {}
}

@MainActor
@Suite("Attachment preview")
struct AttachmentPreviewTests {
    private let http = FileStubHTTP()

    private var boardVM: BoardViewModel {
        let profile = ServerProfile(id: UUID(), name: "Test", baseURL: URL(string: "https://planka.example.com")!)
        let tokenStore = TokenStore(profileID: profile.id, keychainStore: NoKeychain())
        return BoardViewModel(client: PlankaClient(profile: profile, tokenStore: tokenStore, httpClient: http), boardId: "b1")
    }

    private func attachment() throws -> BoardlyKit.Attachment {
        try JSONDecoder().decode(BoardlyKit.Attachment.self, from: Data("""
        { "id": "at1", "cardId": "c1", "type": "file", "name": "Notes.txt",
          "data": { "url": "https://planka.example.com/attachments/at1/download/Notes.txt" } }
        """.utf8))
    }

    @Test("opening a file hands its local copy to the viewer, and cleans up afterwards")
    func opens() async throws {
        var model: AttachmentPreviewModel? = AttachmentPreviewModel()
        try await model?.open(attachment(), from: boardVM)

        let file = try #require(model?.previewURL)
        #expect(try String(contentsOf: file, encoding: .utf8) == "hello")
        #expect(model?.loadingID == nil)
        #expect(model?.error == nil)

        model = nil
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test("a missing file shows an error instead of an empty viewer")
    func fails() async throws {
        http.status = 404
        let model = AttachmentPreviewModel()
        try await model.open(attachment(), from: boardVM)
        #expect(model.previewURL == nil)
        #expect(model.error != nil)
        #expect(model.loadingID == nil)
    }

    @Test("a second tap cancels the download")
    func cancels() throws {
        let model = AttachmentPreviewModel()
        let file = try attachment()
        model.toggle(file, from: boardVM)
        #expect(model.loadingID == "at1")
        model.toggle(file, from: boardVM)
        #expect(model.loadingID == nil)
    }
}
