import Foundation
import UniformTypeIdentifiers

/// Typed access to `data`, whose shape depends on `type`.
///
/// Files carry `url`, `mimeType`, `size` and, for images, `thumbnailUrls`. Links carry
/// `url`. Every field is optional: instances differ, and a missing one must not hide the
/// attachment.
public extension Attachment {
    var isLink: Bool { type == "link" }

    /// `url` exactly as the server sent it.
    var rawURL: String? { fields["url"]?.value as? String }

    /// Where a link attachment leads. Web addresses only: the text comes from whoever
    /// added the link, and must not be able to open another app through its URL scheme.
    var webURL: URL? {
        guard isLink, let url = rawURL.flatMap(URL.init(string:)),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme)
        else { return nil }
        return url
    }

    /// Detected by the server from the bytes, so absent for plain text formats.
    var mimeType: String? { fields["mimeType"]?.value as? String }

    var byteCount: Int? { fields["size"]?.value as? Int }

    /// Small and medium renditions PLANKA makes of the images it can read.
    var smallThumbnailRawURL: String? { thumbnails["outside360"]?.value as? String }
    var mediumThumbnailRawURL: String? { thumbnails["outside720"]?.value as? String }

    /// What kind of file this is, from its extension or else from its MIME type.
    var contentType: UTType? {
        UTType(filenameExtension: (fileName as NSString).pathExtension)
            ?? mimeType.flatMap { UTType(mimeType: $0) }
    }

    /// A safe name for a local copy. An attachment can be renamed freely on PLANKA, so the
    /// extension, which is how iOS picks a viewer, comes from the stored file.
    var fileName: String {
        let storedName = (rawURL ?? "").split(separator: "/").last.map(String.init) ?? ""
        var fileExtension = (storedName as NSString).pathExtension
        if fileExtension.isEmpty, (name as NSString).pathExtension.isEmpty {
            fileExtension = mimeType.flatMap { UTType(mimeType: $0)?.preferredFilenameExtension } ?? ""
        }

        var base = name
        if !fileExtension.isEmpty, (name as NSString).pathExtension.lowercased() == fileExtension.lowercased() {
            base = (name as NSString).deletingPathExtension
        } else if fileExtension.isEmpty {
            fileExtension = (name as NSString).pathExtension
            base = (name as NSString).deletingPathExtension
        }

        let forbidden = CharacterSet(charactersIn: "/\\:").union(.controlCharacters)
        func safe(_ text: String) -> String { text.components(separatedBy: forbidden).joined(separator: "-") }
        // File systems cap names at 255 bytes. A leading dot would hide the file.
        base = String(safe(base).drop { $0 == "." }.prefix(60))
        if base.isEmpty { base = "attachment" }
        return fileExtension.isEmpty ? base : "\(base).\(safe(fileExtension).prefix(12))"
    }

    private var fields: [String: AnyCodable] { data.value as? [String: AnyCodable] ?? [:] }
    private var thumbnails: [String: AnyCodable] { fields["thumbnailUrls"]?.value as? [String: AnyCodable] ?? [:] }
}
