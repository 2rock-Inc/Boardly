import BoardlyKit
import SwiftUI

/// Renders Markdown written by users (server data, never localized) with the app's
/// type: headings, lists, checkboxes, quotes, code, tables and inline styles.
struct MarkdownText: View {
    private let blocks: [MarkdownBlock]
    private let size: CGFloat

    init(_ source: String, size: CGFloat = 14) {
        blocks = MarkdownBlock.parse(source)
        self.size = size
    }

    var body: some View {
        MarkdownBlocksView(blocks: blocks, size: size)
    }
}

private struct MarkdownBlocksView: View {
    let blocks: [MarkdownBlock]
    let size: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                blockView(block)
                    .padding(.top, index == 0 ? 0 : spacing(before: block, after: blocks[index - 1]))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func spacing(before block: MarkdownBlock, after previous: MarkdownBlock) -> CGFloat {
        switch (previous, block) {
        case (.listItem, .listItem): 5
        case (_, .heading): 16
        case (.heading, _): 6
        default: 10
        }
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case let .heading(level, text):
            inline(text, size: size + [6, 4, 2][min(level, 3) - 1], weight: .bold)
                .accessibilityAddTraits(.isHeader)
        case let .paragraph(text):
            inline(text)
        case let .listItem(marker, depth, text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                markerView(marker)
                inline(text)
            }
            .padding(.leading, CGFloat(min(depth, 5)) * 18)
        case let .quote(quoted):
            // Type-erased: a quote holds blocks, so the view type would be recursive.
            AnyView(MarkdownBlocksView(blocks: quoted, size: size))
                .foregroundStyle(Color.boardlyTextSecondary)
                .padding(.leading, 12)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1.5).fill(Color.boardlyEmptyRing).frame(width: 3)
                }
        case let .code(code):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(verbatim: code)
                    .font(.mono(size - 1.5, relativeTo: .body))
                    .lineSpacing(3)
                    .fixedSize()
                    .padding(12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.boardlyNeutralFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        case let .table(header, rows):
            tableView(header: header, rows: rows)
        case .rule:
            Rectangle().fill(Color.boardlySeparator).frame(height: 1)
        }
    }

    @ViewBuilder
    private func markerView(_ marker: MarkdownBlock.Marker) -> some View {
        switch marker {
        case .bullet:
            Text(verbatim: "•")
                .font(.sans(size, .bold))
                .foregroundStyle(Color.boardlyTextTertiary)
                .accessibilityHidden(true)
        case let .number(number):
            Text(verbatim: "\(number).")
                .font(.sans(size, .semibold))
                .foregroundStyle(Color.boardlyTextSecondary)
        case let .task(isDone):
            Image(systemName: isDone ? "checkmark.square.fill" : "square")
                .font(.system(size: size))
                .foregroundStyle(isDone ? Color.accentColor : Color.boardlyTextTertiary)
                .accessibilityLabel(isDone ? Text("Completed") : Text("Not completed"))
        }
    }

    private func tableView(header: [String], rows: [[String]]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 8) {
                GridRow {
                    ForEach(Array(header.enumerated()), id: \.offset) { cell($0.element, weight: .bold) }
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { row in
                    Rectangle().fill(Color.boardlySeparator).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        ForEach(Array(row.element.enumerated()), id: \.offset) { cell($0.element, weight: .regular) }
                    }
                }
            }
        }
    }

    private func cell(_ text: String, weight: Font.Weight) -> some View {
        Text(MarkdownInline.attributed(text, size: size - 1, weight: weight))
            .frame(maxWidth: 220, alignment: .leading)
    }

    private func inline(_ text: String, size: CGFloat? = nil, weight: Font.Weight = .regular) -> some View {
        Text(MarkdownInline.attributed(text, size: size ?? self.size, weight: weight))
            .lineSpacing(5)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .tint(.accentColor)
    }
}

/// Inline Markdown to a styled `AttributedString`.
enum MarkdownInline {
    /// Schemes a link written by another user may open.
    private static let allowedSchemes: Set<String> = ["http", "https", "mailto", "tel"]

    static func attributed(_ source: String, size: CGFloat, weight: Font.Weight = .regular) -> AttributedString {
        let text = plainMentions(source)
        var result = (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
        result.font = Font.sans(size, weight)

        for run in result.runs {
            let intent = run.inlinePresentationIntent ?? []
            if intent.contains(.code) {
                result[run.range].font = Font.mono(size - 1, relativeTo: .body)
                result[run.range].backgroundColor = Color.boardlyNeutralFill
            } else if !intent.isDisjoint(with: [.stronglyEmphasized, .emphasized]) {
                let font = Font.sans(size, intent.contains(.stronglyEmphasized) ? .bold : weight)
                result[run.range].font = intent.contains(.emphasized) ? font.italic() : font
            }
            if let link = run.link, !allowedSchemes.contains(link.scheme?.lowercased() ?? "") {
                result[run.range].link = nil
            }
        }
        linkBareURLs(in: &result)
        return result
    }

    /// PLANKA stores a mention as `@[name](userId)`, which would read as a dead link.
    private static func plainMentions(_ source: String) -> String {
        source.replacingOccurrences(
            of: #"@\[([^\]\n]+)\]\([^)\n]*\)"#, with: "**@$1**", options: .regularExpression)
    }

    private static func linkBareURLs(in text: inout AttributedString) {
        let plain = String(text.characters)
        guard plain.contains("://"),
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        else { return }
        for match in detector.matches(in: plain, range: NSRange(plain.startIndex..., in: plain)) {
            guard let url = match.url, allowedSchemes.contains(url.scheme?.lowercased() ?? ""),
                  let stringRange = Range(match.range, in: plain),
                  let range = Range(stringRange, in: text),
                  text[range].runs.allSatisfy({
                      $0.link == nil && $0.inlinePresentationIntent?.contains(.code) != true
                  })
            else { continue }
            text[range].link = url
        }
    }
}
