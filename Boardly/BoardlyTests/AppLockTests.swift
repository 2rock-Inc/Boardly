import Foundation
import Testing
@testable import Boardly

@Suite("AppLock")
@MainActor
struct AppLockTests {
    private final class FakeAuthenticator: DeviceAuthenticating {
        var result: DeviceAuthenticationResult = .success
        var prompts = 0
        /// Runs while the prompt is on screen.
        var duringPrompt: (() -> Void)?
        let method = DeviceAuthenticationMethod.faceID

        func authenticate(reason _: String) async -> DeviceAuthenticationResult {
            prompts += 1
            duringPrompt?()
            return result
        }
    }

    private let authenticator = FakeAuthenticator()
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!

    private func makeSut(enabled: Bool) -> AppLock {
        defaults.set(enabled, forKey: AppLock.storageKey)
        return AppLock(authenticator: authenticator, userDefaults: defaults)
    }

    @Test("off by default, and never prompts")
    func offByDefault() async {
        let sut = AppLock(authenticator: authenticator, userDefaults: defaults)
        sut.didEnterBackground()
        await sut.didBecomeActive()
        #expect(!sut.isEnabled)
        #expect(!sut.isLocked)
        #expect(authenticator.prompts == 0)
    }

    @Test("turning it on or off takes a successful authentication")
    func togglingAuthenticates() async {
        let sut = makeSut(enabled: false)
        authenticator.result = .failure
        await sut.setEnabled(true)
        #expect(!sut.isEnabled)

        authenticator.result = .success
        await sut.setEnabled(true)
        #expect(sut.isEnabled)
        #expect(!sut.isLocked)
        #expect(defaults.bool(forKey: AppLock.storageKey))

        authenticator.result = .failure
        await sut.setEnabled(false)
        #expect(sut.isEnabled)
    }

    @Test("can't be turned on without a device passcode")
    func unavailable() async {
        let sut = makeSut(enabled: false)
        authenticator.result = .unavailable
        await sut.setEnabled(true)
        #expect(!sut.isEnabled)
        #expect(sut.isUnavailable)
    }

    @Test("locked from launch, and again after each trip to the background")
    func locks() async {
        let sut = makeSut(enabled: true)
        #expect(sut.isLocked)
        await sut.didBecomeActive()
        #expect(!sut.isLocked)

        sut.didEnterBackground()
        #expect(sut.isLocked)
        await sut.didBecomeActive()
        #expect(!sut.isLocked)
        #expect(authenticator.prompts == 2)
    }

    @Test("a cancelled prompt stays locked and is not repeated until asked for")
    func cancelDoesNotLoop() async {
        let sut = makeSut(enabled: true)
        authenticator.result = .failure
        await sut.didBecomeActive()
        await sut.didBecomeActive() // the prompt's own dismissal reactivates the app
        #expect(sut.isLocked)
        #expect(authenticator.prompts == 1)

        authenticator.result = .success
        await sut.unlock()
        #expect(!sut.isLocked)
    }

    @Test("leaving the app during the prompt brings it back on return")
    func interruptedPromptIsRepeated() async {
        let sut = makeSut(enabled: true)
        authenticator.result = .failure
        authenticator.duringPrompt = { sut.didEnterBackground() }
        await sut.didBecomeActive()
        #expect(sut.isLocked)

        authenticator.duringPrompt = nil
        authenticator.result = .success
        await sut.didBecomeActive()
        #expect(!sut.isLocked)
        #expect(authenticator.prompts == 2)
    }

    @Test("removing the device passcode turns the lock off instead of locking the user out")
    func passcodeRemoved() async {
        let sut = makeSut(enabled: true)
        authenticator.result = .unavailable
        await sut.didBecomeActive()
        #expect(!sut.isLocked)
        #expect(!sut.isEnabled)
    }

    @Test("a preference unreadable at launch is honoured once the app is active")
    func preferenceReadLate() async {
        let sut = AppLock(authenticator: authenticator, userDefaults: defaults)
        defaults.set(true, forKey: AppLock.storageKey)
        authenticator.result = .failure
        await sut.didBecomeActive()
        #expect(sut.isLocked)
    }
}
