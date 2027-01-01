import BoardlyKit
import SwiftUI
import UIKit

enum BoardViewMode: String, CaseIterable {
    case kanban, list, grid

    var localizedName: LocalizedStringResource {
        switch self {
        case .kanban: "Kanban"
        case .list: "List"
        case .grid: "Grid"
        }
    }
}

/// Thin wrapper that binds a board to its *shared*, ref-counted session. Opening
/// the same board from Projects and Search must not spin up two socket subscriptions
/// — both acquire the one `BoardViewModel` held by `BoardSessionStore` (realtime
/// starts on the first consumer, tears down on the last).
struct BoardView: View {
    let client: PlankaClient
    let boardId: String
    let boardName: String
    let projectName: String?
    /// When set (e.g. arriving from search), the board opens this card once loaded.
    let focusCardId: String?

    @Environment(BoardSessionStore.self) private var sessions
    @State private var lease: BoardSessionLease?

    init(
        client: PlankaClient,
        boardId: String,
        boardName: String,
        projectName: String? = nil,
        focusCardId: String? = nil)
    {
        self.client = client
        self.boardId = boardId
        self.boardName = boardName
        self.projectName = projectName
        self.focusCardId = focusCardId
    }

    var body: some View {
        Group {
            if let lease {
                BoardScreen(
                    viewModel: lease.viewModel,
                    boardName: boardName,
                    projectName: projectName,
                    focusCardId: focusCardId)
            } else {
                ZStack {
                    Color.boardlyBackground.ignoresSafeArea()
                    ProgressView().tint(.accentColor)
                }
                .toolbar(.hidden, for: .navigationBar)
            }
        }
        // Acquire once, on first appearance. The lease is held in @State and only
        // released when this view is destroyed (popped) — NOT on the transient
        // onDisappear a tab switch or a pushed card detail triggers. That keeps the
        // shared session (and its socket) alive across tab round-trips.
        .onAppear {
            if lease == nil {
                lease = BoardSessionLease(boardId: boardId, client: client, store: sessions)
            }
        }
    }
}

/// Holds a board session for as long as a `BoardView` is alive: `init` acquires,
/// `deinit` releases. Because it lives in the view's `@State`, `deinit` runs only
/// when the view is truly torn down (popped off the stack), so a tab switch — which
/// merely fires `onDisappear` — never releases the session.
@MainActor
private final class BoardSessionLease {
    let viewModel: BoardViewModel
    private let boardId: String
    private let store: BoardSessionStore

    init(boardId: String, client: PlankaClient, store: BoardSessionStore) {
        self.boardId = boardId
        self.store = store
        viewModel = store.acquire(boardId: boardId, client: client)
    }

    deinit {
        // deinit is nonisolated — hop back to the main actor to release.
        let store = store
        let boardId = boardId
        Task { @MainActor in store.release(boardId: boardId) }
    }
}

// MARK: - Board screen

private struct BoardScreen: View {
    let viewModel: BoardViewModel
    let boardName: String
    let projectName: String?
    /// When set (e.g. arriving from search), the board opens this card once loaded.
    let focusCardId: String?

    @AppStorage(TimerVisibility.storageKey) private var showsTimer = TimerVisibility.defaultValue
    @State private var selectedCardId: SelectedCard?
    @State private var didFocusCard = false
    @State private var cardMenu = CardMenuModel()
    @State private var mode: BoardViewMode = .kanban
    @State private var showAddCard = false
    @State private var showAddList = false
    @State private var newListName = ""
    @State private var createdListId: String?
    @State private var showCustomFieldsSheet = false
    @State private var showFilters = false
    @State private var filter = BoardFilter()
    @State private var showRename = false
    @State private var renameText = ""
    @State private var showDeleteConfirm = false
    @State private var showMembers = false
    @State private var exportFile: ExportFile?
    @State private var listDeletion: ListDeletion?
    @Environment(\.dismiss) private var dismiss

