import Foundation
import Testing
@testable import BoardlyKit

@Suite("Card menu actions")
struct CardActionsTests {
    private func board() throws -> BoardPayload {
        try BoardPayload.decode(from: Data("""
        {"item":{"id":"b1","projectId":"p1","name":"Board"},"included":{
          "lists":[{"id":"l1","boardId":"b1","type":"active","name":"To Do","position":1},
                   {"id":"arch","boardId":"b1","type":"archive","name":null,"position":null}],
          "cards":[{"id":"a","boardId":"b1","listId":"l1","name":"A","position":100},
                   {"id":"b","boardId":"b1","listId":"l1","name":"B","position":200,"description":"Some *text*"}],
          "taskLists":[{"id":"tl","cardId":"b","name":"Steps","position":1}],
          "tasks":[{"id":"t1","taskListId":"tl","name":"One","isCompleted":true,"position":1},
                   {"id":"t2","taskListId":"tl","name":"Two","isCompleted":false,"position":2}]}}
        """.utf8))
    }

    @Test("the archive list is found although it is not displayed")
    func archiveList() throws {
        #expect(try board().archiveList?.id == "arch")
    }

    @Test("pinning goes ahead of the first other card")
    func topPosition() throws {
        let payload = try board()
        let a = try #require(payload.card(id: "a")), b = try #require(payload.card(id: "b"))
        #expect(payload.isFirst(a))
        #expect(!payload.isFirst(b))
        #expect(payload.topPosition(for: b) == 50)
    }

    @Test("a copy goes between the card and the next one, or last")
    func positionBelow() throws {
        let payload = try board()
        #expect(try payload.positionBelow(#require(payload.card(id: "a"))) == 150)
        #expect(try payload.positionBelow(#require(payload.card(id: "b"))) == 200 + 65536)
    }

    @Test("inserting a copy twice keeps one of each record")
    func insertCopy() throws {
        var payload = try board()
        let copy = try JSONDecoder.planka.decode(DuplicatedCard.self, from: Data("""
        {"item":{"id":"b2","boardId":"b1","listId":"l1","name":"B (copy)","position":300},
         "included":{"taskLists":[{"id":"tl2","cardId":"b2","name":"Steps","position":1}],
                     "tasks":[{"id":"t3","taskListId":"tl2","name":"One","isCompleted":true,"position":1}]}}
        """.utf8))
        payload.insert(copy)
        payload.insert(copy)
        #expect(payload.cards.count == 3)
        #expect(payload.taskLists.count == 2)
        #expect(payload.tasks.count == 3)
    }

    @Test("Markdown carries the title, link, description and tasks")
    func markdown() throws {
        let payload = try board()
        let text = try payload.markdown(for: #require(payload.card(id: "b")), url: URL(string: "https://x.io/cards/b"))
        #expect(text == "# B\n\n<https://x.io/cards/b>\n\nSome *text*\n\n## Steps\n\n- [x] One\n- [ ] Two")
    }
}
