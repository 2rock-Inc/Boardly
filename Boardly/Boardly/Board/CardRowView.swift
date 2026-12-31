import BoardlyKit
import SwiftUI

/// A card as it appears in a kanban column.
struct CardRowView: View {
    let card: Card
    let tasks: [PlankaTask]
    var labels: [BoardlyKit.Label] = []
    var members: [User] = []
    var attachmentCount = 0
    var showsTimer = TimerVisibility.defaultValue
    /// Cover image URL, resolved from the card's cover attachment (nil = no cover).
    var coverURL: URL?
    /// Image byte loader (goes through the board's cache); nil in previews.
    var loadImage: ((URL) async -> Data?)?

    private var completedTasks: Int { tasks.filter(\.isCompleted).count }
    private var commentsTotal: Int { card.commentsTotal ?? 0 }
    private var stopwatch: Stopwatch? { card.boardStopwatch(showsTimer: showsTimer) }
    private var hasMeta: Bool {
        !tasks.isEmpty || card.dueDate != nil || commentsTotal > 0 || attachmentCount > 0
            || stopwatch != nil || !members.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let coverURL, let loadImage {
                CardCoverThumbnail(url: coverURL, height: 84, load: loadImage)
            }

            VStack(alignment: .leading, spacing: 0) {
                if !labels.isEmpty {
                    WrappingHStack {
                        ForEach(labels) { LabelPill(label: $0) }
                    }
                    .padding(.bottom, 8)
                }

                Text(verbatim: card.name)
                    .font(.sans(14.5, .semibold))
                    .lineSpacing(2)
                    .foregroundStyle(Color.boardlyInk)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                if hasMeta { metaRow.padding(.top, 11) }
            }
            .padding(.horizontal, 13)
            .padding(.top, 11)
            .padding(.bottom, 13)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .boardlySurfaceCard()
    }

    /// Figures keep their full width and wrap onto a second line when a card carries
    /// them all; an `HStack` would truncate the timer and the due date instead.
    private var metaRow: some View {
        HStack(alignment: .bottom, spacing: 11) {
            WrappingHStack(spacing: 11, lineSpacing: 8) {
                if let stopwatch { StopwatchPill(stopwatch: stopwatch) }
                if let due = card.dueDate {
                    let isCompleted = card.isDueCompleted == true
                    HStack(spacing: 4) {
                        Image(systemName: "calendar")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(DueStatus(due: due, isCompleted: isCompleted).color)
                        DueDateText(due: due, isCompleted: isCompleted)
                            .font(.sans(11.5, .bold, relativeTo: .caption))
                    }
                }
                if !tasks.isEmpty { metaItem("checkmark.square", "\(completedTasks)/\(tasks.count)") }
                if attachmentCount > 0 { metaItem("paperclip", "\(attachmentCount)") }
                if commentsTotal > 0 { metaItem("bubble.left", "\(commentsTotal)") }
            }
            Spacer(minLength: 0)
            if !members.isEmpty { MemberStack(members: members) }
        }
        .lineLimit(1)
    }

    private func metaItem(_ systemImage: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage).font(.system(size: 11, weight: .medium))
            Text(verbatim: value).font(.sans(11.5, .semibold, relativeTo: .caption))
        }
        .foregroundStyle(Color.boardlyTextSecondary)
    }
}

/// Edge-to-edge cover thumbnail at the top of a card.
struct CardCoverThumbnail: View {
    let url: URL
    let height: CGFloat
    let load: (URL) async -> Data?
    @State private var image: UIImage?

    var body: some View {
        // An overlay, so a landscape image can't widen the card.
        Color.boardlyNeutralFill
            .frame(height: height)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .task(id: url) { image = await load(url).flatMap(UIImage.init(data:)) }
    }
}

extension BoardPayload {
    /// Resolves a card's cover image URL from its cover attachment, if any.
    func coverURL(for card: Card) -> URL? {
        guard let coverId = card.coverAttachmentId,
              let attachment = attachments.first(where: { $0.id == coverId }),
              let data = try? JSONEncoder().encode(attachment.data),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        let urlString = (obj["url"] as? String)
            ?? ((obj["image"] as? [String: Any])?["url"] as? String)
            ?? ((obj["thumbnailUrls"] as? [String: Any])?["outside360"] as? String)
        return urlString.flatMap(URL.init(string:))
    }
}
