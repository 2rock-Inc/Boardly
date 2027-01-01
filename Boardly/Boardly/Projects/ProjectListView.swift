import BoardlyKit
import SwiftUI

/// Card and list totals of one board.
struct BoardCounts: Equatable {
    let cards: Int
    let lists: Int

    /// "24 cards · 4 lists", localized.
    var summary: String {
        [String(localized: "\(cards) cards"), String(localized: "\(lists) lists")].joined(separator: " · ")
    }
}

@Observable
@MainActor
final class ProjectListViewModel {
    var payload: ProjectsPayload?
    var currentUser: User?
    var counts: [String: BoardCounts] = [:]
    private var loadingCounts: Set<String> = []
    var isLoading = true
    var error: String?

    func load(using client: PlankaClient) async {
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            let payload = try await client.getProjects()
            self.payload = payload
            await resolveCurrentUser(in: payload, client: client)
        } catch {
            self.error = localizedErrorMessage(error)
        }
    }

    /// Per-board counts for a list row ("N cards"). PLANKA has no lightweight
    /// count endpoint, so each count is a full `getBoard` — loaded lazily when the
    /// row appears (not eagerly for every board) and cached for the session, to
    /// avoid a request burst across all projects on large instances.
    /// A board can be shown twice (favorite card and project row): one request serves both.
    func loadCounts(_ boardId: String, using client: PlankaClient) async {
        guard counts[boardId] == nil, loadingCounts.insert(boardId).inserted else { return }
        defer { loadingCounts.remove(boardId) }
        if let board = try? await client.getBoard(id: boardId) {
            counts[boardId] = BoardCounts(cards: board.cards.count, lists: board.sortedLists().count)
        }
    }

    private func resolveCurrentUser(in payload: ProjectsPayload, client: PlankaClient) async {
        guard let uid = client.currentUserId() else { return }
        if let user = payload.users.first(where: { $0.id == uid }) {
            currentUser = user
        } else {
            // Someone without any project yet isn't listed, and may want to create one.
            currentUser = try? await client.getCurrentUser().user
        }
    }
}

/// Stable project color shared by favorite cards and project headers.
func projectColor(_ id: String) -> Color {
    [Color.labelTeal, .labelBlue, .labelPurple, .labelGreen][boardlyStableHash(id) % 4]
}

struct ProjectListView: View {
    let client: PlankaClient
    @Binding var path: [AppRoute]
    @State private var viewModel = ProjectListViewModel()
    @State private var query = ""
    @State private var showNewProject = false
    /// Opened once the creation sheet is gone.
    @State private var createdProject: Project?

    var body: some View {
        BoardlyScreen(title: "Projects") {
            // The server only lets admins and project owners create one.
            if viewModel.currentUser?.canCreateProjects == true {
                Button { showNewProject = true } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
                .boardlyTapTarget("Add project")
            }
            if let user = viewModel.currentUser {
                AvatarView(name: user.name, photo: user.avatarURL, size: 34, bordered: false)
            }
        } content: {
            Group {
                if viewModel.payload == nil, viewModel.error == nil {
                    ProgressView().tint(.accentColor).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error = viewModel.error {
                    ContentUnavailableView(error, systemImage: "exclamationmark.triangle")
                } else if let payload = viewModel.payload {
                    content(payload)
                }
            }
        }
        .navigationTitle("")
        .toolbar(.hidden, for: .navigationBar)
        .task { await viewModel.load(using: client) }
        .sheet(isPresented: $showNewProject, onDismiss: openCreatedProject) {
            NewProjectSheet(client: client) { createdProject = $0 }
        }
    }

    private func openCreatedProject() {
        guard let project = createdProject else { return }
        createdProject = nil
        path.append(.project(id: project.id, name: project.name ?? ""))
        Task { await viewModel.load(using: client) }
    }

    @ViewBuilder
    private func content(_ payload: ProjectsPayload) -> some View {
        let projects = filteredProjects(payload)
        let favorites = projects.filter { $0.isFavorite == true && !payload.boards(for: $0).isEmpty }

        ScrollView {
            // Lazy so off-screen project cards (and their board rows) don't render
            // — each board row loads its card count on appear, bounding the burst.
            LazyVStack(alignment: .leading, spacing: 14) {
                searchField.padding(.bottom, 8)

                if projects.isEmpty {
                    emptyState
                } else {
                    if !favorites.isEmpty {
                        sectionLabel("Favorites")
                        favoritesRow(favorites, payload: payload)
                            .padding(.bottom, 8)
                    }

                    sectionLabel("All Projects")
                    ForEach(projects) { project in
                        ProjectCard(
                            project: project,
                            boards: payload.boards(for: project),
                            members: payload.members(for: project),
                            counts: viewModel.counts,
                            loadCount: { boardId in Task { await viewModel.loadCounts(boardId, using: client) } },
                            onOpenBoard: { path.append(.board(id: $0.id, name: $0.name, projectName: project.name ?? "")) },
                            onOpenProject: { path.append(.project(id: project.id, name: project.name ?? "")) })
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 24)
        }
        .refreshable { await viewModel.load(using: client) }
        .scrollDismissesKeyboard(.immediately)
    }

    private func sectionLabel(_ text: LocalizedStringKey) -> some View {
        BoardlyFieldLabel(text).padding(.horizontal, 2)
    }

    private func favoritesRow(_ favorites: [Project], payload: ProjectsPayload) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 13) {
                ForEach(favorites) { project in
                    if let board = payload.boards(for: project).first {
                        Button {
                            path.append(.board(id: board.id, name: board.name, projectName: project.name ?? ""))
                        } label: {
                            FavoriteCard(project: project, board: board, counts: viewModel.counts[board.id])
                        }
                        .buttonStyle(.plain)
                        .onAppear { Task { await viewModel.loadCounts(board.id, using: client) } }
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 3)
        }
        // Bleed to the screen edges, past the content's side inset.
        .padding(.horizontal, -22)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.boardlyTextTertiary)
            TextField("Search a project or board…", text: $query)
                .font(.boardlyBody)
                .foregroundStyle(Color.boardlyInk)
                .autocorrectionDisabled()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.boardlyNeutralFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "folder")
                .font(.system(size: 32))
                .foregroundStyle(Color.boardlyTextTertiary)
            Text(query.isEmpty ? "No projects" : "No results")
                .font(.boardlyHeadline)
                .foregroundStyle(Color.boardlyInk)
            Text(query.isEmpty ? "No projects on this server." : "Try another term.")
                .font(.boardlyBody)
                .foregroundStyle(Color.boardlyTextSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
    }

    private func filteredProjects(_ payload: ProjectsPayload) -> [Project] {
        guard !query.isEmpty else { return payload.listable }
        let q = query.lowercased()
        return payload.listable.filter { project in
            (project.name ?? "").lowercased().contains(q)
                || payload.boards(for: project).contains { $0.name.lowercased().contains(q) }
        }
    }
}

// MARK: - Favorite card (horizontal)

/// PLANKA favorites are projects, while the design's card shows a board: the card
/// presents (and opens) the project's first board.
private struct FavoriteCard: View {
    let project: Project
    let board: Board
    let counts: BoardCounts?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(projectColor(project.id))
                .frame(height: 7)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.boardlyWarning)
                        .accessibilityHidden(true)
                    Text(verbatim: project.name ?? "")
                        .font(.sans(11, .semibold, relativeTo: .caption))
                        .foregroundStyle(Color.boardlyTextTertiary)
                        .lineLimit(1)
                }
                .padding(.bottom, 9)
                Text(verbatim: board.name)
                    .font(.sans(16, .bold))
                    .tracking(-0.16)
                    .foregroundStyle(Color.boardlyInk)
                    .lineLimit(1)
                    .padding(.bottom, 10)
                Text(verbatim: counts?.summary ?? "…")
                    .font(.sans(12, .semibold, relativeTo: .caption))
                    .foregroundStyle(Color.boardlyTextSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.top, 13)
            .padding(.bottom, 15)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 158)
        .boardlySurfaceCard(cornerRadius: 15)
    }
}

