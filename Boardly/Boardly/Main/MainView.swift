import BoardlyKit
import SwiftUI

struct MainView: View {
    let profile: ServerProfile
    @Environment(ProfileStore.self) private var profileStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var path: [AppRoute] = []
    @State private var selectedTab: MainTab = .projects
    @State private var notificationsVM: NotificationsViewModel?
    /// Shared, ref-counted board sessions for this profile — so the same board open
    /// in Projects and Search shares one socket subscription. Reset on profile
    /// switch / logout so no socket outlives its profile.
    @State private var boardSessions = BoardSessionStore()

    /// How often the unread badge is refreshed while the app is foreground.
    private let notificationPollInterval: Duration = .seconds(60)

    private var client: PlankaClient {
        profileStore.makeClient(for: profile)
    }

    /// Outlined icon, filled only for the selected tab. iOS fills every tab symbol by
    /// default, hence the explicit variant.
    private func tabLabel(_ title: LocalizedStringKey, icon tab: MainTab) -> some View {
        Label(title, systemImage: tab.symbol)
            .environment(\.symbolVariants, selectedTab == tab ? .fill : .none)
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack(path: $path) {
                ProjectListView(client: client, path: $path)
                    .navigationDestination(for: AppRoute.self) { route in
                        switch route {
                        case let .project(id, name):
                            ProjectDetailView(client: client, projectId: id, projectName: name, path: $path)
                        case let .board(id, name, projectName, focusCardId):
                            BoardView(
                                client: client,
                                boardId: id,
                                boardName: name,
                                projectName: projectName,
                                focusCardId: focusCardId)
                        }
                    }
            }
            .tabItem { tabLabel("Projects", icon: .projects) }
            .tag(MainTab.projects)

            SearchView(client: client)
                .tabItem { tabLabel("Search", icon: .search) }
                .tag(MainTab.search)

            Group {
                if let notificationsVM {
                    ActivityView(viewModel: notificationsVM)
                } else {
                    Color.boardlyBackground.ignoresSafeArea()
                }
            }
            .tabItem { tabLabel("Activity", icon: .activity) }
            .tag(MainTab.activity)
            .badge(notificationsVM?.unreadCount ?? 0)

            ProfileView(profile: profile, client: client)
                .tabItem { tabLabel("Profile", icon: .profile) }
                .tag(MainTab.profile)
        }
        .tint(.accentColor)
        .environment(boardSessions)
        .onChange(of: profile.id) { _, _ in
            // Switched server without going through the picker — drop the previous
            // profile's live boards so no socket crosses profiles.
            boardSessions.reset()
        }
        .onDisappear { boardSessions.reset() }
        // Keyed on scenePhase: the task restarts on every phase change, so returning
        // to active reloads immediately, and leaving active stops the poll below —
        // no needless background network/battery use.
        .task(id: scenePhase) {
            if notificationsVM == nil { notificationsVM = NotificationsViewModel(client: client) }
            guard scenePhase == .active else { return }
            await notificationsVM?.load()
            // Poll so the unread badge stays fresh while the app is foreground (Phase
            // 5 is pull-based; a Socket.IO live feed can replace this later).
            while !Task.isCancelled {
                try? await Task.sleep(for: notificationPollInterval)
                await notificationsVM?.load()
            }
        }
    }
}

/// The four top-level tabs.
private enum MainTab {
    case projects, search, activity, profile

    var symbol: String {
        switch self {
        case .projects: "house"
        case .search: "magnifyingglass"
        case .activity: "bell"
        case .profile: "person"
        }
    }
}

/// Placeholder for tabs whose feature lands in Phase 5 (search, notifications,
/// profile/settings).
struct ComingSoonView: View {
    let title: LocalizedStringKey
    let systemImage: String

    var body: some View {
        ZStack {
            Color.boardlyBackground.ignoresSafeArea()
            VStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(Color.boardlyTextTertiary)
                Text(title)
                    .font(.boardlyScreenTitle)
                    .foregroundStyle(Color.boardlyInk)
                Text("Coming soon")
                    .font(.boardlyBody)
                    .foregroundStyle(Color.boardlyTextSecondary)
            }
        }
    }
}
