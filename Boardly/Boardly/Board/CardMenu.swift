import BoardlyKit
import SwiftUI

enum CardMenuAction {
    case rename
    case move(PlankaList)
    case duplicate
    case pin
    case archive
    case delete
}

/// The card's actions, shared by the "…" button of the card detail and the long press
/// on a card in the board.
struct CardMenuItems: View {
    let card: Card
    let payload: BoardPayload
    let perform: (CardMenuAction) -> Void

    var body: some View {
        Button { perform(.rename) } label: {
            SwiftUI.Label("Edit title", systemImage: "pencil")
        }
        Menu {
            ForEach(payload.sortedLists().filter { $0.id != card.listId }) { list in
                Button { perform(.move(list)) } label: {
                    Text(verbatim: list.name ?? String(localized: "Untitled"))
                }
            }
        } label: {
            SwiftUI.Label("Move to", systemImage: "arrow.right")
        }
        Button { perform(.duplicate) } label: {
            SwiftUI.Label("Duplicate", systemImage: "plus.square.on.square")
        }
        Button { perform(.pin) } label: {
            SwiftUI.Label("Pin to Top", systemImage: "pin")
        }
        .disabled(payload.isFirst(card))
        if payload.archiveList != nil {
            Button { perform(.archive) } label: {
                SwiftUI.Label("Archive", systemImage: "archivebox")
            }
        }
        Divider()
        Button(role: .destructive) { perform(.delete) } label: {
            SwiftUI.Label("Delete Card", systemImage: "trash")
        }
    }
}

/// Runs the card menu from the board, where the card isn't open: renaming, archiving
/// and deleting first go through an alert (see `cardMenuAlerts`).
@Observable
@MainActor
final class CardMenuModel {
    var draftName = ""
    var renaming: Card?
    var archiving: Card?
    var deleting: Card?

    func perform(_ action: CardMenuAction, on card: Card, in boardVM: BoardViewModel) {
        switch action {
        case .rename:
            draftName = card.name
            renaming = card
        case let .move(list): Task { await boardVM.moveCard(card, to: list) }
        case .duplicate: Task { _ = await boardVM.duplicateCard(card) }
        case .pin: Task { _ = await boardVM.pinCard(card) }
        case .archive: archiving = card
        case .delete: deleting = card
        }
    }
}

private struct CardMenuAlerts: ViewModifier {
    @Bindable var menu: CardMenuModel
    let boardVM: BoardViewModel

    func body(content: Content) -> some View {
        content
            .alert("Edit title", isPresented: isPresented(\.renaming), presenting: menu.renaming) { card in
                TextField("Card title", text: $menu.draftName)
                Button("Save") {
                    let name = menu.draftName
                    Task { await boardVM.renameCard(card, to: name) }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Archive card?", isPresented: isPresented(\.archiving), presenting: menu.archiving) { card in
                Button("Archive") { Task { _ = await boardVM.archiveCard(card) } }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("The card leaves the board. You can restore it from the board’s archive in PLANKA’s web app.")
            }
            .alert("Delete card?", isPresented: isPresented(\.deleting), presenting: menu.deleting) { card in
                Button("Delete", role: .destructive) { Task { await boardVM.deleteCard(card) } }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This permanently deletes the card and its content.")
            }
    }

    private func isPresented(_ card: ReferenceWritableKeyPath<CardMenuModel, Card?>) -> Binding<Bool> {
        Binding(
            get: { menu[keyPath: card] != nil },
            set: { if !$0 { menu[keyPath: card] = nil } })
    }
}

extension View {
    /// Opens the card menu on a long press. Without `perform` (a board viewer, who may
    /// not change cards) the long press does nothing.
    @ViewBuilder
    func cardContextMenu(
        card: Card,
        payload: BoardPayload,
        cornerRadius: CGFloat = 14,
        perform: ((Card, CardMenuAction) -> Void)?) -> some View
    {
        if let perform {
            contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .contextMenu {
                    CardMenuItems(card: card, payload: payload) { perform(card, $0) }
                }
        } else {
            self
        }
    }

    func cardMenuAlerts(_ menu: CardMenuModel, boardVM: BoardViewModel) -> some View {
        modifier(CardMenuAlerts(menu: menu, boardVM: boardVM))
    }
}
