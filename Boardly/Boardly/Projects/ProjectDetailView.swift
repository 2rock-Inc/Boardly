import BoardlyKit
import PhotosUI
import SwiftUI

struct BoardStat: Identifiable {
    let board: Board
    var counts: BoardCounts?
    /// One entry per list, in board order: whether it holds at least one card.
    var filledLists: [Bool] = []
    var id: String { board.id }
}

@Observable
@MainActor
final class ProjectDetailViewModel {
    var project: Project?
    var stats: [BoardStat] = []
    var backgroundImages: [BackgroundImage] = []
    var managers: [ProjectManager] = []
    var managerUsers: [User] = []
    var allUsers: [User] = []
    var baseGroups: [BaseCustomFieldGroup] = []
    var customFields: [CustomField] = []
    private var currentUserId: String?
    var isLoading = true
    var error: String?

    func load(projectId: String, using client: PlankaClient) async {
        isLoading = true
        defer { isLoading = false }
        do {
            let payload = try await client.getProjects()
            guard let project = payload.projects.first(where: { $0.id == projectId }) else {
                error = String(localized: "Project not found.")
                return
            }
            self.project = project
            backgroundImages = payload.backgroundImages
            managers = payload.managers(for: project)
            managerUsers = payload.managerUsers(for: project)
            allUsers = payload.users
            baseGroups = payload.baseGroups(for: project)
            customFields = payload.customFields
            currentUserId = client.currentUserId()
            let boards = payload.boards(for: project)
            stats = boards.map { BoardStat(board: $0) }
            await loadCounts(client: client)
        } catch {
            self.error = localizedErrorMessage(error)
        }
    }

    /// The current user may edit the project only if they're one of its managers.
    var isManager: Bool {
        guard let currentUserId else { return false }
        return managers.contains { $0.userId == currentUserId }
    }

    var hasBoards: Bool { !stats.isEmpty }

    func user(_ id: String) -> User? { allUsers.first { $0.id == id } }
    func isMe(_ id: String) -> Bool { id == currentUserId }
    func fields(in group: BaseCustomFieldGroup) -> [CustomField] {
        customFields.filter { $0.baseCustomFieldGroupId == group.id }
            .sorted { ($0.position ?? 0) < ($1.position ?? 0) }
    }

    // MARK: - Boards

    /// Create a board after the existing ones. Returns nil if it was not created.
    func createBoard(name: String, withLists: Bool, using client: PlankaClient) async -> Board? {
        guard let id = project?.id else { return nil }
        error = nil
        let position = (stats.compactMap(\.board.position).max() ?? 0) + 65536
        do {
            let result = try await BoardStarter.create(
                name: name, projectId: id, position: position, withLists: withLists, using: client)
            stats.append(BoardStat(board: result.board))
            return result.board
        } catch {
            self.error = localizedErrorMessage(error)
            return nil
        }
    }

    // MARK: - Editing (General)

    @discardableResult
    func saveGeneral(name: String, description: String, using client: PlankaClient) async -> Bool {
        guard let id = project?.id else { return false }
        error = nil
        do {
            project = try await client.updateProject(id: id, patch: ProjectPatch(name: name, description: description))
            return true
        } catch {
            self.error = String(localized: "Couldn’t save the project.")
            return false
        }
    }

    func setHidden(_ hidden: Bool, using client: PlankaClient) async {
        guard let id = project?.id else { return }
        error = nil
        do {
            project = try await client.updateProject(id: id, patch: ProjectPatch(isHidden: hidden))
        } catch {
            self.error = String(localized: "Couldn’t change visibility.")
        }
    }

    @discardableResult
    func deleteProject(using client: PlankaClient) async -> Bool {
        guard let id = project?.id, !hasBoards else { return false }
        error = nil
        do {
            try await client.deleteProject(id: id)
            return true
        } catch {
            self.error = String(localized: "Couldn’t delete the project.")
            return false
        }
    }

    // MARK: - Managers

    /// Board members not already managers — candidates to add.
    func addableUsers() -> [User] {
        let managerIds = Set(managers.map(\.userId))
        return allUsers.filter { !managerIds.contains($0.id) }
    }

    func addManager(userId: String, using client: PlankaClient) async {
        guard let id = project?.id else { return }
        error = nil
        do {
            let manager = try await client.addProjectManager(projectId: id, userId: userId)
            managers.append(manager)
            if let user = user(userId) { managerUsers.append(user) }
        } catch {
            self.error = String(localized: "Couldn’t add the manager.")
        }
    }

    func removeManager(_ manager: ProjectManager, using client: PlankaClient) async {
        // Keep at least one manager (a project needs one to stay private).
        guard managers.count > 1 else { return }
        error = nil
        let previousManagers = managers
        let previousUsers = managerUsers
        managers.removeAll { $0.id == manager.id }
        managerUsers.removeAll { $0.id == manager.userId }
        do {
            try await client.removeProjectManager(id: manager.id)
        } catch {
            managers = previousManagers
            managerUsers = previousUsers
            self.error = String(localized: "Couldn’t remove the manager.")
        }
    }

