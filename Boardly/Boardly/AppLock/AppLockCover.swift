import SwiftUI

extension View {
    /// Covers the whole scene while the app is locked, and in the app switcher whenever
    /// the lock is on.
    func appLockCover(_ appLock: AppLock) -> some View {
        modifier(AppLockCoverModifier(appLock: appLock))
    }
}

private struct AppLockCoverModifier: ViewModifier {
    let appLock: AppLock
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.background {
            AppLockWindowPresenter(
                appLock: appLock,
                isCovered: appLock.isLocked || (appLock.isEnabled && scenePhase != .active),
                isLocked: appLock.isLocked)
        }
    }
}

/// Hosts the cover in a window of its own: `MainView` is a full-screen cover and most
/// editing happens in sheets, all of which are drawn above any overlay on the root view.
private struct AppLockWindowPresenter: UIViewRepresentable {
    let appLock: AppLock
    let isCovered: Bool
    let isLocked: Bool

    func makeUIView(context _: Context) -> AnchorView { AnchorView(appLock: appLock) }

    func updateUIView(_ view: AnchorView, context _: Context) {
        view.update(isCovered: isCovered, isLocked: isLocked)
    }

    static func dismantleUIView(_ view: AnchorView, coordinator _: ()) {
        view.update(isCovered: false, isLocked: false)
    }

    /// An invisible view whose only job is to know which scene it is in.
    final class AnchorView: UIView {
        private let appLock: AppLock
        private var isCovered = false
        private var isLocked = false
        private var coverWindow: UIWindow?
        /// Remembered, because a full-screen cover (that is, the whole signed-in app)
        /// takes the root view — and this one with it — out of its window.
        private weak var scene: UIWindowScene?

        init(appLock: AppLock) {
            self.appLock = appLock
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) { fatalError("init(coder:) is not supported") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let current = window?.windowScene { scene = current }
            apply()
        }

        func update(isCovered: Bool, isLocked: Bool) {
            self.isCovered = isCovered
            self.isLocked = isLocked
            apply()
        }

        private func apply() {
            guard isCovered else {
                guard let cover = coverWindow else { return }
                coverWindow = nil
                let wasKey = cover.isKeyWindow
                cover.isHidden = true
                if wasKey { scene?.windows.first { $0 !== cover && !$0.isHidden }?.makeKey() }
                return
            }
            guard let scene else { return }
            if coverWindow == nil {
                let cover = UIWindow(windowScene: scene)
                cover.windowLevel = .alert + 1
                cover.rootViewController = UIHostingController(rootView: AppLockView(appLock: appLock))
                cover.isHidden = false
                coverWindow = cover
            }
            // Taking key status also dismisses the keyboard, which would otherwise stay
            // up — and usable — above the cover.
            if isLocked, coverWindow?.isKeyWindow == false { coverWindow?.makeKey() }
        }
    }
}

private struct AppLockView: View {
    let appLock: AppLock
    @AppStorage(AppTheme.storageKey) private var appearanceRaw = AppTheme.system.rawValue

    var body: some View {
        ZStack {
            Color.boardlyBackground.ignoresSafeArea()
            BoardlyLogo(size: 88)
            if appLock.isLocked {
                VStack {
                    Spacer()
                    Button {
                        Task { await appLock.unlock() }
                    } label: {
                        Label("Unlock", systemImage: appLock.method.systemImage)
                    }
                    .buttonStyle(.boardlyPrimary)
                    .padding(28)
                }
            }
        }
        // The keyboard of the screen underneath must not push the logo and button around.
        .ignoresSafeArea(.keyboard)
        .preferredColorScheme(AppTheme(rawValue: appearanceRaw)?.colorScheme)
    }
}
