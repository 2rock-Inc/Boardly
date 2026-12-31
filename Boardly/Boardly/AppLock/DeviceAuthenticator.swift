import BoardlyKit
import LocalAuthentication
import SwiftUI

/// What the device offers to prove its owner is holding it.
enum DeviceAuthenticationMethod {
    case faceID, touchID, opticID, passcode

    var settingTitle: LocalizedStringKey {
        switch self {
        case .faceID: "Require Face ID"
        case .touchID: "Require Touch ID"
        case .opticID: "Require Optic ID"
        case .passcode: "Require Passcode"
        }
    }

    var systemImage: String {
        switch self {
        case .faceID: "faceid"
        case .touchID: "touchid"
        case .opticID: "opticid"
        case .passcode: "lock"
        }
    }
}

enum DeviceAuthenticationResult {
    case success
    /// Refused, cancelled or interrupted — the user can try again.
    case failure
    /// The device has no passcode, so there is nothing left to authenticate against.
    case unavailable
}

/// Seam over LocalAuthentication, so `AppLock` can be tested without a device.
protocol DeviceAuthenticating {
    var method: DeviceAuthenticationMethod { get }
    func authenticate(reason: String) async -> DeviceAuthenticationResult
}

struct DeviceAuthenticator: DeviceAuthenticating {
    /// Nonisolated so it can be a default argument of `AppLock.init`.
    nonisolated init() {}

    var method: DeviceAuthenticationMethod {
        let context = LAContext()
        // `biometryType` is only filled in by `canEvaluatePolicy`, and is set even when
        // the biometry can't be used (not enrolled, denied) — hence the check on both.
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return .passcode }
        return switch context.biometryType {
        case .faceID: .faceID
        case .touchID: .touchID
        case .opticID: .opticID
        default: .passcode
        }
    }

    /// Biometrics with the device passcode as fallback: a face that isn't recognised must
    /// never lock someone out of their own app.
    func authenticate(reason: String) async -> DeviceAuthenticationResult {
        do {
            let success = try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            return success ? .success : .failure
        } catch {
            BoardlyLog.tag(.auth).icon("🔒").warning(
                "Device authentication did not succeed",
                metadata: ["code": "\((error as NSError).code)"])
            return (error as? LAError)?.code == .passcodeNotSet ? .unavailable : .failure
        }
    }
}
