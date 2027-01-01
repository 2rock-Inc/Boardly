import BoardlyKit
import SwiftUI

/// Compact card for the board's "Grid" layout: labels shrink to color bars and a
/// single key figure sits at the bottom.
struct CardGridTile: View {
    let card: Card
    let listName: String
    let tasks: [PlankaTask]
    let labels: [BoardlyKit.Label]
    let members: [User]
    var showsTimer = TimerVisibility.defaultValue
    var coverURL: URL?
    var loadImage: ((URL) async -> Data?)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let coverURL, let loadImage {
                CardCoverThumbnail(url: coverURL, height: 60, load: loadImage)
            }
            VStack(alignment: .leading, spacing: 0) {
                if !labels.isEmpty {
                    WrappingHStack(spacing: 4) {
                        ForEach(labels) { label in
                            Capsule()
                                .fill(Color(plankaLabel: label.color))
                                .frame(width: 20, height: 4)
                                .accessibilityLabel(Text(verbatim: label.name ?? ""))
                        }
                    }
                    .padding(.bottom, 7)
                }
                Text(verbatim: card.name)
                    .font(.sans(13, .semibold))
                    .foregroundStyle(Color.boardlyInk)
                    .multilineTextAlignment(.leading)
                    .padding(.bottom, 9)
                HStack(spacing: 7) {
                    figure
                    Spacer(minLength: 0)
                    if !members.isEmpty { MemberStack(members: members, size: 21) }
                }
                .font(.sans(10.5, .bold, relativeTo: .caption2))
            }
            .padding(.horizontal, 11)
            .padding(.top, 11)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .boardlySurfaceCard(cornerRadius: 13)
        .contentShape(Rectangle())
    }

    private var stopwatch: Stopwatch? { card.visibleStopwatch(showsTimer: showsTimer) }

    /// The most useful figure the card has: timer, due date, tasks, else its list.
    @ViewBuilder
    private var figure: some View {
        if let stopwatch {
            StopwatchPill(stopwatch: stopwatch, showsIcon: false)
        }
        if let due = card.dueDate {
            DueDateText(due: due, isCompleted: card.isDueCompleted == true)
        }
        if !tasks.isEmpty {
            Text(verbatim: "\(tasks.filter(\.isCompleted).count)/\(tasks.count)")
                .foregroundStyle(Color.boardlyTextSecondary)
        }
        if stopwatch == nil, card.dueDate == nil, tasks.isEmpty {
            Text(verbatim: listName)
                .foregroundStyle(Color.boardlyTextSecondary)
                .lineLimit(1)
        }
    }
}
