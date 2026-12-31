import BoardlyKit
import Foundation

/// Creates boards that can be used right away: the app has no screen to add lists.
enum BoardStarter {
    struct Result {
        let board: Board
        /// False when the board exists but some of its lists could not be created.
        let isComplete: Bool
    }

    static var listNames: [String] {
        [String(localized: "To Do"), String(localized: "In Progress"), String(localized: "Done")]
    }

    /// Throws only if the board itself was not created.
    static func create(
        name: String,
        projectId: String,
        position: Double = 65536,
        withLists: Bool,
        using client: PlankaClient) async throws -> Result
    {
        let board = try await client.createBoard(projectId: projectId, name: name, position: position)
        guard withLists else { return Result(board: board, isComplete: true) }
        do {
            for (index, name) in listNames.enumerated() {
                _ = try await client.createList(boardId: board.id, name: name, position: Double(index + 1) * 65536)
            }
            return Result(board: board, isComplete: true)
        } catch {
            BoardlyLog.tag(.board).warning("Board created without all its lists", metadata: ["board": board.id])
            return Result(board: board, isComplete: false)
        }
    }
}
