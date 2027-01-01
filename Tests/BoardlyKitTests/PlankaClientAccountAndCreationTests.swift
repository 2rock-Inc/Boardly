import Foundation
import Testing
@testable import BoardlyKit

@Suite("PlankaClient — creation, duplication and account")
struct PlankaClientAccountAndCreationTests {
    private static let userJSON = #"{"id":"u1","role":"admin","name":"Alice","isDeactivated":false}"#
    /// Payload subject: "u1".
    private static let token = "h.eyJzdWJqZWN0IjoidTEifQ.s"

    let http = MockHTTPClient()
    let tokenStore: TokenStore
    let client: PlankaClient

    init() throws {
        let profile = makeProfile(baseURL: URL(string: "https://example.com/planka")!)
        tokenStore = TokenStore(profileID: profile.id, keychainStore: MockKeychainStore())
        try tokenStore.saveToken(Self.token)
        client = PlankaClient(profile: profile, tokenStore: tokenStore, httpClient: http)
    }

    private func body() throws -> [String: Any] {
        let data = try #require(http.lastRequest?.httpBody)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func expectRequest(_ method: String, _ path: String) {
        #expect(http.lastRequest?.httpMethod == method)
        #expect(http.lastRequest?.url?.path == "/planka/api" + path)
    }

    // MARK: - Creation

    @Test("a card is created with a type, which the server requires")
    func createCard() async throws {
        http.stub(json: #"{"item":{"id":"c1","boardId":"b1","listId":"l1","name":"New"}}"#)
        _ = try await client.createCard(listId: "l1", name: "New", position: 1, type: "story")
        #expect(try body()["type"] as? String == "story")
    }

    @Test("a card is duplicated at the given position")
    func duplicateCard() async throws {
        http.stub(json: #"{"item":{"id":"c2","boardId":"b1","listId":"l1","name":"New (copy)"},"included":{}}"#)
        let copy = try await client.duplicateCard(id: "c1", position: 12)
        expectRequest("POST", "/cards/c1/duplicate")
        #expect(try body()["position"] as? Double == 12)
        #expect(copy.card.id == "c2")
    }

    @Test("a project is private, and an absent description is not sent")
    func createProject() async throws {
        http.stub(json: #"{"item":{"id":"p1","name":"P"},"included":{"projectManagers":[]}}"#)
        _ = try await client.createProject(name: "P", description: nil)
        expectRequest("POST", "/projects")
        let body = try body()
        #expect(body["type"] as? String == "private")
        #expect(body["description"] == nil)
    }

    @Test("a board is sent as a form")
    func createBoard() async throws {
        http.stub(json: #"{"item":{"id":"b1","projectId":"p1","name":"B"},"included":{"boardMemberships":[]}}"#)
        _ = try await client.createBoard(projectId: "p1", name: "B", position: 65536)
        expectRequest("POST", "/projects/p1/boards")
        let form = try String(decoding: #require(http.lastRequest?.httpBody), as: UTF8.self)
        #expect(form.contains("name=\"name\"\r\n\r\nB\r\n"))
        #expect(form.contains("name=\"position\"\r\n\r\n65536.0\r\n"))
    }

    @Test("a list is created active")
    func createList() async throws {
        http.stub(json: #"{"item":{"id":"l1","boardId":"b1","type":"active","name":"To Do"}}"#)
        _ = try await client.createList(boardId: "b1", name: "To Do", position: 1)
        expectRequest("POST", "/boards/b1/lists")
        #expect(try body()["type"] as? String == "active")
    }

    // MARK: - Account

    @Test("username and email carry the current password")
    func usernameAndEmail() async throws {
        http.stub(json: #"{"item":\#(Self.userJSON)}"#)
        _ = try await client.updateCurrentUsername("alice", currentPassword: "pw")
        expectRequest("PATCH", "/users/u1/username")
        #expect(try body() as? [String: String] == ["username": "alice", "currentPassword": "pw"])
        _ = try await client.updateCurrentEmail("a@x.io", currentPassword: "pw")
        expectRequest("PATCH", "/users/u1/email")
        #expect(try body() as? [String: String] == ["email": "a@x.io", "currentPassword": "pw"])
    }

    @Test("changing the password stores the replacement token")
    func passwordReplacesToken() async throws {
        http.stub(json: #"{"item":\#(Self.userJSON),"included":{"accessToken":"new-token"}}"#)
        try await client.updateCurrentPassword("new", currentPassword: "old")
        expectRequest("PATCH", "/users/u1/password")
        #expect(try tokenStore.loadToken() == "new-token")
    }

    @Test("a wrong current password is refused without ending the session")
    func wrongPassword() async throws {
        http.stub(json: #"{"code":"E_FORBIDDEN","message":"Invalid current password"}"#, statusCode: 403)
        await #expect(throws: PlankaAPIError.forbidden) {
            try await client.updateCurrentPassword("new", currentPassword: "bad")
        }
        #expect(try tokenStore.loadToken() == Self.token)
    }

    @Test("removing the photo sends an explicit null")
    func removeAvatar() throws {
        let removal = try JSONEncoder().encode(UserPatch(removeAvatar: true))
        #expect(String(decoding: removal, as: UTF8.self) == #"{"avatar":null}"#)
        let rename = try JSONEncoder().encode(UserPatch(name: "Al"))
        #expect(String(decoding: rename, as: UTF8.self) == #"{"name":"Al"}"#)
    }

    @Test("a photo is read from the profile's address, whatever address the server gives")
    func avatarAddress() async throws {
        let user = try JSONDecoder.planka.decode(User.self, from: Data("""
        {"id":"u1","role":"boardUser","name":"Alice","isDeactivated":false,"avatar":{
          "url":"http://internal:1337/user-avatars/f/original.jpg",
          "thumbnailUrls":{"cover180":"http://internal:1337/user-avatars/f/cover-180.jpg"}}}
        """.utf8))
        http.stub(data: Data([1]))
        #expect(try await client.avatarData(rawURL: #require(user.avatarURL)) == Data([1]))
        #expect(http.lastRequest?.url?.absoluteString == "https://example.com/planka/user-avatars/f/cover-180.jpg")
        #expect(!user.canCreateProjects)
    }

    @Test("locked fields follow the server, or the kind of account when it says nothing")
    func lockedFields() throws {
        func user(_ extra: String) throws -> User {
            try JSONDecoder.planka.decode(User.self, from: Data(
                #"{"id":"u1","role":"admin","name":"A","isDeactivated":false,"avatar":null\#(extra)}"#.utf8))
        }
        #expect(try !user("").isLocked(.email))
        #expect(try user("").avatarURL == nil)
        #expect(try user(#","isSsoUser":true"#).isLocked(.password))
        let partly = try user(#","isSsoUser":true,"lockedFieldNames":["email"]"#)
        #expect(partly.isLocked(.email))
        #expect(!partly.isLocked(.username))
    }
}
