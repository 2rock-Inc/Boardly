import BoardlyKit
import Foundation
import SwiftUI
import Testing
@testable import Boardly

private final class NotificationsStubHTTP: HTTPClient, @unchecked Sendable {
    private(set) var requests: [URLRequest] = []

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        requests.append(request)
        let json = request.httpMethod == "PATCH" ? """
        {"item":{"id":"n1","userId":"u1","creatorUserId":"u2","boardId":"b1","cardId":"c1","type":"moveCard",
         "data":{},"isRead":true}}
        """ : """
        {"items":[
          {"id":"n1","userId":"u1","creatorUserId":"u2","boardId":"b1","cardId":"c1","type":"moveCard",
           "data":{"card":{"name":"Tabs"},"toList":{"name":"Doing"}},"isRead":false,"createdAt":"2026-07-02T07:30:00.000Z"},
          {"id":"n2","userId":"u1","creatorUserId":"u2","boardId":"b1","cardId":"c1","type":"moveCard",
           "data":{"card":{"name":"Tabs"}},"isRead":false,"createdAt":"2026-07-02T06:30:00.000Z"},
          {"id":"n3","userId":"u1","creatorUserId":"u2","boardId":"b1","cardId":"c1","type":"commentCard",
           "data":{"card":{"name":"Bob"}},"isRead":false,"createdAt":"2026-07-02T05:30:00.000Z"}],
         "included":{"users":[{"id":"u2","role":"boardUser","name":"Bob","isDeactivated":false}]}}
        """
        let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (Data(json.utf8), resp)
    }
}

private final class EphemeralKeychain: KeychainStoring, @unchecked Sendable {
    private var store: [String: String] = [:]
    func save(_ value: String, for key: String) throws { store[key] = value }
    func load(for key: String) throws -> String? { store[key] }
    func delete(for key: String) throws { store[key] = nil }
}

@MainActor
@Suite("NotificationsViewModel")
struct NotificationsViewModelTests {
    private func loaded(http: NotificationsStubHTTP = NotificationsStubHTTP()) async throws -> NotificationsViewModel {
        let profile = try ServerProfile(name: "T", baseURL: #require(URL(string: "https://mock.local")))
        let vm = NotificationsViewModel(client: PlankaClient(
            profile: profile,
            tokenStore: TokenStore(profileID: profile.id, keychainStore: EphemeralKeychain()),
            httpClient: http))
        await vm.load()
        try #require(vm.notifications.count == 3)
        return vm
    }

    /// The substrings carrying the emphasized font, in reading order.
    private func emphasized(_ line: AttributedString) -> [String] {
        let bold = Font.sans(13.5, .bold, relativeTo: .subheadline)
        return line.runs.filter { $0.font == bold }.map { String(line[$0.range].characters) }
    }

    @Test("a move names the destination list, all names emphasized")
    func moveWithDestination() async throws {
        let vm = try await loaded()
        #expect(emphasized(vm.line(for: vm.notifications[0])) == ["Bob", "Tabs", "Doing"])
    }

    @Test("a move without a destination list still names the card")
    func moveWithoutDestination() async throws {
        let vm = try await loaded()
        #expect(emphasized(vm.line(for: vm.notifications[1])) == ["Bob", "Tabs"])
    }

    @Test("a card named like the actor is emphasized separately")
    func sameName() async throws {
        let vm = try await loaded()
        #expect(emphasized(vm.line(for: vm.notifications[2])) == ["Bob", "Bob"])
    }

    @Test("opening a notification leads to its card, on its board")
    func routeToCard() async throws {
        let vm = try await loaded()
        #expect(vm.route(for: vm.notifications[0]) == .board(id: "b1", name: "", focusCardId: "c1"))
    }

    @Test("marking as read removes that notification only, and tells the server")
    func markRead() async throws {
        let http = NotificationsStubHTTP()
        let vm = try await loaded(http: http)
        await vm.markRead(vm.notifications[0])
        #expect(vm.notifications.map(\.id) == ["n2", "n3"])
        #expect(vm.unreadCount == 2)
        let request = try #require(http.requests.last)
        #expect(request.httpMethod == "PATCH")
        #expect(request.url?.path().hasSuffix("/notifications/n1") == true)
    }
}