    /// Live board name — reflects a rename, falling back to the nav-time name.
    private var currentBoardName: String { viewModel.payload?.board.name ?? boardName }

    /// Nil for a viewer, whom the server won't let delete a list.
    private var deleteListHandler: ((PlankaList) -> Void)? {
        guard viewModel.permissions.canEdit, let payload = viewModel.payload else { return nil }
        return { listDeletion = ListDeletion(list: $0, payload: payload) }
    }

    /// Cards of a list after applying the active filter (members / labels / due).
    private func visibleCards(in list: PlankaList, payload: BoardPayload) -> [Card] {
        payload.cards(for: list).filter { filter.matches($0, in: payload) }
    }

    /// Nil for a viewer: every entry of the card menu changes the card.
    private var cardMenuHandler: ((Card, CardMenuAction) -> Void)? {
        guard viewModel.permissions.canEdit else { return nil }
        return { card, action in cardMenu.perform(action, on: card, in: viewModel) }
    }

    private let grid = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            // The kanban canvas is a touch darker than the paper so columns recede.
            (mode == .kanban ? Color.boardlyBoardCanvas : Color.boardlyBackground).ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    header
                    viewSelector
                }
                .background(Color.boardlyHeaderSurface.ignoresSafeArea(edges: .top))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.boardlySeparator).frame(height: 1)
                }
                boardContent
                    .cardMenuAlerts(cardMenu, boardVM: viewModel)
            }

            // A viewer can't create cards — PLANKA refuses the POST outright. And a
            // card needs a list: an empty board offers to add one instead.
            if viewModel.payload?.sortedLists().isEmpty == false, viewModel.permissions.canEdit {
                fab
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            if viewModel.payload == nil { await viewModel.load() }
            // The view may have been dismissed while the load was in flight; don't
            // resurrect realtime (or open a card) on a board the user already left.
            guard !Task.isCancelled else { return }
            // Deep-open the focused card at most once, and only if it still exists
            // on this board (it may have been deleted/moved since indexing).
            if let focusCardId, !didFocusCard,
               viewModel.payload?.cards.contains(where: { $0.id == focusCardId }) == true
            {
                didFocusCard = true
                selectedCardId = SelectedCard(id: focusCardId)
            }
            // Realtime is owned by the shared session (started on first acquire);
            // this screen only consumes it. Release happens via the view's lease
            // (see BoardView), not here — a tab switch must not tear it down.
        }
        .refreshable { await viewModel.load() }
        .navigationDestination(item: $selectedCardId) { selected in
            CardDetailView(cardId: selected.id, boardVM: viewModel)
        }
        .sheet(isPresented: $showFilters) {
            if let payload = viewModel.payload {
                BoardFiltersSheet(payload: payload, filter: $filter)
            }
        }
        .sheet(isPresented: $showCustomFieldsSheet) {
            BoardCustomFieldsSheet(boardVM: viewModel)
        }
        .sheet(isPresented: $showMembers) {
            BoardMembersSheet(boardVM: viewModel)
        }
        .sheet(isPresented: $showAddCard) {
            if let payload = viewModel.payload {
                NewCardSheet(lists: payload.sortedLists()) { list, title in
                    Task { await viewModel.createCard(in: list, name: title) }
                }
            }
        }
        .alert("New List", isPresented: $showAddList) {
            TextField("List name", text: $newListName)
            Button("Create") { createList() }
            Button("Cancel", role: .cancel) { newListName = "" }
        }
        .alert("Rename board", isPresented: $showRename) {
            TextField("Board name", text: $renameText)
            Button("Save") { Task { await viewModel.renameBoard(to: renameText) } }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Delete board?", isPresented: $showDeleteConfirm) {
            Button("Delete", role: .destructive) { Task { await viewModel.deleteBoard() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes the board and all its cards.")
        }
        .alert("Error", isPresented: Binding(
            get: { viewModel.error != nil },
            set: { if !$0 { viewModel.error = nil } }))
        {
            Button("OK") { viewModel.error = nil }
        } message: {
            Text(viewModel.error ?? "")
        }
        .sheet(item: $exportFile) { file in
            ShareSheet(items: [file.url])
        }
        .listDeletion($listDeletion, boardVM: viewModel)
        .onChange(of: viewModel.boardDeleted) { _, deleted in
            if deleted { dismiss() }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 0) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.boardlyInk)
            }
            .boardlyTapTarget("Back")
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: currentBoardName)
                    .font(.sans(17, .bold, relativeTo: .headline))
                    .tracking(-0.25)
                    .foregroundStyle(Color.boardlyInk)
                    .lineLimit(1)
                if let projectName {
                    Text(verbatim: projectName)
                        .font(.sans(11.5, relativeTo: .caption))
                        .foregroundStyle(Color.boardlyTextSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Button { showFilters = true } label: {
                Image(systemName: filter.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                    .foregroundStyle(filter.isActive ? Color.accentColor : Color.boardlyInk)
            }
            .boardlyTapTarget("Filter and sort")
            Menu {
                // Adding lists, renaming, custom fields and deletion are board administration:
                // offered only to someone the server will actually let through.
                if viewModel.permissions.canEdit {
                    Button { showAddList = true } label: {
                        Label("Add a list", systemImage: "plus.rectangle.on.rectangle")
                    }
                    Button {
                        renameText = currentBoardName
                        showRename = true
                    } label: {
                        Label("Rename board", systemImage: "pencil")
                    }
                }
                Button { showMembers = true } label: {
                    Label("Board members", systemImage: "person.2")
                }
                if viewModel.permissions.canEdit {
                    Button { showCustomFieldsSheet = true } label: {
                        Label("Custom Fields", systemImage: "square.grid.2x2")
                    }
                }
                // Export reads what's already on screen — no server write, so a
                // viewer keeps it.
                Button {
                    exportFile = ExportFile(csv: viewModel.exportCSV(), name: currentBoardName)
                } label: {
                    Label("Export CSV", systemImage: "square.and.arrow.up")
                }
                if viewModel.permissions.canEdit {
                    Divider()
                    Button(role: .destructive) { showDeleteConfirm = true } label: {
                        Label("Delete board", systemImage: "trash")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(Color.boardlyInk)
            }
            .boardlyTapTarget("Board menu")
        }
        .font(.system(size: 17, weight: .semibold))
        // The 44pt targets carry their own inset; this lands the glyphs on the 16pt margin.
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
    }

    private var viewSelector: some View {
        HStack(spacing: 2) {
            ForEach(BoardViewMode.allCases, id: \.self) { item in
                let active = mode == item
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { mode = item }
                } label: {
                    Text(item.localizedName)
                        .font(.sans(13, active ? .bold : .semibold, relativeTo: .subheadline))
                        .foregroundStyle(active ? Color.boardlyInk : Color.boardlyTextTertiary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background {
                            if active {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.boardlySegmentActive)
                                    .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
                            }
                        }
                        .contentShape(Rectangle().inset(by: -7))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color.boardlySegmentTrack, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.bottom, 11)
    }

    // MARK: - Content

    @ViewBuilder
    private var boardContent: some View {
        if let payload = viewModel.payload {
            if payload.sortedLists().isEmpty {
                ContentUnavailableView {
                    Label("No lists", systemImage: "rectangle.split.3x1")
                } actions: {
                    if viewModel.permissions.canEdit {
                        Button("Add a list") { showAddList = true }
                            .buttonStyle(.borderedProminent)
                            .foregroundStyle(Color.boardlyOnAccent)
                    }
                }
            } else {
                switch mode {
                case .kanban: kanbanMode(payload)
                case .list:
                    BoardListModeView(
                        payload: payload,
                        onDeleteList: deleteListHandler,
                        cards: { visibleCards(in: $0, payload: payload) },
                        onCardTap: { selectedCardId = SelectedCard(id: $0.id) },
                        onMenuAction: cardMenuHandler)
                case .grid: grilleMode(payload)
                }
            }
        } else if let error = viewModel.error {
            ContentUnavailableView(error, systemImage: "exclamationmark.triangle")
        } else {
            ProgressView().tint(.accentColor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Kanban

    private func kanbanMode(_ payload: BoardPayload) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(payload.sortedLists()) { list in
                        ListColumnView(
                            list: list,
                            cards: visibleCards(in: list, payload: payload),
                            payload: payload,
                            onCardTap: { selectedCardId = SelectedCard(id: $0.id) },
                            onMenuAction: cardMenuHandler,
                            onCreateCard: { name in
                                Task { await viewModel.createCard(in: list, name: name) }
                            },
                            canAddCards: viewModel.permissions.canEdit,
                            onDelete: deleteListHandler.map { delete in { delete(list) } },
                            loadImage: { await viewModel.loadImage(url: $0) })
                            .frame(width: 280)
                    }
                    if viewModel.permissions.canEdit { addListColumn }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                // Stretch the columns to the full viewport height so each column's card
                // list scrolls to the bottom edge (under the tab bar), like list / grid.
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // A new list lands past the right edge: bring it into view. `initial`
            // covers a list created from the grid, which switches to the kanban.
            .onChange(of: createdListId, initial: true) { _, id in
                guard let id else { return }
                withAnimation { proxy.scrollTo(id, anchor: .trailing) }
                createdListId = nil
            }
        }
    }

    /// Trailing column, level with the list names.
    private var addListColumn: some View {
        Button { showAddList = true } label: {
            Label("Add a list", systemImage: "plus")
                .font(.sans(15, .bold, relativeTo: .headline))
                .foregroundStyle(Color.boardlyTextSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
                .contentShape(Rectangle().inset(by: -12))
        }
        .buttonStyle(.plain)
        .frame(width: 280)
    }

    private func createList() {
        Task {
            // On failure the typed name stays, ready for another try.
            guard let list = await viewModel.createList(name: newListName) else { return }
            newListName = ""
            createdListId = list.id
            // The grid only shows cards, so an empty list would be invisible there.
            if mode == .grid { mode = .kanban }
        }
    }

    // MARK: Grille

    private func grilleMode(_ payload: BoardPayload) -> some View {
        ScrollView {
            LazyVGrid(columns: grid, spacing: 12) {
                ForEach(payload.sortedLists()) { list in
                    ForEach(visibleCards(in: list, payload: payload)) { card in
                        Button { selectedCardId = SelectedCard(id: card.id) } label: {
                            CardGridTile(
                                card: card,
                                listName: list.name ?? String(localized: "Untitled"),
                                tasks: payload.taskLists(for: card).flatMap { payload.tasks(for: $0) },
                                labels: payload.labels(for: card),
                                members: payload.members(for: card),
                                showsTimer: showsTimer,
                                coverURL: payload.coverURL(for: card),
                                loadImage: { await viewModel.loadImage(url: $0) })
                        }
                        .buttonStyle(.plain)
                        .cardContextMenu(card: card, payload: payload, cornerRadius: 13, perform: cardMenuHandler)
                    }
                }
            }
            .padding(16)
        }
    }

    // MARK: - FAB

    private var fab: some View {
        Button {
            showAddCard = true
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(Color.boardlyOnAccent)
                .frame(width: 56, height: 56)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: Color.accentColor.opacity(0.4), radius: 12, y: 8)
        }
        .accessibilityLabel("Add card")
        .padding(.trailing, 20)
        .padding(.bottom, 20)
    }
}

private struct SelectedCard: Identifiable, Hashable {
    let id: String
}

/// A CSV export written to a temp file, ready to share.
private struct ExportFile: Identifiable {
    let id = UUID()
    let url: URL

    init(csv: String, name: String) {
        let safe = name.isEmpty ? "board" : name.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe).csv")
        try? Data(csv.utf8).write(to: url)
        self.url = url
    }
}

/// Thin wrapper around `UIActivityViewController` for the system share sheet.
private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context _: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_: UIActivityViewController, context _: Context) {}
}
