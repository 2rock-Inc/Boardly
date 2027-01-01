import BoardlyKit
import SwiftUI

/// A list the user asked to delete. `isEmpty` is read once, so that a card arriving
/// while the question is on screen doesn't swap it for the other one.
struct ListDeletion: Identifiable {
    let list: PlankaList
    let isEmpty: Bool

    var id: String { list.id }

    init(list: PlankaList, payload: BoardPayload) {
        self.list = list
        isEmpty = payload.cards(for: list).isEmpty
    }
}

/// Choose where a list's cards go, then delete the list.
private struct DeleteListSheet: View {
    let list: PlankaList
    let boardVM: BoardViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var destination: ListCardsDestination?
    @State private var isDeleting = false
    @State private var errorMessage: String?

    private var cardCount: Int { boardVM.payload?.cards(for: list).count ?? 0 }
    private var otherLists: [PlankaList] { boardVM.payload?.sortedLists().filter { $0.id != list.id } ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: "Delete list",
                doneLabel: "Delete",
                isDoneDisabled: destination == nil,
                onCancel: { dismiss() },
                onDone: delete)
                .disabled(isDeleting)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 8) {
                        ListMarker(list: list)
                        Text(verbatim: list.name ?? String(localized: "Untitled"))
                            .font(.sans(17, .bold, relativeTo: .headline))
                            .foregroundStyle(Color.boardlyInk)
                        Text("\(cardCount) cards")
                            .font(.boardlyBody)
                            .foregroundStyle(Color.boardlyTextSecondary)
                    }

                    if isDeleting {
                        ProgressView().tint(.accentColor).frame(maxWidth: .infinity)
                    } else if let errorMessage {
                        Text(verbatim: errorMessage)
                            .font(.boardlyBody)
                            .foregroundStyle(Color.boardlyDestructive)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        BoardlyFieldLabel("Move the cards to")
                        VStack(spacing: 0) {
                            ForEach(otherLists) { other in
                                row(.list(id: other.id)) {
                                    ListMarker(list: other)
                                    Text(verbatim: other.name ?? String(localized: "Untitled"))
                                        .foregroundStyle(Color.boardlyInk)
                                }
                                Divider()
                            }
                            row(.trash) {
                                Image(systemName: "trash").foregroundStyle(Color.boardlyDestructive)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Trash").foregroundStyle(Color.boardlyDestructive)
                                    Text("They leave the board and stay in its trash, in PLANKA’s web app.")
                                        .font(.sans(12, relativeTo: .caption))
                                        .foregroundStyle(Color.boardlyTextSecondary)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .boardlySurfaceCard()
                    }
                    .disabled(isDeleting)
                }
                .padding(20)
            }
        }
        .background(Color.boardlyBackground)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(26)
        .interactiveDismissDisabled(isDeleting)
    }

    private func row(_ value: ListCardsDestination, @ViewBuilder label: () -> some View) -> some View {
        Button { destination = value } label: {
            HStack(spacing: 10) {
                label()
                Spacer(minLength: 0)
                SelectionToggle(isOn: destination == value)
            }
            .font(.boardlyBody)
            .multilineTextAlignment(.leading)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(destination == value ? .isSelected : [])
    }

    private func delete() {
        guard let destination, !isDeleting else { return }
        isDeleting = true
        errorMessage = nil
        Task {
            defer { isDeleting = false }
            do {
                try await boardVM.deleteList(list, cards: destination)
                dismiss()
            } catch {
                errorMessage = localizedErrorMessage(error)
            }
        }
    }
}

private struct ListDeletionModifier: ViewModifier {
    @Binding var deletion: ListDeletion?
    let boardVM: BoardViewModel

    func body(content: Content) -> some View {
        content
            .alert("Delete list?", isPresented: isConfirmingEmpty, presenting: deletion) { deletion in
                Button("Delete", role: .destructive) { deleteEmpty(deletion.list) }
                Button("Cancel", role: .cancel) {}
            } message: { deletion in
                Text("“\(deletion.list.name ?? String(localized: "Untitled"))” is empty. It will be permanently deleted.")
            }
            .sheet(item: withCards) { deletion in
                DeleteListSheet(list: deletion.list, boardVM: boardVM)
            }
    }

    private var isConfirmingEmpty: Binding<Bool> {
        Binding(
            get: { deletion?.isEmpty == true },
            set: { if !$0 { deletion = nil } })
    }

    private var withCards: Binding<ListDeletion?> {
        Binding(
            get: { deletion?.isEmpty == false ? deletion : nil },
            set: { deletion = $0 })
    }

    private func deleteEmpty(_ list: PlankaList) {
        Task {
            do {
                try await boardVM.deleteList(list, cards: nil)
            } catch {
                boardVM.error = localizedErrorMessage(error)
            }
        }
    }
}

extension View {
    /// Asks before deleting a list: a plain confirmation when it is empty, otherwise
    /// where its cards should go.
    func listDeletion(_ deletion: Binding<ListDeletion?>, boardVM: BoardViewModel) -> some View {
        modifier(ListDeletionModifier(deletion: deletion, boardVM: boardVM))
    }

    /// The menu a long press on a list's name opens. Without `onDelete` (a board viewer,
    /// who may not change lists) the long press does nothing.
    @ViewBuilder
    func listContextMenu(onDelete: (() -> Void)?) -> some View {
        if let onDelete {
            contextMenu {
                Button(role: .destructive, action: onDelete) {
                    SwiftUI.Label("Delete list", systemImage: "trash")
                }
            }
        } else {
            self
        }
    }
}
