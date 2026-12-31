import Foundation

public struct User: Codable, Identifiable, Sendable {
    public let id: String
    public let email: String?
    public let role: String
    public let name: String
    public let username: String?
    public let avatar: AnyCodable?
    public let gravatarUrl: String?
    public let phone: String?
    public let organization: String?
    public let language: String?
    public let apiKeyPrefix: String?
    public let subscribeToOwnCards: Bool?
    public let subscribeToCardWhenCommenting: Bool?
    public let turnOffRecentCardHighlighting: Bool?
    public let enableFavoritesByDefault: Bool?
    public let defaultEditorMode: String?
    public let defaultHomeView: String?
    public let defaultProjectsOrder: String?
    public let isSsoUser: Bool?
    public let isDeactivated: Bool
    public let isDefaultAdmin: Bool?
    /// Fields the server refuses to change on this account, sent for the current user only.
    /// Undocumented in `planka-openapi.json`.
    public let lockedFieldNames: [String]?
    public let createdAt: Date?
    public let updatedAt: Date?
}

public extension User {
    /// The square rendition of the user's photo exactly as the server sent it, or `nil`
    /// when they have none. Load it with `PlankaClient.avatarData(rawURL:)`.
    var avatarURL: String? {
        guard let avatar = avatar?.value as? [String: AnyCodable] else { return nil }
        let thumbnails = avatar["thumbnailUrls"]?.value as? [String: AnyCodable]
        return (thumbnails?["cover180"] ?? avatar["url"])?.value as? String
    }

    /// Whether the user may create projects.
    var canCreateProjects: Bool { ["admin", "projectOwner"].contains(role) }

    /// Whether the account's name, username, email or password is managed elsewhere: by the
    /// identity provider for an SSO account, by the server's settings for the default admin.
    func isLocked(_ field: AccountField) -> Bool {
        if let lockedFieldNames { return lockedFieldNames.contains(field.rawValue) }
        return isSsoUser == true || isDefaultAdmin == true
    }

    enum AccountField: String, Sendable {
        case name, username, email, password
    }
}