// MARK: - Project card (colored header + member avatars + board rows)

private struct ProjectCard: View {
    let project: Project
    let boards: [Board]
    let members: [User]
    let counts: [String: BoardCounts]
    let loadCount: (String) -> Void
    let onOpenBoard: (Board) -> Void
    let onOpenProject: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onOpenProject) {
                HStack(spacing: 10) {
                    Text(verbatim: project.name ?? "")
                        .font(.sans(17, .bold))
                        .tracking(-0.17)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    AvatarStack(members: members, borderColor: projectColor(project.id))
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 62)
                .background(projectColor(project.id))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(spacing: 0) {
                if boards.isEmpty {
                    Text("No boards yet")
                        .font(.sans(14))
                        .foregroundStyle(Color.boardlyTextTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                }
                ForEach(Array(boards.enumerated()), id: \.element.id) { index, board in
                    if index > 0 { BoardlyRowDivider() }
                    Button { onOpenBoard(board) } label: {
                        BoardRow(
                            board: board,
                            cardCount: counts[board.id]?.cards,
                            // Same board as the favorite card above.
                            isFavorite: project.isFavorite == true && index == 0)
                    }
                    .buttonStyle(.plain)
                    .onAppear { loadCount(board.id) }
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
        }
        .boardlySurfaceCard(cornerRadius: 16)
    }
}

private struct BoardRow: View {
    let board: Board
    let cardCount: Int?
    let isFavorite: Bool

    private var meta: String {
        var parts: [String] = []
        if let cardCount { parts.append(String(localized: "\(cardCount) cards")) }
        if let updated = board.updatedAt {
            parts.append(String(localized: "updated \(updated.formatted(.relative(presentation: .named)))"))
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(boardColor(board.id))
                .frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: board.name)
                    .font(.sans(15.5, .semibold))
                    .foregroundStyle(Color.boardlyInk)
                    .lineLimit(1)
                if !meta.isEmpty {
                    Text(verbatim: meta)
                        .font(.sans(12, relativeTo: .caption))
                        .foregroundStyle(Color.boardlyMuted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if isFavorite {
                Image(systemName: "star.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.boardlyWarning)
                    .accessibilityLabel(Text("Favorite"))
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.boardlyTextTertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

/// Up to three avatars; beyond that, two avatars and a "+N" bubble.
private struct AvatarStack: View {
    let members: [User]
    let borderColor: Color

    var body: some View {
        let shown = members.prefix(members.count > 3 ? 2 : 3)
        HStack(spacing: -9) {
            ForEach(shown) { user in
                AvatarView(name: user.name, photo: user.avatarURL, size: 28, borderColor: borderColor)
            }
            if members.count > shown.count {
                Text(verbatim: "+\(members.count - shown.count)")
                    .font(.sans(11, .bold, relativeTo: .caption))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Color.labelBlue, in: Circle())
                    .overlay(Circle().stroke(borderColor, lineWidth: 1.5))
            }
        }
    }
}
