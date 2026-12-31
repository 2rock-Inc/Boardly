import BoardlyKit
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// Bottom-sheet to share a card (design 08ter). The link opens PLANKA's web app, so it
/// only works for people who have access to the board.
struct ShareCardSheet: View {
    let card: Card
    let payload: BoardPayload
    let url: URL?
    let onCopied: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var qrCode: UIImage?

    private var location: String {
        [payload.board.name, payload.sortedLists().first { $0.id == card.listId }?.name]
            .compactMap(\.self)
            .joined(separator: " · ")
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Share", onCancel: { dismiss() }, onDone: { dismiss() })

            ScrollView {
                VStack(spacing: 16) {
                    summary
                    if let url {
                        VStack(spacing: 0) {
                            ShareLink(item: url, subject: Text(verbatim: card.name)) {
                                row("Share…", icon: "square.and.arrow.up")
                            }
                            BoardlyRowDivider()
                            Button { copy(url.absoluteString) } label: { row("Copy Card Link", icon: "link") }
                            BoardlyRowDivider()
                            copyMarkdownButton
                        }
                        .boardlyCard(padding: 0)

                        VStack(spacing: 0) {
                            Button {
                                withAnimation { qrCode = qrCode == nil ? Self.makeQRCode(url.absoluteString) : nil }
                            } label: {
                                row("Show QR Code", icon: "qrcode")
                            }
                            if let qrCode {
                                Image(uiImage: qrCode)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 200, height: 200)
                                    // Scanners need dark on light, in both color schemes.
                                    .padding(12)
                                    .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .padding(.bottom, 16)
                                    .accessibilityLabel("QR code of the card link")
                            }
                            BoardlyRowDivider()
                            Link(destination: url) { row("Open in PLANKA (Web)", icon: "globe") }
                        }
                        .boardlyCard(padding: 0)
                    } else {
                        copyMarkdownButton.boardlyCard(padding: 0)
                    }
                }
                .buttonStyle(.plain)
                .padding(20)
            }
        }
        .background(Color.boardlyBackground)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(26)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: card.name)
                .font(.sans(14, .bold))
                .foregroundStyle(Color.boardlyInk)
                .lineLimit(2)
            Text(verbatim: location)
                .font(.sans(12, relativeTo: .caption))
                .foregroundStyle(Color.boardlyTextTertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .boardlyCard(padding: 14)
    }

    private var copyMarkdownButton: some View {
        Button { copy(payload.markdown(for: card, url: url)) } label: {
            row("Copy as Markdown", icon: "chevron.left.forwardslash.chevron.right")
        }
    }

    private func row(_ title: LocalizedStringKey, icon: String) -> some View {
        HStack(spacing: 12) {
            BoardlyIconTile(systemName: icon)
            Text(title)
                .font(.sans(15, .medium))
                .foregroundStyle(Color.boardlyInk)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }

    private func copy(_ text: String) {
        UIPasteboard.general.string = text
        onCopied()
        dismiss()
    }

    private static func makeQRCode(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent)
        else { return nil }
        return UIImage(cgImage: image)
    }
}
