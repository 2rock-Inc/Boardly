import Foundation

/// Hides the app behind Face ID / Touch ID / the passcode whenever it comes back from the
/// background. App-wide and local to the device: it guards the screen, not the PLANKA
/// session, which stays signed in underneath.
@Observable
@MainActor
final class AppLock {
    static let storageKey = "boardly.appLockEnabled"

    private(set) var isEnabled: Bool
    private(set) var isLocked: Bool
    /// The device has no passcode, so the lock could not be turned on.
    var isUnavailable = false

    /// One automatic prompt per lock. The system prompt itself makes the app inactive then
    /// active again, so prompting on every activation would loop after a cancel.
    private var shouldPrompt: Bool
    private var isAuthenticating = false

    private let authenticator: any DeviceAuthenticating
    private let userDefaults: UserDefaults

    init(authenticator: any DeviceAuthenticating = DeviceAuthenticator(), userDefaults: UserDefaults = .standard) {
        self.authenticator = authenticator
        self.userDefaults = userDefaults
        let enabled = userDefaults.bool(forKey: Self.storageKey)
        isEnabled = enabled
        isLocked = enabled
        shouldPrompt = enabled
    }

    var method: DeviceAuthenticationMethod { authenticator.method }

    /// Turning the lock on or off both require the owner: on, to prove it will open again;
    /// off, so that someone handed an unlocked phone can't remove it.
    func setEnabled(_ enabled: Bool) async {
        guard enabled != isEnabled, !isAuthenticating else { return }
        switch await authenticate() {
        case .success: store(enabled)
        case .failure: break
        case .unavailable: isUnavailable = enabled
        }
    }

    func didEnterBackground() {
        guard isEnabled else { return }
        isLocked = true
        // Even mid-prompt: iOS cancels a prompt the user walks away from.
        shouldPrompt = true
    }

    func didBecomeActive() async {
        // Launched before the first unlock, the preference silently read as `false`.
        if !isEnabled, userDefaults.bool(forKey: Self.storageKey) {
            isEnabled = true
            isLocked = true
            shouldPrompt = true
        }
        guard shouldPrompt else { return }
        await unlock()
    }

    func unlock() async {
        guard isLocked, !isAuthenticating else { return }
        shouldPrompt = false
        switch await authenticate() {
        case .success: isLocked = false
        case .failure: break
        // Removing the passcode takes the passcode, so the owner did it. Staying locked
        // would leave no way back in.
        case .unavailable: store(false)
        }
    }

    private func authenticate() async -> DeviceAuthenticationResult {
        isAuthenticating = true
        defer { isAuthenticating = false }
        return await authenticator.authenticate(reason: String(localized: "Unlock Boardly to see your boards."))
    }

    private func store(_ enabled: Bool) {
        userDefaults.set(enabled, forKey: Self.storageKey)
        isEnabled = enabled
        isLocked = false
        shouldPrompt = false
    }
}
