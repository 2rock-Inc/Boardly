import BoardlyKit
import SwiftUI

struct RootView: View {
    @Environment(ProfileStore.self) private var profileStore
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
        .certificateTrustPrompt(isEnabled: profileStore.activeProfile == nil)
        .fullScreenCover(isPresented: Binding(
            get: { profileStore.activeProfile != nil },
            set: { _ in }))
        {
            if let profile = profileStore.activeProfile {
                // A new identity once a certificate gets trusted: every screen reloads and
                // the realtime socket is rebuilt with it.
                MainView(profile: profile)
                    .id(profileStore.trustRevision)
                    .certificateTrustPrompt(isEnabled: true)
            }
        }
        .onChange(of: profileStore.activeProfileID) { _, newValue in
            // Returning from a session (logout / switch server) — reset to the
            // server picker rather than landing back on a stale login screen.
            if newValue == nil { path = [] }
        }
    }
}
