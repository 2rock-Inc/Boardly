//
//  CreationAndAccountTests.swift
//  BoardlyTests
//
//  Creating projects and editing the account take several requests, any of which can
//  fail: these tests lock what is kept and what is reported when that happens.
//

import BoardlyKit
import Foundation
import Testing
@testable import Boardly

/// Answers each `"METHOD /path"` with a status and a body, and records what was asked.
private final class RoutedHTTPClient: HTTPClient, @unchecked Sendable {
    var routes: [String: (Int, String)] = [:]
    private(set) var calls: [String] = []

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let key = "\(request.httpMethod ?? "?") \(request.url?.path ?? "?")"
        calls.append(key)
        let (status, json) = routes[key] ?? (500, "{}")
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(json.utf8), response)
    }
}

/// Holds a token whose subject is "u1".
private struct SignedInKeychain: KeychainStoring {
    func save(_: String, for _: String) throws {}
    func load(for _: String) throws -> String? { "h.eyJzdWJqZWN0IjoidTEifQ.s" }
    func delete(for _: String) throws {}
}

private func makeClient(_ http: RoutedHTTPClient) -> PlankaClient {
    let profile = ServerProfile(id: UUID(), name: "Test", baseURL: URL(string: "https://planka.example.com")!)
    return PlankaClient(
        profile: profile,
        tokenStore: TokenStore(profileID: profile.id, keychainStore: SignedInKeychain()),
        httpClient: http)
}

@MainActor
@Suite("NewProjectViewModel")
struct NewProjectViewModelTests {
    private func makeHTTP() -> RoutedHTTPClient {
        let http = RoutedHTTPClient()
        http.routes["POST /api/projects"] = (200, #"{"item":{"id":"p1","name":"P"}}"#)
        http.routes["PATCH /api/projects/p1"] = (200, #"{"item":{"id":"p1","name":"P"}}"#)
        http.routes["POST /api/projects/p1/boards"] = (200, #"{"item":{"id":"b1","projectId":"p1","name":"B"}}"#)
        http.routes["POST /api/boards/b1/lists"] = (200, #"{"item":{"id":"l1","boardId":"b1","type":"active","name":"L"}}"#)
        return http
    }

    @Test("creates the project, its background, a first board and its three lists")
    func full() async {
        let http = makeHTTP()
        let vm = NewProjectViewModel()
        #expect(!vm.canCreate)
        vm.name = " P "
        await vm.create(using: makeClient(http))
        #expect(vm.project?.id == "p1")
        #expect(!vm.isIncomplete)
        #expect(http.calls.filter { $0 == "POST /api/boards/b1/lists" }.count == 3)
    }

    @Test("a refused project reports the error and can be tried again")
    func refused() async {
        let http = makeHTTP()
        http.routes["POST /api/projects"] = (403, #"{"code":"E_FORBIDDEN"}"#)
        let vm = NewProjectViewModel()
        vm.name = "P"
        await vm.create(using: makeClient(http))
        #expect(vm.project == nil)
        #expect(vm.error != nil)
        #expect(vm.canCreate)
        #expect(http.calls.count == 1)
    }

    @Test("a failure after the project exists never creates it twice")
    func incomplete() async {
        let http = makeHTTP()
        http.routes["POST /api/boards/b1/lists"] = (500, "{}")
        let vm = NewProjectViewModel()
        vm.name = "P"
        await vm.create(using: makeClient(http))
        #expect(vm.isIncomplete)
        #expect(vm.project != nil)
        #expect(!vm.canCreate)
    }
}

@MainActor
@Suite("AccountViewModel")
struct AccountViewModelTests {
    private func user(name: String = "Alice", username: String = "alice", extra: String = "") throws -> User {
        try JSONDecoder().decode(User.self, from: Data(json(name: name, username: username, extra: extra).utf8))
    }

    private func json(name: String, username: String, extra: String = "") -> String {
        #"{"id":"u1","role":"admin","name":"\#(name)","username":"\#(username)","email":"a@x.io","isDeactivated":false\#(extra)}"#
    }

    @Test("only a new username or email asks for the password")
    func passwordNeeded() throws {
        let vm = try AccountViewModel(client: makeClient(RoutedHTTPClient()), user: user())
        #expect(!vm.canSave)
        vm.name = "Al"
        #expect(vm.canSave)
        vm.username = "al1"
        #expect(vm.needsPassword)
        #expect(!vm.canSave)
        vm.currentPassword = "pw"
        #expect(vm.canSave)
    }

    @Test("a wrong password keeps the name that was already saved")
    func partialSave() async throws {
        let http = RoutedHTTPClient()
        http.routes["PATCH /api/users/u1"] = (200, #"{"item":\#(json(name: "Al", username: "alice"))}"#)
        http.routes["PATCH /api/users/u1/username"] = (403, #"{"code":"E_FORBIDDEN","message":"Invalid current password"}"#)
        var reported: [String] = []
        let vm = try AccountViewModel(client: makeClient(http), user: user()) { reported.append($0.name) }
        vm.name = "Al"
        vm.username = "al1"
        vm.currentPassword = "bad"

        #expect(await !vm.save())

        #expect(reported == ["Al"])
        #expect(vm.error != nil)
        #expect(vm.username == "al1")
    }

    @Test("locked fields are never sent")
    func locked() throws {
        let vm = try AccountViewModel(
            client: makeClient(RoutedHTTPClient()),
            user: user(extra: #","lockedFieldNames":["name","email"]"#))
        vm.name = "Al"
        vm.email = "b@x.io"
        #expect(!vm.canSave)
        #expect(vm.hasLockedFields)
    }
}

@MainActor
@Suite("Project background image")
struct ProjectBackgroundImageTests {
    private func makeViewModel() throws -> ProjectDetailViewModel {
        let vm = ProjectDetailViewModel()
        vm.project = try JSONDecoder().decode(Project.self, from: Data(#"{"id":"p1","name":"P"}"#.utf8))
        return vm
    }

    private let upload = "POST /api/projects/p1/background-images"
    private let uploaded = #"{"item":{"id":"i1","projectId":"p1","size":"3","url":"https://x/i.jpg","thumbnailUrls":{}}}"#

    @Test("an uploaded image becomes the project's background")
    func success() async throws {
        let http = RoutedHTTPClient()
        http.routes[upload] = (200, uploaded)
        http.routes["PATCH /api/projects/p1"] = (
            200, #"{"item":{"id":"p1","name":"P","backgroundType":"image","backgroundImageId":"i1"}}"#)
        let vm = try makeViewModel()

        #expect(await vm.uploadImage(data: Data([1]), fileName: "b.jpg", mimeType: "image/jpeg", using: makeClient(http)))

        #expect(http.calls == [upload, "PATCH /api/projects/p1"])
        #expect(vm.currentBackgroundImage?.id == "i1")
        #expect(vm.error == nil)
    }

    @Test("a refusal says why")
    func refused() async throws {
        let http = RoutedHTTPClient()
        http.routes[upload] = (403, #"{"code":"E_FORBIDDEN","message":"Not enough rights"}"#)
        let vm = try makeViewModel()

        #expect(await !vm.uploadImage(data: Data([1]), fileName: "b.jpg", mimeType: "image/jpeg", using: makeClient(http)))

        #expect(vm.error == localizedErrorMessage(PlankaAPIError.forbidden))
        #expect(vm.project?.backgroundImageId == nil)
    }
}
