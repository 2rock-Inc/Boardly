import BoardlyKit
import SwiftUI

struct ProfileView: View {
    let profile: ServerProfile
    let client: PlankaClient
    @Environment(ProfileStore.self) private var profileStore
    @Environment(AppLock.self) private var appLock
    @AppStorage(AppTheme.storageKey) private var appearanceRaw = AppTheme.system.rawValue
    @AppStorage(TimerVisibility.storageKey) private var showsTimer = TimerVisibility.defaultValue
    @State private var viewModel: ProfileViewModel?

    var body: some View {
        NavigationStack {
            // No screen title here: the design opens on the user's identity.
            ScrollView {
                if let viewModel {
                    content(viewModel)
                }
            }
            .background(Color.boardlyBackground.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .task {
                if viewModel == nil { viewModel = ProfileViewModel(client: client) }
                await viewModel?.load()
            }
        }
    }

    private func content(_ viewModel: ProfileViewModel) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            NavigationLink {
                if let user = viewModel.user {
                    AccountView(viewModel: AccountViewModel(client: client, user: user) { viewModel.user = $0 })
                }
            } label: {
                header(viewModel.user)
                    .padding(.horizontal, 6)
                    .padding(.top, 16)
                    .padding(.bottom, 4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(viewModel.user == nil)
            .accessibilityHint("Edit Account")
            // Surface any failure: a load error (which would otherwise hide the
            // user's admin rows) or a preference-save error.
            if let error = viewModel.error {
                errorBanner(error) { Task { await viewModel.load() } }
            }
            preferencesSection(viewModel)
            securitySection
            accountSection(viewModel)
            aboutSection
            actions
            footer(viewModel)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 20)
    }

    // MARK: - Preferences (design 13)

    private func preferencesSection(_ viewModel: ProfileViewModel) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            BoardlyFieldLabel("Preferences").padding(.horizontal, 6)
            VStack(spacing: 0) {
                // Appearance — app-local theme.
                Menu {
                    Picker("Appearance", selection: $appearanceRaw) {
                        ForEach(AppTheme.allCases) { Text($0.localizedName).tag($0.rawValue) }
                    }
                } label: {
                    SettingsRow(
                        icon: "sun.max",
                        title: "Appearance",
                        value: AppTheme(rawValue: appearanceRaw).map { String(localized: $0.localizedName) },
                        showsChevron: true)
                }

                BoardlyRowDivider()

                // Home view — PLANKA pref.
                Menu {
                    ForEach(HomeViewOption.allCases) { option in
                        prefButton(option.localizedName, selected: viewModel.homeView == option) {
                            viewModel.setHomeView(option)
                        }
                    }
                } label: {
                    SettingsRow(
                        icon: "macwindow",
                        title: "Home View",
                        value: String(localized: viewModel.homeView.localizedName),
                        showsChevron: true)
                }

                BoardlyRowDivider()

                // Markdown editor — PLANKA pref.
                Menu {
                    ForEach(EditorModeOption.allCases) { option in
                        prefButton(option.localizedName, selected: viewModel.editorMode == option) {
                            viewModel.setEditorMode(option)
                        }
                    }
                } label: {
                    SettingsRow(
                        icon: "text.alignleft",
                        title: "Markdown Editor",
                        value: String(localized: viewModel.editorMode.localizedName),
                        showsChevron: true)
                }

                BoardlyRowDivider()

                // Timer visibility across the app — app-local.
                Toggle(isOn: $showsTimer) {
                    HStack(spacing: 12) {
                        BoardlyIconTile(systemName: "stopwatch")
                        Text("Timer")
                            .font(.sans(14.5, .medium))
                            .foregroundStyle(Color.boardlyInk)
                    }
                }
                .tint(.accentColor)
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
            }
            .boardlyCard(padding: 0)
        }
    }

    // MARK: - Security

    private var securitySection: some View {
        VStack(alignment: .leading, spacing: 9) {
            BoardlyFieldLabel("Security").padding(.horizontal, 6)
            Toggle(isOn: Binding(
                get: { appLock.isEnabled },
                set: { enabled in Task { await appLock.setEnabled(enabled) } }))
            {
                HStack(spacing: 12) {
                    BoardlyIconTile(systemName: appLock.method.systemImage)
                    Text(appLock.method.settingTitle)
                        .font(.sans(14.5, .medium))
                        .foregroundStyle(Color.boardlyInk)
                }
            }
            .tint(.accentColor)
            .padding(.horizontal, 15)
            .padding(.vertical, 10)
            .boardlyCard(padding: 0)

            Text("Boardly locks when you leave the app. Your device passcode always works as a fallback.")
                .font(.boardlyCallout)
                .foregroundStyle(Color.boardlyTextTertiary)
        }
        .alert("No Passcode Set", isPresented: Bindable(appLock).isUnavailable) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Set a passcode in your device’s Settings to lock Boardly.")
        }
    }

    private func prefButton(_ title: LocalizedStringResource, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if selected {
                Label { Text(title) } icon: { Image(systemName: "checkmark") }
            } else {
                Text(title)
            }
        }
    }

    private func errorBanner(_ message: String, retry: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Text(message)
                .font(.boardlyCallout)
                .foregroundStyle(Color.boardlyDestructive)
            Spacer(minLength: 8)
            Button("Retry", action: retry)
                .font(.boardlyCallout)
                .foregroundStyle(Color.accentColor)
        }
        .padding(12)
        .background(Color.boardlyDestructive.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Header

    private func header(_ user: User?) -> some View {
        HStack(spacing: 15) {
            AvatarView(name: user?.name ?? profile.name, photo: user?.avatarURL, size: 64, bordered: false)
                .overlay(alignment: .bottomTrailing) {
                    if user != nil { CameraBadge(size: 24).offset(x: 2, y: 2) }
                }
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: user?.name ?? profile.name)
                    .font(.sans(21, .heavy, relativeTo: .title2))
                    .tracking(-0.42)
                    .foregroundStyle(Color.boardlyInk)
                if let username = user?.username {
                    Text(verbatim: "@\(username)")
                        .font(.mono(13.5))
                        .foregroundStyle(Color.boardlyMuted)
                }
                if let subtitle = subtitle(for: user) {
                    Text(verbatim: subtitle)
                        .font(.sans(12.5, relativeTo: .caption))
                        .foregroundStyle(Color.boardlyTextTertiary)
                }
            }
            Spacer(minLength: 0)
            if user != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.boardlyTextTertiary)
            }
        }
    }

    private func subtitle(for user: User?) -> String? {
        guard let user else { return nil }
        let role = String(localized: roleLabel(user.role))
        if let org = user.organization, !org.isEmpty { return "\(org) · \(role)" }
        return role
    }

    private func roleLabel(_ role: String) -> LocalizedStringResource {
        switch role {
        case "admin": "Administrator"
        case "projectOwner": "Project Owner"
        default: "Member"
        }
    }

    // MARK: - Sections

    private func accountSection(_ viewModel: ProfileViewModel) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            BoardlyFieldLabel("Account & Server").padding(.horizontal, 6)
            VStack(spacing: 0) {
                NavigationLink {
                    NotificationServicesView(viewModel: viewModel)
                } label: {
                    SettingsRow(
                        icon: "bell",
                        title: "Notifications",
                        value: "\(viewModel.services.count)",
                        showsChevron: true,
                        tint: .boardlyPurpleInk, fill: .labelPurple.opacity(0.14))
                }
                .buttonStyle(.plain)

                BoardlyRowDivider()

                SettingsRow(
                    icon: "globe",
                    title: "Server",
                    value: profile.baseURL.host ?? profile.baseURL.absoluteString,
                    valueFont: .mono(13),
                    showsChevron: false,
                    tint: .boardlyPurpleInk, fill: .labelPurple.opacity(0.14))

                if viewModel.isAdmin {
                    BoardlyRowDivider()
                    NavigationLink {
                        WebhooksView(client: client)
                    } label: {
                        SettingsRow(
                            icon: "point.3.connected.trianglepath.dotted",
                            title: "Webhooks",
                            value: nil,
                            isAdminOnly: true,
                            showsChevron: true,
                            tint: .boardlyBlueInk, fill: .labelBlue.opacity(0.14))
                    }
                    .buttonStyle(.plain)

                    BoardlyRowDivider()
                    NavigationLink {
                        SMTPConfigView(client: client)
                    } label: {
                        SettingsRow(
                            icon: "envelope",
                            title: "SMTP Configuration",
                            value: nil,
                            isAdminOnly: true,
                            showsChevron: true,
                            tint: .boardlyBlueInk, fill: .labelBlue.opacity(0.14))
                    }
                    .buttonStyle(.plain)
                }
            }
            .boardlyCard(padding: 0)
        }
    }

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            BoardlyFieldLabel("About").padding(.horizontal, 6)
            VStack(spacing: 0) {
                Link(destination: AppLinks.support) {
                    SettingsRow(icon: "questionmark.circle", title: "Help and Support", value: nil, showsChevron: true)
                }
                .buttonStyle(.plain)

                BoardlyRowDivider()

                Link(destination: AppLinks.privacyPolicy) {
                    SettingsRow(icon: "hand.raised", title: "Privacy Policy", value: nil, showsChevron: true)
                }
                .buttonStyle(.plain)
            }
            .boardlyCard(padding: 0)
        }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            Button { profileStore.clearActiveProfile() } label: {
                actionLabel("Switch Server", color: .boardlyInk)
            }
            .buttonStyle(.plain)

            Button(role: .destructive) {
                Task {
                    try? await client.logout()
                    profileStore.clearActiveProfile()
                }
            } label: {
                actionLabel("Log Out", color: .boardlyDestructive)
            }
            .buttonStyle(.plain)
        }
    }

    private func actionLabel(_ title: LocalizedStringKey, color: Color) -> some View {
        Text(title)
            .font(.sans(15, .bold))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: 50)
            .boardlySurfaceCard()
    }

    private func footer(_ viewModel: ProfileViewModel) -> some View {
        // Version string — proper nouns + numbers, rendered verbatim.
        Text(verbatim: footerText(viewModel))
            .font(.mono(11.5))
            .foregroundStyle(Color.boardlyTextTertiary)
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
    }

    private func footerText(_ viewModel: ProfileViewModel) -> String {
        var text = "Boardly \(appVersion)"
        if let version = viewModel.plankaVersion { text += " · Planka \(version)" }
        return text
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }
}

// MARK: - Settings row

struct SettingsRow: View {
    let icon: String
    let title: LocalizedStringKey
    /// Pre-resolved data (a server name, a localized enum name) — rendered verbatim.
    var value: String?
    var valueFont: Font = .sans(14)
    /// Marks rows only an instance admin sees.
    var isAdminOnly = false
    var showsChevron: Bool
    /// Tinted icon-tile colors (per section: teal for Preferences, purple for Account).
    var tint: Color = .accentColor
    var fill: Color = .boardlyTealFill

    var body: some View {
        HStack(spacing: 12) {
            BoardlyIconTile(systemName: icon, tint: tint, fill: fill)
            Text(title)
                .font(.sans(14.5, .medium))
                .foregroundStyle(Color.boardlyInk)
            Spacer(minLength: 8)
            if isAdminOnly {
                Text("Admin")
                    .font(.mono(9.5, .medium))
                    .tracking(0.5)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.boardlyPurpleInk)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Color.labelPurple.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            if let value {
                Text(verbatim: value)
                    .font(valueFont)
                    .foregroundStyle(Color.boardlyMuted)
                    .lineLimit(1)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.boardlyTextTertiary)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}
