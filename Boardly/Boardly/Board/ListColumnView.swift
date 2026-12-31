import BoardlyKit
import SwiftUI

struct ListColumnView: View {
    let list: PlankaList
    let cards: [Card]
    let payload: BoardPayload
    let onCardTap: (Card) -> Void
    let onCreateCard: (String) -> Void
    /// False for a board viewer: the add-card affordance disappears rather than
    /// producing an `E_FORBIDDEN` on submit.
    var canAddCards = true
    var loadImage: ((URL) async -> Data?)?

    @AppStorage(TimerVisibility.storageKey) private var showsTimer = TimerVisibility.defaultValue
    @State private var newCardName = ""
    @State private var isAddingCard = false
    @FocusState private var addFieldFocused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 11) {
                header(proxy)

                // Cards + add-card — fills the column so its content scrolls all the way
                // to the bottom edge (under the tab bar), matching the list / grid modes.
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 10) {
                        ForEach(cards) { card in
                            Button { onCardTap(card) } label: {
                                CardRowView(
                                    card: card,
                                    tasks: payload.taskLists(for: card).flatMap { payload.tasks(for: $0) },
                                    labels: payload.labels(for: card),
                                    members: payload.members(for: card),
                                    attachmentCount: payload.attachments(for: card).count,
                                    showsTimer: showsTimer,
                                    coverURL: payload.coverURL(for: card),
                                    loadImage: loadImage)
                            }
                            .buttonStyle(.plain)
                        }

                        if isAddingCard, canAddCards { composer(proxy) }
                        if canAddCards { addCardButton }
                    }
                    // Room for the card shadow, which the scroll view would clip.
                    .padding(.horizontal, 2)
                    .padding(.top, 1)
                    .padding(.bottom, 8)
                }
                .padding(.horizontal, -2)
            }
        }
    }

    /// List marker, name and count, sitting directly on the canvas.
    private func header(_ proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 8) {
            ListMarker(list: list)
            Text(verbatim: list.name ?? String(localized: "Untitled"))
                .font(.sans(15, .bold, relativeTo: .headline))
                .foregroundStyle(Color.boardlyInk)
                .lineLimit(1)
            Text(verbatim: "\(cards.count)")
                .font(.sans(12, .bold, relativeTo: .caption))
                .foregroundStyle(Color.boardlyTextSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 1)
                .background(Color.boardlyNeutralFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Spacer(minLength: 0)
            if canAddCards {
                Button {
                    startAdding()
                    // Already open but scrolled away: bring it back into view.
                    withAnimation { proxy.scrollTo(Self.composerID, anchor: .center) }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.boardlyTextTertiary)
                }
                .boardlyTapTarget("Add a card")
                // Keep the 44pt target without letting it stretch the header.
                .padding(.vertical, -11)
                .padding(.trailing, -14)
            }
        }
        .padding(.horizontal, 4)
    }

    private func composer(_ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .trailing, spacing: 10) {
            TextField("Card title", text: $newCardName)
                .font(.sans(14.5, .semibold))
                .foregroundStyle(Color.boardlyInk)
                .focused($addFieldFocused)
                .onSubmit { submitNewCard() }
            Rectangle().fill(Color.boardlySeparator).frame(height: 1)
            Button { submitNewCard() } label: {
                Text("Add")
                    .font(.sans(13, .heavy))
                    .foregroundStyle(Color.boardlyOnAccent)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 7)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.top, 13)
        .padding(.bottom, 12)
        .background(Color.boardlySurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.accentColor, lineWidth: 1.5))
        .id(Self.composerID)
        .onAppear {
            addFieldFocused = true
            withAnimation { proxy.scrollTo(Self.composerID, anchor: .center) }
        }
    }

    private var addCardButton: some View {
        Button { startAdding() } label: {
            Label("Add a card", systemImage: "plus")
                .font(.sans(13.5, .semibold))
                .foregroundStyle(Color.boardlyTextSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private static let composerID = "composer"

    private func startAdding() {
        isAddingCard = true
        addFieldFocused = true
    }

    private func submitNewCard() {
        let name = newCardName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { onCreateCard(name) }
        newCardName = ""
        isAddingCard = false
    }
}
