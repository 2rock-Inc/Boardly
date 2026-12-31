import BoardlyKit
import SwiftUI

/// Where a card stands against its due date — drives the date's color on every
/// board layout, so kanban, list and grid never disagree.
enum DueStatus: Equatable {
    case completed, overdue, today, upcoming

    init(due: Date, isCompleted: Bool, now: Date = Date(), calendar: Calendar = .current) {
        if isCompleted {
            self = .completed
        } else if due < now {
            self = .overdue
        } else if calendar.isDate(due, inSameDayAs: now) {
            self = .today
        } else {
            self = .upcoming
        }
    }

    var color: Color {
        switch self {
        case .completed: .labelGreen
        case .overdue: .boardlyDestructive
        case .today: .labelRose
        case .upcoming: .boardlyWarning
        }
    }
}

/// A card's due date, colored by status. `Today` replaces the date on the day itself.
struct DueDateText: View {
    let due: Date
    let isCompleted: Bool

    var body: some View {
        let status = DueStatus(due: due, isCompleted: isCompleted)
        Group {
            if status == .today {
                Text("Today")
            } else {
                Text(due, format: .dateTime.month(.abbreviated).day())
            }
        }
        .foregroundStyle(status.color)
    }
}

/// Solid label pill with its name in white.
struct LabelPill: View {
    let label: BoardlyKit.Label
    var size: CGFloat = 10.5
    var horizontalPadding: CGFloat = 8
    var verticalPadding: CGFloat = 2
    var cornerRadius: CGFloat = 6

    var body: some View {
        Text(verbatim: label.name ?? "•")
            .font(.sans(size, .bold, relativeTo: .caption))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background(
                Color(plankaLabel: label.color),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// Elapsed time on the tinted accent pill.
struct StopwatchPill: View {
    let stopwatch: Stopwatch
    var showsIcon = true

    var body: some View {
        let seconds = stopwatch.elapsed()
        HStack(spacing: 4) {
            if showsIcon {
                Image(systemName: "clock").font(.system(size: 11, weight: .semibold))
            }
            Text(verbatim: "\(seconds / 3600):\(String(format: "%02d", (seconds % 3600) / 60))")
                .font(.sans(11.5, .bold, relativeTo: .caption))
        }
        .foregroundStyle(Color.accentColor)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Color.boardlyTealFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

/// Overlapping member avatars (three at most).
struct MemberStack: View {
    let members: [User]
    var size: CGFloat = 24

    var body: some View {
        HStack(spacing: -8) {
            ForEach(members.prefix(3)) { user in
                AvatarView(name: user.name, photo: user.avatarURL, size: size, bordered: members.count > 1)
            }
        }
    }
}

/// The rounded-square marker next to a list name. PLANKA lists may have no color;
/// those get a stable one from the palette so columns stay distinguishable.
struct ListMarker: View {
    let list: PlankaList
    var size: CGFloat = 9

    var body: some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(Color(plankaLabel: list.color ?? list.id))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Left-to-right layout that wraps onto new lines — a card can carry more labels
/// or figures than one line holds. Items are centered vertically within their line.
struct WrappingHStack: Layout {
    var spacing: CGFloat = 5
    /// Gap between lines; defaults to `spacing`.
    var lineSpacing: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        for (subview, frame) in zip(subviews, rows.frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (frames: [CGRect], width: CGFloat, height: CGFloat) {
        var frames: [CGRect] = []
        var rowStart = 0
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0

        func closeRow() {
            for index in rowStart ..< frames.count {
                frames[index].origin.y = y + (rowHeight - frames[index].height) / 2
            }
            rowStart = frames.count
        }

        for subview in subviews {
            let ideal = subview.sizeThatFits(.unspecified)
            // A single item wider than the card truncates instead of overflowing.
            let size = CGSize(width: min(ideal.width, width), height: ideal.height)
            // Half a point of slack: the parent may round the width it hands back.
            if x > 0, x + size.width > width + 0.5 {
                closeRow()
                x = 0
                y += rowHeight + (lineSpacing ?? spacing)
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        closeRow()
        return (frames, maxX, y + rowHeight)
    }
}
