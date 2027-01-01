import BoardlyKit
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// Downloads a file attachment, then hands it to Quick Look.
@Observable
@MainActor
final class AttachmentPreviewModel {
    /// The attachment being downloaded.
    private(set) var loadingID: String?
    /// The local copy on screen. Quick Look sets it back to nil when it closes.
    var previewURL: URL?
    var error: String?

    private var download: Task<Void, Never>?
    /// This screen's copies. They go away with it, so nothing outlives a sign-out or a
    /// change of server.
    private let directory = FileManager.default.temporaryDirectory
        .appending(path: "attachment-preview-\(UUID().uuidString)", directoryHint: .isDirectory)

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Starts opening `attachment`, in place of any other. A second tap cancels.
    func toggle(_ attachment: Attachment, from boardVM: BoardViewModel) {
        let isCancelling = loadingID == attachment.id
        cancel()
        guard !isCancelling else { return }
        loadingID = attachment.id
        download = Task { await open(attachment, from: boardVM) }
    }

    func open(_ attachment: Attachment, from boardVM: BoardViewModel) async {
        loadingID = attachment.id
        do {
            let file = try await boardVM.downloadAttachment(attachment, to: directory)
            // Cancelled: `loadingID` may already belong to the next download.
            guard !Task.isCancelled else { return }
            previewURL = file
        } catch {
            guard !Task.isCancelled else { return }
            self.error = localizedErrorMessage(error)
        }
        loadingID = nil
    }

    func cancel() {
        download?.cancel()
        download = nil
        loadingID = nil
    }
}

extension View {
    /// Shows the file `model` opened, full screen, or why it couldn't be opened.
    func attachmentPreview(_ model: AttachmentPreviewModel) -> some View {
        modifier(AttachmentPreviewModifier(model: model))
    }
}

private struct AttachmentPreviewModifier: ViewModifier {
    @Bindable var model: AttachmentPreviewModel

    func body(content: Content) -> some View {
        content
            .quickLookPreview($model.previewURL)
            .alert("Couldn’t open the attachment", isPresented: Binding(
                get: { model.error != nil },
                set: { if !$0 { model.error = nil } }))
            {
                Button("OK", role: .cancel) {}
            } message: {
                Text(verbatim: model.error ?? "")
            }
            .onDisappear { model.cancel() }
    }
}

/// One attachment: tapping it previews a file in the app, or opens a link in the browser.
struct AttachmentRow: View {
    let attachment: Attachment
    let boardVM: BoardViewModel
    let preview: AttachmentPreviewModel

    @Environment(\.openURL) private var openURL
    @State private var thumbnail: UIImage?

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                icon
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: attachment.name)
                        .font(.boardlyCallout)
                        .foregroundStyle(Color.boardlyInk)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    detail
                        .font(.sans(12, relativeTo: .caption))
                        .foregroundStyle(Color.boardlyTextSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if preview.loadingID == attachment.id {
                    ProgressView()
                } else {
                    Image(systemName: attachment.isLink ? "arrow.up.right" : "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.boardlyTextTertiary)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .task(id: attachment.id) {
            thumbnail = await boardVM.loadThumbnail(of: attachment).flatMap(UIImage.init(data:))
        }
    }

    private var icon: some View {
        Color.boardlySurfaceSecondary
            .frame(width: 40, height: 40)
            .overlay {
                if let thumbnail {
                    Image(uiImage: thumbnail).resizable().scaledToFill()
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var detail: some View {
        if attachment.isLink {
            if let host = attachment.webURL?.host() { Text(verbatim: host) }
        } else if let size = attachment.byteCount {
            Text(Int64(size), format: .byteCount(style: .file))
        }
    }

    private var symbol: String {
        if attachment.isLink { return "link" }
        guard let type = attachment.contentType else { return "paperclip" }
        return Self.symbols.first { type.conforms(to: $0.0) }?.1 ?? "paperclip"
    }

    /// First match wins: a spreadsheet may also be an archive, or text for a CSV.
    private static let symbols: [(UTType, String)] = [
        (.image, "photo"),
        (.pdf, "doc.richtext"),
        (.movie, "film"),
        (.audio, "waveform"),
        (.spreadsheet, "tablecells"),
        (.presentation, "rectangle.on.rectangle"),
        (.text, "doc.text"),
        (.archive, "doc.zipper"),
    ]

    private func open() {
        guard attachment.isLink else { return preview.toggle(attachment, from: boardVM) }
        if let url = attachment.webURL {
            openURL(url)
        } else {
            preview.error = String(localized: "This link can’t be opened.")
        }
    }
}
