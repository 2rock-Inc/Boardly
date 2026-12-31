import BoardlyKit
import PhotosUI
import SwiftUI
import UIKit

/// Edit the signed-in user's photo, name, username, email and password (design 13quinquies).
struct AccountView: View {
    @State private var viewModel: AccountViewModel
    @State private var photoItem: PhotosPickerItem?
    @State private var showPasswordSheet = false
    @Environment(\.dismiss) private var dismiss

    init(viewModel: AccountViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                photo

                if let error = viewModel.error, !showPasswordSheet {
                    Text(verbatim: error)
                        .font(.boardlyCallout)
                        .foregroundStyle(Color.boardlyDestructive)
                }

                section("Identity") {
                    field("Full Name", text: $viewModel.name, locked: viewModel.user.isLocked(.name))
                        .textContentType(.name)
                    BoardlyRowDivider()
                    field("Username", text: $viewModel.username, locked: viewModel.user.isLocked(.username), font: .mono(15))
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                section("Sign-In") {
                    field("Email", text: $viewModel.email, locked: viewModel.user.isLocked(.email))
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !viewModel.user.isLocked(.password) {
                        BoardlyRowDivider()
                        passwordRow
                    }
                }

                if viewModel.needsPassword {
                    VStack(alignment: .leading, spacing: 9) {
                        BoardlyFieldLabel("Current Password")
                        SecureField("Needed to change your username or email", text: $viewModel.currentPassword)
                            .textContentType(.password)
                            .boardlyField()
                    }
                }

                Button {
                    Task { if await viewModel.save() { dismiss() } }
                } label: {
                    if viewModel.isSaving { ProgressView().tint(.white) } else { Text("Save") }
                }
                .buttonStyle(.boardlyPrimary)
                .disabled(!viewModel.canSave)
                .opacity(viewModel.canSave ? 1 : 0.5)

                if viewModel.hasLockedFields {
                    Text("Some details are managed by your server or its sign-in provider and can’t be changed here.")
                        .font(.boardlyCallout)
                        .foregroundStyle(Color.boardlyTextTertiary)
                }
            }
            .padding(18)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.boardlyBackground.ignoresSafeArea())
        .navigationTitle("Edit Account")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .sheet(isPresented: $showPasswordSheet, onDismiss: { viewModel.error = nil }) {
            ChangePasswordSheet(viewModel: viewModel)
        }
        .task(id: photoItem) {
            guard let item = photoItem else { return }
            if let data = try? await item.loadTransferable(type: Data.self),
               let jpeg = UIImage(data: data)?.avatarJPEG()
            {
                await viewModel.setPhoto(jpeg: jpeg)
            } else if !Task.isCancelled {
                viewModel.error = String(localized: "Unreadable image.")
            }
            // Last: it restarts this task, which would cancel the upload.
            photoItem = nil
        }
    }

    private var photo: some View {
        VStack(spacing: 12) {
            PhotosPicker(selection: $photoItem, matching: .images) {
                AvatarView(name: viewModel.user.name, photo: viewModel.user.avatarURL, size: 88, bordered: false)
                    .overlay {
                        if viewModel.isUpdatingPhoto {
                            Circle().fill(.black.opacity(0.35))
                            ProgressView().tint(.white)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) { CameraBadge(size: 30) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Change Photo")

            HStack(spacing: 16) {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Text("Change Photo").foregroundStyle(Color.accentColor)
                }
                if viewModel.user.avatarURL != nil {
                    Button { Task { await viewModel.removePhoto() } } label: {
                        Text("Remove").foregroundStyle(Color.boardlyDestructive)
                    }
                }
            }
            .buttonStyle(.plain)
            .font(.sans(14, .bold))
        }
        .disabled(viewModel.isUpdatingPhoto)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    private func section(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            BoardlyFieldLabel(title).padding(.horizontal, 4)
            VStack(spacing: 0, content: content).boardlyCard(padding: 0)
        }
    }

    private func field(
        _ title: LocalizedStringKey,
        text: Binding<String>,
        locked: Bool,
        font: Font = .sans(16)) -> some View
    {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.sans(12, .semibold, relativeTo: .caption))
                .foregroundStyle(Color.boardlyMuted)
                .accessibilityHidden(true)
            TextField(title, text: text)
                .font(font)
                .foregroundStyle(locked ? Color.boardlyTextTertiary : Color.boardlyInk)
                .disabled(locked)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 11)
    }

    private var passwordRow: some View {
        Button { showPasswordSheet = true } label: {
            HStack(spacing: 12) {
                Text("Password")
                    .font(.sans(15, .medium))
                    .foregroundStyle(Color.boardlyInk)
                Spacer(minLength: 0)
                Text(verbatim: "••••••••")
                    .foregroundStyle(Color.boardlyTextTertiary)
                    .accessibilityHidden(true)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.boardlyTextTertiary)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The small camera on an avatar that can be changed.
struct CameraBadge: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "camera.fill")
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(Color.boardlyOnAccent)
            .frame(width: size, height: size)
            .background(Color.accentColor, in: Circle())
            .overlay(Circle().stroke(Color.boardlyBackground, lineWidth: 2.5))
            .accessibilityHidden(true)
    }
}

private struct ChangePasswordSheet: View {
    let viewModel: AccountViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var current = ""
    @State private var new = ""
    @State private var confirmation = ""

    private var mismatch: Bool { !confirmation.isEmpty && confirmation != new }
    private var canSave: Bool { !current.isEmpty && !new.isEmpty && new == confirmation && !viewModel.isSaving }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Change Password", doneLabel: "Save", onCancel: { dismiss() }, onDone: {
                guard canSave else { return }
                Task { if await viewModel.changePassword(to: new, currentPassword: current) { dismiss() } }
            })
            .disabled(viewModel.isSaving)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let error = viewModel.error {
                        Text(verbatim: error).font(.boardlyCallout).foregroundStyle(Color.boardlyDestructive)
                    }
                    SecureField("Current Password", text: $current)
                        .textContentType(.password)
                        .boardlyField()
                    SecureField("New Password", text: $new)
                        .textContentType(.newPassword)
                        .boardlyField()
                    SecureField("Confirm New Password", text: $confirmation)
                        .textContentType(.newPassword)
                        .boardlyField()
                    if mismatch {
                        Text("The two passwords don’t match.")
                            .font(.boardlyCallout)
                            .foregroundStyle(Color.boardlyDestructive)
                    }
                    Text("Your other devices will have to sign in again.")
                        .font(.boardlyCallout)
                        .foregroundStyle(Color.boardlyTextTertiary)
                }
                .padding(20)
            }
        }
        .background(Color.boardlyBackground)
        .interactiveDismissDisabled(viewModel.isSaving)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(26)
    }
}

private extension UIImage {
    /// A JPEG small enough to upload quickly. Photos are often HEIC, which PLANKA may not read.
    func avatarJPEG(maxSide: CGFloat = 1024) -> Data? {
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format)
            .jpegData(withCompressionQuality: 0.85) { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
