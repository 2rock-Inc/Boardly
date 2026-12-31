import BoardlyKit
import SwiftUI

/// The Activity tab: the current user's unread notifications, grouped by recency.
/// Design screen 11. PLANKA only returns unread notifications, so every row carries the
/// design's unread look (tinted background and dot).
///
/// Tapping a row opens its card and leaves it unread; swiping it right marks it read.
struct ActivityView: View {
    let client: PlankaClient
    let viewModel: NotificationsViewModel
    @State private var path: [AppRoute] = []

    private var sections: [(id: Int, title: LocalizedStringKey, items: [PlankaNotification])] {
        let all = viewModel.notifications
        let titles: [LocalizedStringKey] = ["Today", "This week", "Earlier"]
        return titles.enumerated().compactMap { index, title in
            let items = all.filter { viewModel.bucket($0) == index }
            return items.isEmpty ? nil : (index, title, items)
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            BoardlyScreen(title: "Activity") {
                if !viewModel.notifications.isEmpty {
                    Button("Mark all as read") { Task { await viewModel.markAllRead() } }
                        .font(.sans(13.5, .bold, relativeTo: .subheadline))
                        .foregroundStyle(Color.accentColor)
                }
            } content: {
                if viewModel.notifications.isEmpty {
                    ScrollView {
                        Group {
                            if let error = viewModel.error { errorState(error) } else { emptyState }
                        }
                        .padding(.horizontal, 18)
                    }
                } else {
                    notificationList
                }
            }
            .task { await viewModel.load() }
            .refreshable { await viewModel.load() }
            .appRouteDestinations(client: client, path: $path)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    /// A `List` rather than the app's usual card stack: swipe actions only work in one.
    private var notificationList: some View {
        List {
            ForEach(sections, id: \.id) { section in
                Section {
                    ForEach(section.items) { notification in
                        row(notification)
                    }
                } header: {
                    BoardlyFieldLabel(section.title)
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 10, trailing: 4))
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(18)
        .contentMargins(.horizontal, 18, for: .scrollContent)
        .contentMargins(.top, 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .animation(.default, value: viewModel.notifications.map(\.id))
    }

    private func row(_ notification: PlankaNotification) -> some View {
        Button {
            path.append(viewModel.route(for: notification))
        } label: {
            HStack(alignment: .top, spacing: 11) {
                AvatarView(
                    name: viewModel.creatorName(notification),
                    photo: viewModel.payload?.creator(of: notification)?.avatarURL,
                    size: 34,
                    bordered: false)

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
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.boardlyUnread)
        .listRowSeparatorTint(Color.boardlySurfaceSecondary)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button { Task { await viewModel.markRead(notification) } } label: {
                SwiftUI.Label("Mark as read", systemImage: "checkmark")
            }
            .tint(.accentColor)
        }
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
