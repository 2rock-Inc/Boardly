import BoardlyKit
import SwiftUI

/// The board's "List" layout: one collapsible section per list, its cards grouped in
/// a single surface and split by hairlines.
struct BoardListModeView: View {
    let payload: BoardPayload
    /// Nil for a board viewer, who may not delete lists.
    var onDeleteList: ((PlankaList) -> Void)?
    let cards: (PlankaList) -> [Card]
    let onCardTap: (Card) -> Void
    /// Nil for a board viewer, who gets no card menu.
    var onMenuAction: ((Card, CardMenuAction) -> Void)?

    @AppStorage(TimerVisibility.storageKey) private var showsTimer = TimerVisibility.defaultValue
    @State private var collapsed: Set<String> = []

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(payload.sortedLists()) { list in
                    section(list, cards: cards(list))
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        }
    }

    private func section(_ list: PlankaList, cards: [Card]) -> some View {
        let isCollapsed = collapsed.contains(list.id)
        return VStack(alignment: .leading, spacing: 9) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if isCollapsed { collapsed.remove(list.id) } else { collapsed.insert(list.id) }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.boardlyTextTertiary)
                        .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                    ListMarker(list: list, size: 8)
                    Text(verbatim: list.name ?? String(localized: "Untitled"))
                        .font(.sans(13.5, .bold, relativeTo: .headline))
                        .textCase(.uppercase)
                        .foregroundStyle(Color.boardlyTextSecondary)
                        .lineLimit(1)
                    Text(verbatim: "\(cards.count)")
                        .font(.sans(12, .bold, relativeTo: .caption))
                        .foregroundStyle(Color.boardlyTextTertiary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 4)
                .contentShape(Rectangle().inset(by: -9))
            }
            .buttonStyle(.plain)
            .listContextMenu(onDelete: onDeleteList.map { delete in { delete(list) } })

            if !isCollapsed, !cards.isEmpty {
                VStack(spacing: 0) {
                    ForEach(cards) { card in
                        Button { onCardTap(card) } label: { row(card) }
                            .buttonStyle(.plain)
                            .cardContextMenu(card: card, payload: payload, perform: onMenuAction)
                        if card.id != cards.last?.id {
                            Rectangle().fill(Color.boardlySeparator).frame(height: 1)
                        }
                    }
                }
                .boardlySurfaceCard()
            }
        }
    }

    private func row(_ card: Card) -> some View {
        let labels = payload.labels(for: card)
        let members = payload.members(for: card)
        let tasks = payload.taskLists(for: card).flatMap { payload.tasks(for: $0) }
        return HStack(spacing: 11) {
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: card.name)
                    .font(.sans(14.5, .semibold))
                    .foregroundStyle(Color.boardlyInk)
                    .multilineTextAlignment(.leading)
                if !labels.isEmpty {
                    WrappingHStack {
                        ForEach(labels) { label in
                            LabelPill(label: label, size: 10, horizontalPadding: 7, verticalPadding: 1.5, cornerRadius: 5)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !tasks.isEmpty {
                Text(verbatim: "\(tasks.filter(\.isCompleted).count)/\(tasks.count)")
                    .font(.sans(11.5, .semibold, relativeTo: .caption))
                    .foregroundStyle(Color.boardlyTextSecondary)
            }
            if let stopwatch = card.visibleStopwatch(showsTimer: showsTimer) {
                StopwatchPill(stopwatch: stopwatch, showsIcon: false)
            }
            if let due = card.dueDate {
                DueDateText(due: due, isCompleted: card.isDueCompleted == true)
                    .font(.sans(11.5, .bold, relativeTo: .caption))
            }
            if !members.isEmpty { MemberStack(members: members) }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        // Opaque on its own: the long press lifts the row out of the shared surface.
        .background(Color.boardlySurface)
        .contentShape(Rectangle())
    }
}