    // MARK: - Base custom fields

    func addGroup(name: String, using client: PlankaClient) async {
        guard let id = project?.id else { return }
        error = nil
        do {
            let group = try await client.createBaseCustomFieldGroup(projectId: id, name: name)
            baseGroups.append(group)
        } catch {
            self.error = String(localized: "Couldn’t add the group.")
        }
    }

    func deleteGroup(_ group: BaseCustomFieldGroup, using client: PlankaClient) async {
        error = nil
        let previous = baseGroups
        baseGroups.removeAll { $0.id == group.id }
        do {
            try await client.deleteBaseCustomFieldGroup(id: group.id)
            customFields.removeAll { $0.baseCustomFieldGroupId == group.id }
        } catch {
            baseGroups = previous
            self.error = String(localized: "Couldn’t delete the group.")
        }
    }

    func addField(to group: BaseCustomFieldGroup, name: String, using client: PlankaClient) async {
        error = nil
        let position = (fields(in: group).map { $0.position ?? 0 }.max() ?? 0) + 65536
        do {
            let field = try await client.createBaseCustomField(groupId: group.id, name: name, position: position)
            customFields.append(field)
        } catch {
            self.error = String(localized: "Couldn’t add the field.")
        }
    }

    // MARK: - Background

    /// The uploaded image currently set as the project's background, if any.
    var currentBackgroundImage: BackgroundImage? {
        guard let id = project?.backgroundImageId else { return nil }
        return backgroundImages.first { $0.id == id }
    }

    @discardableResult
    func setGradient(_ name: String, using client: PlankaClient) async -> Bool {
        guard let id = project?.id else { return false }
        error = nil
        do {
            project = try await client.updateProject(
                id: id, patch: ProjectPatch(backgroundType: "gradient", backgroundGradient: name))
            return true
        } catch {
            self.error = String(localized: "Couldn’t change the background.")
            return false
        }
    }

    @discardableResult
    func uploadImage(data: Data, fileName: String, mimeType: String, using client: PlankaClient) async -> Bool {
        guard let id = project?.id else { return false }
        error = nil
        do {
            let image = try await client.uploadBackgroundImage(
                projectId: id, fileName: fileName, mimeType: mimeType, data: data)
            backgroundImages.append(image)
            project = try await client.updateProject(
                id: id, patch: ProjectPatch(backgroundType: "image", backgroundImageId: image.id))
            return true
        } catch {
            self.error = String(localized: "Failed to upload the background image.")
            return false
        }
    }

    @discardableResult
    func clearBackground(using client: PlankaClient) async -> Bool {
        guard let id = project?.id else { return false }
        error = nil
        do {
            project = try await client.updateProject(id: id, patch: ProjectPatch(clearBackground: true))
            return true
        } catch {
            self.error = String(localized: "Couldn’t remove the background.")
            return false
        }
    }

    /// One board fetch per board (bounded drill-in) to surface real card/list counts.
    private func loadCounts(client: PlankaClient) async {
        await withTaskGroup(of: (String, Int, [Bool])?.self) { group in
            for stat in stats {
                let id = stat.board.id
                group.addTask {
                    guard let payload = try? await client.getBoard(id: id) else { return nil }
                    let lists = payload.sortedLists()
                    let occupied = Set(payload.cards.map(\.listId))
                    return (id, payload.cards.count, lists.map { occupied.contains($0.id) })
                }
            }
            for await result in group {
                guard let (id, cards, filled) = result,
                      let idx = stats.firstIndex(where: { $0.board.id == id }) else { continue }
                stats[idx].counts = BoardCounts(cards: cards, lists: filled.count)
                stats[idx].filledLists = filled
            }
        }
    }
}

