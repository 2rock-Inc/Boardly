import BoardlyKit
import Foundation

/// Edits the signed-in user's own account. PLANKA updates the name, the username, the
/// email, the password and the photo separately, so each can fail on its own.
@Observable
@MainActor
final class AccountViewModel {
    var name: String
    var username: String
    var email: String
    /// Asked for only when the username or the email changes.
    var currentPassword = ""
    private(set) var user: User
    private(set) var isSaving = false
    private(set) var isUpdatingPhoto = false
    var error: String?

    private let client: PlankaClient
    private let onChange: (User) -> Void

    init(client: PlankaClient, user: User, onChange: @escaping (User) -> Void = { _ in }) {
        self.client = client
        self.user = user
        self.onChange = onChange
        name = user.name
        username = user.username ?? ""
        email = user.email ?? ""
    }

    // MARK: - Name, username and email

    private var newName: String? { changed(name, from: user.name, field: .name) }
    private var newUsername: String? { changed(username, from: user.username, field: .username) }
    private var newEmail: String? { changed(email, from: user.email, field: .email) }

    var needsPassword: Bool { newUsername != nil || newEmail != nil }

    var canSave: Bool {
        !isSaving && (newName != nil || needsPassword) && (!needsPassword || !currentPassword.isEmpty)
    }

    var hasLockedFields: Bool {
        [User.AccountField.name, .username, .email, .password].contains(where: user.isLocked)
    }

    /// Returns whether everything was saved. What was saved before a failure stays saved.
    func save() async -> Bool {
        guard canSave else { return false }
        isSaving = true
        error = nil
        defer { isSaving = false }
        do {
            if let newName { try await apply(client.updateCurrentUser(patch: UserPatch(name: newName))) }
        } catch {
            self.error = localizedErrorMessage(error)
            return false
        }
        do {
            if let newUsername {
                try await apply(client.updateCurrentUsername(newUsername, currentPassword: currentPassword))
            }
        } catch {
            self.error = message(
                for: error,
                conflict: String(localized: "This username is already taken."),
                invalid: String(localized: "Use 3 to 32 letters and digits. Single dots and underscores can separate them."))
            return false
        }
        do {
            if let newEmail {
                try await apply(client.updateCurrentEmail(newEmail, currentPassword: currentPassword))
            }
        } catch {
            self.error = message(
                for: error,
                conflict: String(localized: "This email is already used by another account."),
                invalid: String(localized: "This email address isn’t valid."))
            return false
        }
        currentPassword = ""
        return true
    }

    // MARK: - Password

    func changePassword(to password: String, currentPassword: String) async -> Bool {
        isSaving = true
        error = nil
        defer { isSaving = false }
        do {
            try await client.updateCurrentPassword(password, currentPassword: currentPassword)
            return true
        } catch {
            self.error = message(
                for: error,
                conflict: localizedErrorMessage(error),
                invalid: String(localized: "This password is too easy to guess. Try a longer one."))
            return false
        }
    }

    // MARK: - Photo

    func setPhoto(jpeg: Data) async {
        await updatePhoto { [client] in
            try await client.uploadCurrentUserAvatar(fileName: "avatar.jpg", mimeType: "image/jpeg", data: jpeg)
        }
    }

    func removePhoto() async {
        await updatePhoto { [client] in
            try await client.updateCurrentUser(patch: UserPatch(removeAvatar: true))
        }
    }

    private func updatePhoto(_ update: () async throws -> User) async {
        isUpdatingPhoto = true
        error = nil
        defer { isUpdatingPhoto = false }
        do {
            try await apply(update())
        } catch {
            self.error = localizedErrorMessage(error)
        }
    }

    // MARK: - Helpers

    private func apply(_ updated: User) {
        user = updated
        onChange(updated)
    }

    /// The trimmed value if it is set, editable and different from the saved one.
    private func changed(_ value: String, from saved: String?, field: User.AccountField) -> String? {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value != saved ?? "", !user.isLocked(field) else { return nil }
        return value
    }

    /// PLANKA answers "forbidden" to a wrong current password.
    private func message(for error: Error, conflict: String, invalid: String) -> String {
        switch error as? PlankaAPIError {
        case .forbidden: String(localized: "The current password is incorrect.")
        case .conflict: conflict
        case .invalidParams: invalid
        default: localizedErrorMessage(error)
        }
    }
}
