import Foundation

/// Partial update for `PATCH /users/{id}` — the current user's name, photo and
/// preferences. Only the set fields are sent. Values are the PLANKA enums:
/// `defaultHomeView` ∈ {gridProjects, groupedProjects};
/// `defaultEditorMode` ∈ {wysiwyg, markup};
/// `defaultProjectsOrder` ∈ {byDefault, alphabetically, byCreationTime}.
///
/// Username, email and password each have their own endpoint, see `PlankaClient`.
public struct UserPatch: Encodable, Sendable {
    public var name: String?
    public var defaultHomeView: String?
    public var defaultEditorMode: String?
    public var defaultProjectsOrder: String?
    /// When `true`, the patch sends `avatar: null` to remove the photo.
    public var removeAvatar: Bool

    public init(
        name: String? = nil,
        defaultHomeView: String? = nil,
        defaultEditorMode: String? = nil,
        defaultProjectsOrder: String? = nil,
        removeAvatar: Bool = false)
    {
        self.name = name
        self.defaultHomeView = defaultHomeView
        self.defaultEditorMode = defaultEditorMode
        self.defaultProjectsOrder = defaultProjectsOrder
        self.removeAvatar = removeAvatar
    }

    private enum CodingKeys: String, CodingKey {
        case name, defaultHomeView, defaultEditorMode, defaultProjectsOrder, avatar
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encodeIfPresent(defaultHomeView, forKey: .defaultHomeView)
        try c.encodeIfPresent(defaultEditorMode, forKey: .defaultEditorMode)
        try c.encodeIfPresent(defaultProjectsOrder, forKey: .defaultProjectsOrder)
        if removeAvatar { try c.encodeNil(forKey: .avatar) }
    }
}
