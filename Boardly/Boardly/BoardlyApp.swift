import BoardlyKit
import SwiftUI

@main
struct BoardlyApp: App {
    @State private var profileStore = ProfileStore()
    @State private var appLock = AppLock()
    /// Aggregated over every scene: only `.background` once all of them are.
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppTheme.storageKey) private var appearanceRaw = AppTheme.system.rawValue

    init() {
        BoardlyFonts.register()
    }

    private var colorScheme: ColorScheme? {
        AppTheme(rawValue: appearanceRaw)?.colorScheme
    }

    private var root: some View {
        RootView()
            .appLockCover(appLock)
            .environment(profileStore)
            .environment(appLock)
            .preferredColorScheme(colorScheme)
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
                if CommandLine.arguments.contains("-mockCard") {
                    MockCardHarness()
                } else if CommandLine.arguments.contains("-mockBoard") {
                    MockBoardHarness()
                } else if CommandLine.arguments.contains("-mockProjects") {
                    MockProjectsHarness()
                } else if CommandLine.arguments.contains("-mockLogin") {
                    MockLoginHarness()
                } else if CommandLine.arguments.contains("-mockProjectDetail") {
                    MockProjectDetailHarness()
                } else if CommandLine.arguments.contains("-mockMembersSheet") {
                    MockMembersSheetHarness()
                } else if CommandLine.arguments.contains("-mockActivity") {
                    MockActivityHarness()
                } else if CommandLine.arguments.contains("-mockProfile") {
                    MockProfileHarness()
                } else if CommandLine.arguments.contains("-mockSearch") {
                    MockSearchHarness()
                } else if CommandLine.arguments.contains("-mockEditProject") {
                    MockEditProjectHarness()
                } else {
                    root
                }
            #else
                root
            #endif
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .background: appLock.didEnterBackground()
            case .active: Task { await appLock.didBecomeActive() }
            default: break
            }
        }
    }
}
