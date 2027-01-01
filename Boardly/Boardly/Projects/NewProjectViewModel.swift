import BoardlyKit
import Foundation
import Observation

@Observable
@MainActor
final class NewProjectViewModel {
    var name = ""
    var description = ""
    var gradient = "green-ninja"
    var createsFirstBoard = true
    private(set) var isSaving = false
    var error: String?
    /// Set once the project exists, even if what comes with it failed.
    private(set) var project: Project?
    /// The project exists, but its background or first board could not be set up.
    var isIncomplete = false

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var canCreate: Bool { !trimmedName.isEmpty && !isSaving && project == nil }

    func create(using client: PlankaClient) async {
        guard canCreate else { return }
        isSaving = true
        error = nil
        defer { isSaving = false }

        let description = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let created: Project
        do {
            created = try await client.createProject(
                name: trimmedName,
                description: description.isEmpty ? nil : description)
            project = created
        } catch {
            self.error = localizedErrorMessage(error)
            return
        }

        do {
            project = try await client.updateProject(
                id: created.id,
                patch: ProjectPatch(backgroundType: "gradient", backgroundGradient: gradient))
            if createsFirstBoard {
                let result = try await BoardStarter.create(
                    name: String(localized: "First Board"),
                    projectId: created.id,
                    withLists: true,
                    using: client)
                isIncomplete = !result.isComplete
            }
        } catch {
            isIncomplete = true
        }
    }
}
