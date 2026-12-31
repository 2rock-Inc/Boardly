import BoardlyKit
import SwiftUI

struct RootView: View {
    @Environment(ProfileStore.self) private var profileStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var path: [OnboardingRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            ProfileSelectionView(path: $path)
                .navigationDestination(for: OnboardingRoute.self) { route in
                    switch route {
                    case .addServer:
                        AddServerView(path: $path)
                    case let .login(profileID):
                        if let profile = profileStore.profiles.first(where: { $0.id == profileID }) {
                            LoginView(profile: profile, path: $path)
                        }
                    case let .terms(profileID, pendingToken):
                        if let profile = profileStore.profiles.first(where: { $0.id == profileID }) {
                            TermsView(profile: profile, pendingToken: pendingToken, path: $path)
                        }
                    }
                }
        }
        .fullScreenCover(isPresented: Binding(
            get: { profileStore.activeProfile != nil },
            set: { _ in }))
        {
            if let profile = profileStore.activeProfile {
                MainView(profile: profile)
            }
        }
        .onChange(of: profileStore.activeProfileID) { _, newValue in
            guard newValue == nil else { return }
            // Returning from a session. When the server ended it, go straight to that
            // profile's login; after a logout / switch server, reset to the picker rather
            // than landing back on a stale login screen.
            path = profileStore.expiredProfileID.map { [.login(profileID: $0)] } ?? []
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { profileStore.reloadIfEmpty() }
        }
    }
}
