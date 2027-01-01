//
//  BoardViewModelTests.swift
//  BoardlyTests
//
//  View-model-level tests for the Phase 2 kanban CRUD loop. The PlankaClient is
//  real (struct, no protocol to mock) and driven by a routed stub HTTPClient, so
//  these exercise optimistic local-state updates AND the request the client emits,
//  with no real network.
//

import BoardlyKit
import Foundation
import Testing
@testable import Boardly

// MARK: - Test doubles

/// Routes responses by `"METHOD /path"` and records every request it receives.
private final class StubHTTPClient: HTTPClient, @unchecked Sendable {
    /// status code + JSON body, keyed by `"METHOD /api/path"`.
    var routes: [String: (Int, String)] = [:]
    /// Answers served first, in order, before falling back to `routes`.
    var queued: [String: [(Int, String)]] = [:]
    private(set) var requests: [URLRequest] = []

    /// Every request made so far, as `"METHOD /path"`.
    var calls: [String] { requests.map { "\($0.httpMethod ?? "?") \($0.url?.path ?? "?")" } }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        requests.append(request)
        let method = request.httpMethod ?? "?"
        let path = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.path ?? "?"
        let key = "\(method) \(path)"
        let next = queued[key]?.isEmpty == false ? queued[key]?.removeFirst() : nil
        guard let (status, json) = next ?? routes[key] else {
            Issue.record("Unstubbed request: \(key)")
            throw URLError(.unsupportedURL)
        }
        let resp = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(json.utf8), resp)
    }

    /// Most recent request matching `"METHOD /path"`, for body/header assertions.
    func lastRequest(_ key: String) -> URLRequest? {
        requests.last {
            let method = $0.httpMethod ?? "?"
            let path = URLComponents(url: $0.url!, resolvingAgainstBaseURL: false)?.path ?? "?"
            return key == "\(method) \(path)"
        }
    }
}

private final class InMemoryKeychain: KeychainStoring, @unchecked Sendable {
    func save(_: String, for _: String) throws {}
    func load(for _: String) throws -> String? { nil }
    func delete(for _: String) throws {}
}

// MARK: - Fixtures & helpers

@MainActor
private func makeViewModel(_ stub: StubHTTPClient, boardId: String = "b1") -> BoardViewModel {
    let profile = ServerProfile(id: UUID(), name: "Test", baseURL: URL(string: "https://planka.example.com")!)
    let tokenStore = TokenStore(profileID: profile.id, keychainStore: InMemoryKeychain())
    let client = PlankaClient(profile: profile, tokenStore: tokenStore, httpClient: stub)
    return BoardViewModel(client: client, boardId: boardId)
}

/// A board with two active lists (`l1`, `l2`), one card (`c1` in `l1`),
/// one task list (`tl1` on `c1`) and one open task (`t1`).
private let boardJSON = """
{
  "item": { "id": "b1", "projectId": "p1", "name": "Board" },
  "included": {
    "lists": [
      { "id": "l1", "boardId": "b1", "type": "active", "name": "To Do", "position": 1 },
      { "id": "l2", "boardId": "b1", "type": "active", "name": "Doing", "position": 2 }
    ],
    "cards": [
      { "id": "c1", "boardId": "b1", "listId": "l1", "name": "Card A", "position": 1 }
    ],
    "taskLists": [
      { "id": "tl1", "cardId": "c1", "name": "Checklist", "position": 1 }
    ],
    "tasks": [
      { "id": "t1", "taskListId": "tl1", "name": "Step 1", "isCompleted": false, "position": 1 }
    ]
  }
}
"""

private func card(id: String, listId: String, name: String = "Card A") -> String {
    #"{ "item": { "id": "\#(id)", "boardId": "b1", "listId": "\#(listId)", "name": "\#(name)" } }"#
}

private func bodyJSON(_ request: URLRequest?) -> [String: Any] {
    guard let data = request?.httpBody,
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return [:] }
    return obj
}

