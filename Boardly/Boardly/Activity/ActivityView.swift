import BoardlyKit
import SwiftUI

/// The Activity tab: the current user's unread notifications, grouped by recency.
/// Design screen 11. PLANKA only returns unread notifications, so every row carries the
/// design's unread look (tinted background and dot).
struct ActivityView: View {
    let viewModel: NotificationsViewModel

    private var sections: [(id: Int, title: LocalizedStringKey, items: [PlankaNotification])] {
        let all = viewModel.notifications
        let titles: [LocalizedStringKey] = ["Today", "This week", "Earlier"]
        return titles.enumerated().compactMap { index, title in
            let items = all.filter { viewModel.bucket($0) == index }
            return items.isEmpty ? nil : (index, title, items)
        }
    }

    var body: some View {
        BoardlyScreen(title: "Activity") {
            if !viewModel.notifications.isEmpty {
                Button("Mark all as read") { Task { await viewModel.markAllRead() } }
                    .font(.sans(13.5, .bold, relativeTo: .subheadline))
                    .foregroundStyle(Color.accentColor)
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let error = viewModel.error, viewModel.notifications.isEmpty {
                        errorState(error)
                    } else if viewModel.notifications.isEmpty {
                        emptyState
                    } else {
                        ForEach(sections, id: \.id) { section in
                            VStack(alignment: .leading, spacing: 10) {
                                BoardlyFieldLabel(section.title)
                                    .padding(.horizontal, 4)
                                VStack(spacing: 0) {
                                    ForEach(Array(section.items.enumerated()), id: \.element.id) { index, notification in
                                        if index > 0 { BoardlyRowDivider() }
                                        row(notification)
                                    }
                                }
                                .boardlyCard(padding: 0)
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 20)
            }
        }
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
    }

    private func row(_ notification: PlankaNotification) -> some View {
        Button {
            Task { await viewModel.markRead(notification) }
        } label: {
            HStack(alignment: .top, spacing: 11) {
                AvatarView(name: viewModel.creatorName(notification), size: 34, bordered: false)

                VStack(alignment: .leading, spacing: 3) {
                    Text(viewModel.line(for: notification))
                        .lineSpacing(2)
                        .foregroundStyle(Color.boardlyInk)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 4) {
                        if let excerpt = viewModel.excerpt(notification), !excerpt.isEmpty {
                            Text("« \(excerpt) »")
                                .lineLimit(1)
                            Text(verbatim: "·")
                        }
                        Text(verbatim: viewModel.relativeTime(notification))
                            .fixedSize()
                    }
                    .font(.sans(11.5, relativeTo: .caption))
                    .foregroundStyle(Color.boardlyMuted)
                }

                Spacer(minLength: 8)

                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 9, height: 9)
                    .padding(.top, 4)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .background(Color.boardlyUnread)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "bell.badge")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Color.boardlyTextTertiary)
            Text("No notifications")
                .font(.boardlyHeadline)
                .foregroundStyle(Color.boardlyInk)
            Text("You’re all caught up.")
                .font(.boardlyBody)
                .foregroundStyle(Color.boardlyTextSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    /// Distinct from the empty state: a failed fetch must not read as "all caught up".
    private func errorState(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Color.boardlyDestructive)
            Text(message)
                .font(.boardlyBody)
                .foregroundStyle(Color.boardlyTextSecondary)
                .multilineTextAlignment(.center)
            Button("Retry") { Task { await viewModel.load() } }
                .buttonStyle(.boardlySecondary)
                .fixedSize()
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }
}
