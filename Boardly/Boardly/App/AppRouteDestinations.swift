import BoardlyKit
import SwiftUI

extension View {
    /// The screens an `AppRoute` leads to, shared by every tab that owns a navigation path.
    func appRouteDestinations(client: PlankaClient, path: Binding<[AppRoute]>) -> some View {
        navigationDestination(for: AppRoute.self) { route in
            switch route {
            case let .project(id, name):
                ProjectDetailView(client: client, projectId: id, projectName: name, path: path)
            case let .board(id, name, projectName, focusCardId):
                BoardView(
                    client: client,
                    boardId: id,
                    boardName: name,
                    projectName: projectName,
                    focusCardId: focusCardId)
            }
        }
    }
}
