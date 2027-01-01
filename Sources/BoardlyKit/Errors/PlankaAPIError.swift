import Foundation

public enum PlankaAPIError: Error, @unchecked Sendable {
    case unauthorized
    case forbidden
    /// A 403 on the sign-in flow that carries a specific, actionable reason.
    /// Distinct from `.forbidden`, which stays the generic "not allowed to do this".
    case authRestriction(AuthRestriction)
    case notFound
    case conflict
    case invalidParams
    case serverError(Int)
    case networkError(any Error)
    /// The server's certificate is trusted neither by the system nor by the user. Carries
    /// the certificate so the app can show it and ask.
    case untrustedCertificate(ServerCertificate)
    case decodingError(any Error)
    case invalidURL
    case instanceUnreachable
    case keychainFailure(OSStatus)
}

extension PlankaAPIError: Equatable {
    public static func == (lhs: PlankaAPIError, rhs: PlankaAPIError) -> Bool {
        switch (lhs, rhs) {
        case (.unauthorized, .unauthorized): true
        case (.forbidden, .forbidden): true
        case let (.authRestriction(l), .authRestriction(r)): l == r
        case (.notFound, .notFound): true
        case (.conflict, .conflict): true
        case (.invalidParams, .invalidParams): true
        case let (.serverError(l), .serverError(r)): l == r
        case (.networkError, .networkError): true
        case let (.untrustedCertificate(l), .untrustedCertificate(r)): l == r
        case (.decodingError, .decodingError): true
        case (.invalidURL, .invalidURL): true
        case (.instanceUnreachable, .instanceUnreachable): true
        case let (.keychainFailure(l), .keychainFailure(r)): l == r
        default: false
        }
    }
}

extension PlankaAPIError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unauthorized: "Unauthorized — please log in again."
        case .forbidden: "You don't have permission to perform this action."
        case let .authRestriction(restriction): "Sign-in refused: \(restriction.reason)."
        case .notFound: "The requested resource was not found."
        case .conflict: "A conflict occurred with the current state of the resource."
        case .invalidParams: "Invalid parameters were sent to the server."
        case let .serverError(code): "Server error (\(code))."
        case let .networkError(error): "Network error: \(error.localizedDescription)"
        case let .untrustedCertificate(certificate): "Untrusted server certificate (SHA-256 \(certificate.fingerprint))."
        case let .decodingError(error): "Failed to parse server response: \(error.localizedDescription)"
        case .invalidURL: "The server URL is invalid."
        case .instanceUnreachable: "Could not reach the PLANKA instance. Check the URL and try again."
        case let .keychainFailure(status): "Keychain operation failed (OSStatus \(status))."
        }
    }
}

extension PlankaAPIError {
    static func from(plankaCode: String) -> PlankaAPIError? {
        switch plankaCode {
        case "E_UNAUTHORIZED": .unauthorized
        case "E_FORBIDDEN": .forbidden
        case "E_NOT_FOUND": .notFound
        case "E_CONFLICT": .conflict
        case "E_MISSING_OR_INVALID_PARAMS": .invalidParams
        default: nil
        }
    }

    /// For a refusal that carries no PLANKA error code.
    static func from(statusCode: Int) -> PlankaAPIError {
        switch statusCode {
        case 401: .unauthorized
        case 403: .forbidden
        case 404: .notFound
        case 409: .conflict
        case 422: .invalidParams
        default: .serverError(statusCode)
        }
    }
}