struct ProjectDetailView: View {
    let client: PlankaClient
    let projectId: String
    let projectName: String
    @Binding var path: [AppRoute]
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel = ProjectDetailViewModel()
    @State private var showEdit = false
    @State private var showNewBoard = false
    /// Opened once the creation sheet is gone.
    @State private var createdBoard: Board?

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 13, alignment: .top), count: 2)

    var body: some View {
        ZStack(alignment: .top) {
            Color.boardlyBackground.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    hero
                    body(for: viewModel.project)
                }
            }
            .ignoresSafeArea(edges: .top)
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await viewModel.load(projectId: projectId, using: client) }
        .sheet(isPresented: $showEdit) {
            EditProjectSheet(viewModel: viewModel, client: client, onDeleted: { dismiss() })
        }
        .sheet(isPresented: $showNewBoard, onDismiss: openCreatedBoard) {
            NewBoardSheet(
                onCreate: { name, withLists in
                    createdBoard = await viewModel.createBoard(name: name, withLists: withLists, using: client)
                    return createdBoard != nil
                },
                error: viewModel.error)
        }
    }

    private func startNewBoard() {
        viewModel.error = nil
        showNewBoard = true
    }

    private func openCreatedBoard() {
        guard let board = createdBoard else { return }
        createdBoard = nil
        path.append(.board(id: board.id, name: board.name, projectName: viewModel.project?.name))
    }

    // MARK: - Hero

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            heroBackground
            // Scrim so white text stays legible over light gradients/images; the plain
            // project color is dark enough on its own.
            if let type = viewModel.project?.backgroundType, !type.isEmpty {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.35)],
                    startPoint: .center,
                    endPoint: .bottom)
            }
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .boardlyTapTarget("Back")
                    Spacer()
                }
                Spacer()
                Text("PROJECT")
                    .font(.boardlyMonoLabel)
                    .tracking(1.3)
                    .foregroundStyle(.white.opacity(0.7))
                HStack(spacing: 10) {
                    Text(viewModel.project?.name ?? projectName)
                        .font(.sans(28, .heavy, relativeTo: .largeTitle))
                        .tracking(-0.7)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    // Edit pencil — only for project managers (design 04).
                    if viewModel.isManager {
                        Button { showEdit = true } label: {
                            Image(systemName: "pencil")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(7)
                                .background(.black.opacity(0.22), in: Circle())
                        }
                        .boardlyTapTarget("Edit project")
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 56)
            .padding(.bottom, 22)
        }
        .frame(height: 220)
        .clipped()
    }

    @ViewBuilder
    private var heroBackground: some View {
        if let project = viewModel.project,
           project.backgroundType == "image",
           let image = viewModel.currentBackgroundImage,
           let url = client.resourceURL(image.url)
        {
            BackgroundImageView(url: url) { await client.imageData(url: $0) }
        } else if let project = viewModel.project,
                  project.backgroundType == "gradient",
                  let name = project.backgroundGradient
        {
            PlankaGradient.linear(name)
        } else {
            projectColor(projectId)
        }
    }

    private func body(for project: Project?) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if let description = project?.description, !description.isEmpty {
                MarkdownText(description, size: 14.5)
                    .foregroundStyle(Color.boardlyTextSecondary)
            }

            HStack {
                BoardlyFieldLabel("Boards · \(viewModel.stats.count)")
                Spacer()
                // The server only lets the project's managers create one.
                if viewModel.isManager {
                    Button { startNewBoard() } label: {
                        Label("Board", systemImage: "plus")
                            .font(.sans(13.5, .bold, relativeTo: .subheadline))
                            .foregroundStyle(Color.accentColor)
                            .contentShape(Rectangle().inset(by: -12))
                    }
                    .buttonStyle(.plain)
                }
            }

            LazyVGrid(columns: columns, spacing: 13) {
                ForEach(viewModel.stats) { stat in
                    Button {
                        path.append(.board(id: stat.board.id, name: stat.board.name, projectName: project?.name))
                    } label: {
                        BoardGridCard(stat: stat)
                    }
                    .buttonStyle(.plain)
                }
                if viewModel.isManager {
                    Button { startNewBoard() } label: { NewBoardCard() }
                        .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 20)
    }
}

private struct BoardGridCard: View {
    let stat: BoardStat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(boardColor(stat.board.id)).frame(height: 6)
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: stat.board.name)
                    .font(.sans(15.5, .bold))
                    .tracking(-0.16)
                    .foregroundStyle(Color.boardlyInk)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)

                miniBar

                Text(verbatim: stat.counts?.summary ?? "…")
                    .font(.sans(12, .semibold, relativeTo: .caption))
                    .foregroundStyle(Color.boardlyMuted)
                    .lineLimit(1)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 124, alignment: .top)
        .boardlySurfaceCard(cornerRadius: 15)
    }

    /// One segment per list, colored when the list holds cards.
    private var miniBar: some View {
        let start = boardlyStableHash(stat.board.id)
        return HStack(spacing: 3) {
            ForEach(Array(stat.filledLists.prefix(8).enumerated()), id: \.offset) { index, filled in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(filled ? boardPalette[(start % boardPalette.count + index) % boardPalette.count] : Color
                        .boardlySeparator)
                    .frame(height: 6)
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

private struct NewBoardCard: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "plus")
                .font(.system(size: 20, weight: .medium))
            Text("New Board")
                .font(.sans(13, .semibold, relativeTo: .subheadline))
        }
        .foregroundStyle(Color.boardlyTextTertiary)
        .frame(maxWidth: .infinity, minHeight: 124)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .foregroundStyle(Color.boardlyEmptyRing))
        .contentShape(Rectangle())
    }
}

// MARK: - Background image (authenticated)

struct BackgroundImageView: View {
    let url: URL
    let load: (URL) async -> Data?
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Color.boardlySurfaceSecondary
            }
        }
        .task(id: url) { image = await load(url).flatMap(UIImage.init(data:)) }
    }
}