// MARK: - Tests

@MainActor
@Suite("BoardViewModel — Phase 2 CRUD")
struct BoardViewModelTests {
    @Test("load() populates the payload from getBoard")
    func loadPopulatesPayload() async {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, boardJSON)
        let vm = makeViewModel(stub)

        await vm.load()

        #expect(vm.error == nil)
        #expect(vm.payload?.cards.count == 1)
        #expect(vm.payload?.sortedLists().count == 2)
    }

    @Test("exportCSV emits a header and a row per card")
    func exportCSV() async {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, boardJSON)
        let vm = makeViewModel(stub)
        await vm.load()

        let csv = vm.exportCSV()
        let lines = csv.split(separator: "\n")
        #expect(lines.first == "List,Card,Labels,Members,Due,Completed")
        #expect(csv.contains("To Do,Card A"))
        #expect(lines.count == 2) // header + the single card c1
    }

    @Test("createList adds the list after the last one, once even if the socket announced it")
    func createList() async {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, boardJSON)
        stub.routes["POST /api/boards/b1/lists"] = (200, """
        { "item": { "id": "l3", "boardId": "b1", "type": "active", "name": "Done", "position": 65538 } }
        """)
        let vm = makeViewModel(stub)
        await vm.load()

        let list = await vm.createList(name: " Done ")
        if let list { vm.payload = vm.payload?.applying(.listCreated(list)) }

        #expect(vm.error == nil)
        #expect(vm.payload?.sortedLists().map(\.id) == ["l1", "l2", "l3"])
        let body = bodyJSON(stub.lastRequest("POST /api/boards/b1/lists"))
        #expect(body["name"] as? String == "Done")
        #expect(body["position"] as? Double == 65538)
    }

    @Test("createList ignores a blank name and reports a refusal")
    func createListFailures() async {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, boardJSON)
        stub.routes["POST /api/boards/b1/lists"] = (403, #"{ "code": "E_FORBIDDEN", "message": "No" }"#)
        let vm = makeViewModel(stub)
        await vm.load()

        #expect(await vm.createList(name: "  ") == nil)
        #expect(stub.lastRequest("POST /api/boards/b1/lists") == nil)
        #expect(await vm.createList(name: "Done") == nil)
        #expect(vm.error != nil)
        #expect(vm.payload?.sortedLists().count == 2)
    }

    // MARK: Deleting a list

    /// `boardJSON` with the given cards, as (id, listId), in place of its own.
    private func board(cards: [(String, String)]) -> String {
        let rows = cards.enumerated().map { index, card in
            #"{ "id": "\#(card.0)", "boardId": "b1", "listId": "\#(card.1)", "name": "Card", "position": \#(index + 1) }"#
        }
        return boardJSON.replacingOccurrences(
            of: #"{ "id": "c1", "boardId": "b1", "listId": "l1", "name": "Card A", "position": 1 }"#,
            with: rows.joined(separator: ", "))
    }

    private let deletedL1 = #"{ "item": { "id": "l1", "boardId": "b1", "type": "active" }, "included": { "cards": [] } }"#

    private func list(_ id: String, in vm: BoardViewModel) throws -> PlankaList {
        try #require(vm.payload?.sortedLists().first { $0.id == id })
    }

    @Test("deleting a list moves its cards, in order, before the list goes")
    func deleteListMovingCards() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, board(cards: [("c1", "l1"), ("c2", "l1"), ("c3", "l2")]))
        let vm = makeViewModel(stub)
        await vm.load()
        let list1 = try list("l1", in: vm)
        stub.queued["GET /api/boards/b1"] = [
            (200, board(cards: [("c1", "l1"), ("c2", "l1"), ("c3", "l2")])),
            (200, board(cards: [("c1", "l2"), ("c2", "l2"), ("c3", "l2")])),
        ]
        stub.routes["PATCH /api/cards/c1"] = (
            200, #"{ "item": { "id": "c1", "boardId": "b1", "listId": "l2", "name": "Card", "position": 65539 } }"#)
        stub.routes["PATCH /api/cards/c2"] = (200, card(id: "c2", listId: "l2"))
        stub.routes["DELETE /api/lists/l1"] = (200, deletedL1)

        try await vm.deleteList(list1, cards: .list(id: "l2"))

        #expect(stub.calls.suffix(5) == [
            "GET /api/boards/b1", "PATCH /api/cards/c1", "PATCH /api/cards/c2",
            "GET /api/boards/b1", "DELETE /api/lists/l1",
        ])
        let first = bodyJSON(stub.lastRequest("PATCH /api/cards/c1"))
        #expect(first["listId"] as? String == "l2")
        #expect(first["position"] as? Double == 65539) // below c3, at 3
        #expect(bodyJSON(stub.lastRequest("PATCH /api/cards/c2"))["position"] as? Double == 131_075)
        #expect(vm.payload?.sortedLists().map(\.id) == ["l2"])
        #expect(vm.payload?.cards.count == 3)
    }

    @Test("a card that can't be moved keeps the list")
    func deleteListMoveRefused() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, board(cards: [("c1", "l1"), ("c2", "l1")]))
        stub.routes["PATCH /api/cards/c1"] = (200, card(id: "c1", listId: "l2"))
        stub.routes["PATCH /api/cards/c2"] = (403, #"{"code":"E_FORBIDDEN"}"#)
        let vm = makeViewModel(stub)
        await vm.load()
        let list1 = try list("l1", in: vm)

        await #expect(throws: PlankaAPIError.forbidden) { try await vm.deleteList(list1, cards: .list(id: "l2")) }

        #expect(!stub.calls.contains("DELETE /api/lists/l1"))
        #expect(vm.payload?.sortedLists().count == 2)
        #expect(vm.payload?.card(id: "c1")?.listId == "l2")
    }

    @Test("a card added while the others were moving keeps the list")
    func deleteListCardAddedMeanwhile() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, board(cards: [("c1", "l1")]))
        stub.routes["PATCH /api/cards/c1"] = (200, card(id: "c1", listId: "l2"))
        let vm = makeViewModel(stub)
        await vm.load()
        let list1 = try list("l1", in: vm)
        stub.queued["GET /api/boards/b1"] = [
            (200, board(cards: [("c1", "l1")])),
            (200, board(cards: [("c1", "l2"), ("c2", "l1")])),
        ]

        await #expect(throws: PlankaAPIError.conflict) { try await vm.deleteList(list1, cards: .list(id: "l2")) }

        #expect(!stub.calls.contains("DELETE /api/lists/l1"))
        #expect(vm.payload?.card(id: "c2") != nil)
    }

    @Test("a list confirmed as empty is kept if it has cards after all")
    func deleteEmptyList() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, board(cards: []))
        stub.routes["DELETE /api/lists/l1"] = (200, deletedL1)
        let vm = makeViewModel(stub)
        await vm.load()
        let list1 = try list("l1", in: vm)

        stub.queued["GET /api/boards/b1"] = [(200, board(cards: [("c1", "l1")]))]
        await #expect(throws: PlankaAPIError.conflict) { try await vm.deleteList(list1, cards: nil) }
        #expect(!stub.calls.contains("DELETE /api/lists/l1"))

        try await vm.deleteList(list1, cards: nil)
        #expect(vm.payload?.sortedLists().map(\.id) == ["l2"])
    }

    @Test("sending the cards to the trash deletes the list straight away")
    func deleteListTrashingCards() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, board(cards: [("c1", "l1"), ("c2", "l2")]))
        stub.routes["DELETE /api/lists/l1"] = (200, deletedL1)
        let vm = makeViewModel(stub)
        await vm.load()

        try await vm.deleteList(list("l1", in: vm), cards: .trash)

        #expect(stub.calls == ["GET /api/boards/b1", "DELETE /api/lists/l1"])
        #expect(vm.payload?.sortedLists().map(\.id) == ["l2"])
        #expect(vm.payload?.cards.map(\.id) == ["c2"])
    }

    @Test("createCard appends the returned card to the payload")
    func createCardAppends() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, boardJSON)
        stub.routes["POST /api/lists/l2/cards"] = (200, card(id: "c2", listId: "l2", name: "New"))
        let vm = makeViewModel(stub)
        await vm.load()
        let list2 = try #require(vm.payload?.sortedLists().first { $0.id == "l2" })

        await vm.createCard(in: list2, name: "New")

        #expect(vm.error == nil)
        #expect(vm.payload?.cards.count == 2)
        #expect(vm.payload?.cards.contains { $0.id == "c2" } == true)
        // Position is computed as last-in-list + 65536; l2 was empty → 65536.
        let body = bodyJSON(stub.lastRequest("POST /api/lists/l2/cards"))
        #expect(body["name"] as? String == "New")
        #expect(body["type"] as? String == "project")
        #expect(body["position"] as? Double == 65536)
    }

    @Test("duplicateCard adds the copy right below the original")
    func duplicateCard() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, boardJSON)
        stub.routes["POST /api/cards/c1/duplicate"] = (200, """
        { "item": { "id": "c9", "boardId": "b1", "listId": "l1", "name": "Card A (copy)", "position": 9 }, "included": {} }
        """)
        let vm = makeViewModel(stub)
        await vm.load()

        #expect(try await vm.duplicateCard(#require(vm.payload?.card(id: "c1"))))

        #expect(vm.payload?.card(id: "c9") != nil)
        #expect(bodyJSON(stub.lastRequest("POST /api/cards/c1/duplicate"))["position"] as? Double == 65537)
    }

    @Test("archiveCard sends the card to the archive list and drops it from the board")
    func archiveCard() async throws {
        let stub = StubHTTPClient()
        let archive = #"{ "id": "arch", "boardId": "b1", "type": "archive" }, "#
        stub.routes["GET /api/boards/b1"] = (
            200, boardJSON.replacingOccurrences(of: #""lists": ["#, with: #""lists": [\#(archive)"#))
        stub.routes["PATCH /api/cards/c1"] = (200, card(id: "c1", listId: "arch"))
        let vm = makeViewModel(stub)
        await vm.load()

        #expect(try await vm.archiveCard(#require(vm.payload?.card(id: "c1"))))

        #expect(vm.payload?.cards.isEmpty == true)
        #expect(bodyJSON(stub.lastRequest("PATCH /api/cards/c1"))["listId"] as? String == "arch")
    }

    @Test("a refused archive keeps the card and reports the error")
    func archiveCardRefused() async throws {
        let stub = StubHTTPClient()
        let archive = #"{ "id": "arch", "boardId": "b1", "type": "archive" }, "#
        stub.routes["GET /api/boards/b1"] = (
            200, boardJSON.replacingOccurrences(of: #""lists": ["#, with: #""lists": [\#(archive)"#))
        stub.routes["PATCH /api/cards/c1"] = (403, #"{"code":"E_FORBIDDEN"}"#)
        let vm = makeViewModel(stub)
        await vm.load()

        #expect(try await !vm.archiveCard(#require(vm.payload?.card(id: "c1"))))

        #expect(vm.payload?.cards.count == 1)
        #expect(vm.error != nil)
    }

    @Test("renameCard sends the trimmed name, and nothing for a blank or unchanged one")
    func renameCard() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, boardJSON)
        stub.routes["PATCH /api/cards/c1"] = (200, card(id: "c1", listId: "l1"))
        let vm = makeViewModel(stub)
        await vm.load()
        let original = try #require(vm.payload?.card(id: "c1"))

        await vm.renameCard(original, to: "  ")
        await vm.renameCard(original, to: " \(original.name) ")
        #expect(stub.lastRequest("PATCH /api/cards/c1") == nil)

        await vm.renameCard(original, to: " Renamed ")
        #expect(bodyJSON(stub.lastRequest("PATCH /api/cards/c1"))["name"] as? String == "Renamed")
    }

    @Test("the board's card menu asks before renaming, archiving or deleting")
    func cardMenuAsksFirst() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, boardJSON)
        let vm = makeViewModel(stub)
        await vm.load()
        let original = try #require(vm.payload?.card(id: "c1"))
        let menu = CardMenuModel()

        menu.perform(.rename, on: original, in: vm)
        menu.perform(.archive, on: original, in: vm)
        menu.perform(.delete, on: original, in: vm)

        #expect(menu.draftName == original.name)
        #expect(menu.renaming?.id == "c1")
        #expect(menu.archiving?.id == "c1")
        #expect(menu.deleting?.id == "c1")
        #expect(stub.requests.count == 1)
    }

    @Test("moveCard updates the card's listId locally and PATCHes listId")
    func moveCardUpdatesListId() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, boardJSON)
        stub.routes["PATCH /api/cards/c1"] = (200, card(id: "c1", listId: "l2"))
        let vm = makeViewModel(stub)
        await vm.load()
        let cardC1 = try #require(vm.payload?.cards.first { $0.id == "c1" })
        let list2 = try #require(vm.payload?.sortedLists().first { $0.id == "l2" })

        await vm.moveCard(cardC1, to: list2)

        #expect(vm.error == nil)
        #expect(vm.payload?.card(id: "c1")?.listId == "l2")
        let body = bodyJSON(stub.lastRequest("PATCH /api/cards/c1"))
        #expect(body["listId"] as? String == "l2")
        #expect(body["position"] != nil)
    }

    @Test("deleteCard removes the card from the payload")
    func deleteCardRemoves() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, boardJSON)
        stub.routes["DELETE /api/cards/c1"] = (200, card(id: "c1", listId: "l1"))
        let vm = makeViewModel(stub)
        await vm.load()
        let cardC1 = try #require(vm.payload?.cards.first { $0.id == "c1" })

        await vm.deleteCard(cardC1)

        #expect(vm.error == nil)
        #expect(vm.payload?.cards.isEmpty == true)
    }

    @Test("updateCard with a due date PATCHes an ISO-8601 dueDate string")
    func updateCardDueDate() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, boardJSON)
        stub.routes["PATCH /api/cards/c1"] = (200, card(id: "c1", listId: "l1"))
        let vm = makeViewModel(stub)
        await vm.load()
        let cardC1 = try #require(vm.payload?.cards.first { $0.id == "c1" })

        let due = Date(timeIntervalSince1970: 1_700_000_000)
        await vm.updateCard(cardC1, patch: CardPatch(dueDate: due))

        #expect(vm.error == nil)
        let body = bodyJSON(stub.lastRequest("PATCH /api/cards/c1"))
        let dueString = body["dueDate"] as? String
        #expect(dueString != nil)
        // Round-trips back to the same instant.
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        #expect(formatter.date(from: dueString ?? "") == due)
    }

    @Test("updateCard clearing the due date PATCHes dueDate: null")
    func updateCardClearDueDate() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, boardJSON)
        stub.routes["PATCH /api/cards/c1"] = (200, card(id: "c1", listId: "l1"))
        let vm = makeViewModel(stub)
        await vm.load()
        let cardC1 = try #require(vm.payload?.cards.first { $0.id == "c1" })

        await vm.updateCard(cardC1, patch: CardPatch(clearDueDate: true))

        #expect(vm.error == nil)
        let body = bodyJSON(stub.lastRequest("PATCH /api/cards/c1"))
        #expect(body.keys.contains("dueDate"))
        #expect(body["dueDate"] is NSNull)
    }

    @Test("updateDueDate(to:) sends an ISO date when set and null when cleared")
    func updateDueDateChoosesPatchShape() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, boardJSON)
        stub.routes["PATCH /api/cards/c1"] = (200, card(id: "c1", listId: "l1"))
        let vm = makeViewModel(stub)
        await vm.load()
        let cardC1 = try #require(vm.payload?.cards.first { $0.id == "c1" })

        // Set → ISO-8601 string.
        await vm.updateDueDate(cardC1, to: Date(timeIntervalSince1970: 1_700_000_000))
        #expect(bodyJSON(stub.lastRequest("PATCH /api/cards/c1"))["dueDate"] is String)

        // Clear → explicit null.
        await vm.updateDueDate(cardC1, to: nil)
        let cleared = bodyJSON(stub.lastRequest("PATCH /api/cards/c1"))
        #expect(cleared.keys.contains("dueDate"))
        #expect(cleared["dueDate"] is NSNull)
    }

    @Test("toggleTask flips isCompleted locally and PATCHes the new value")
    func toggleTaskFlips() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, boardJSON)
        stub.routes["PATCH /api/tasks/t1"] = (200, """
        { "item": { "id": "t1", "taskListId": "tl1", "name": "Step 1", "isCompleted": true, "position": 1 } }
        """)
        let vm = makeViewModel(stub)
        await vm.load()
        let task = try #require(vm.payload?.tasks.first { $0.id == "t1" })

        await vm.toggleTask(task)

        #expect(vm.error == nil)
        #expect(vm.payload?.tasks.first { $0.id == "t1" }?.isCompleted == true)
        let body = bodyJSON(stub.lastRequest("PATCH /api/tasks/t1"))
        #expect(body["isCompleted"] as? Bool == true)
    }

    @Test("createTask appends the returned task")
    func createTaskAppends() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, boardJSON)
        stub.routes["POST /api/task-lists/tl1/tasks"] = (200, """
        { "item": { "id": "t2", "taskListId": "tl1", "name": "Step 2", "isCompleted": false, "position": 65537 } }
        """)
        let vm = makeViewModel(stub)
        await vm.load()
        let taskList = try #require(vm.payload?.taskLists.first { $0.id == "tl1" })

        await vm.createTask(in: taskList, name: "Step 2")

        #expect(vm.error == nil)
        #expect(vm.payload?.tasks.count == 2)
        #expect(vm.payload?.tasks.contains { $0.id == "t2" } == true)
    }

    @Test("deleteTask removes the task from the payload")
    func deleteTaskRemoves() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, boardJSON)
        stub.routes["DELETE /api/tasks/t1"] = (200, """
        { "item": { "id": "t1", "taskListId": "tl1", "name": "Step 1", "isCompleted": false, "position": 1 } }
        """)
        let vm = makeViewModel(stub)
        await vm.load()
        let task = try #require(vm.payload?.tasks.first { $0.id == "t1" })

        await vm.deleteTask(task)

        #expect(vm.error == nil)
        #expect(vm.payload?.tasks.isEmpty == true)
    }

    @Test("a failed mutation sets error and leaves the payload unchanged")
    func failedMutationKeepsState() async throws {
        let stub = StubHTTPClient()
        stub.routes["GET /api/boards/b1"] = (200, boardJSON)
        stub.routes["PATCH /api/cards/c1"] = (403, #"{ "code": "E_FORBIDDEN" }"#)
        let vm = makeViewModel(stub)
        await vm.load()
        let cardC1 = try #require(vm.payload?.cards.first { $0.id == "c1" })
        let list2 = try #require(vm.payload?.sortedLists().first { $0.id == "l2" })

        await vm.moveCard(cardC1, to: list2)

        #expect(vm.error != nil)
        // Optimistic move was not applied — card stays in its original list.
        #expect(vm.payload?.card(id: "c1")?.listId == "l1")
    }
}
