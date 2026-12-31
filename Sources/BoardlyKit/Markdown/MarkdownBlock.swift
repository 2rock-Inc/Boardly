import Foundation

/// The block structure of a Markdown text (descriptions, comments). Inline syntax —
/// bold, code, links — stays in the strings for `AttributedString` to interpret:
/// Foundation handles that part, but flattens blocks into a single run of text.
public indirect enum MarkdownBlock: Equatable, Sendable {
    public enum Marker: Equatable, Sendable {
        case bullet
        case number(Int)
        case task(isDone: Bool)
    }

    case heading(level: Int, text: String)
    case paragraph(String)
    /// One list entry; `depth` is its nesting level, starting at 0.
    case listItem(marker: Marker, depth: Int, text: String)
    case quote([MarkdownBlock])
    case code(String)
    case table(header: [String], rows: [[String]])
    case rule

    /// Splits `source` into blocks. Never fails: anything unrecognized is a paragraph.
    /// Line breaks inside a paragraph are kept, as PLANKA's web client does.
    public static func parse(_ source: String) -> [MarkdownBlock] {
        var parser = MarkdownBlockParser(source: source, quoteDepth: 0)
        return parser.parse()
    }
}

private struct MarkdownBlockParser {
    /// Bounds the recursion on hostile input such as thousands of `>`.
    private static let maxQuoteDepth = 6

    private let lines: [String]
    private let quoteDepth: Int
    private var index = 0
    private var blocks: [MarkdownBlock] = []
    private var paragraph: [String] = []
    /// Indentation of each open list level, outermost first.
    private var listIndents: [Int] = []

    init(source: String, quoteDepth: Int) {
        lines = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\t", with: "    ")
            .components(separatedBy: "\n")
        self.quoteDepth = quoteDepth
    }

    mutating func parse() -> [MarkdownBlock] {
        while index < lines.count {
            let line = lines[index]
            let text = line.trimmingCharacters(in: .whitespaces)
            let indent = line.prefix { $0 == " " }.count

            if text.isEmpty {
                flushParagraph()
                index += 1
            } else if let fence = Self.fence(text) {
                closeOpenBlocks()
                parseCode(fence: fence, indent: indent)
            } else if parseSetextUnderline(text) {
                index += 1
            } else if Self.isRule(text) {
                closeOpenBlocks()
                blocks.append(.rule)
                index += 1
            } else if let heading = Self.heading(text) {
                closeOpenBlocks()
                blocks.append(heading)
                index += 1
            } else if text.hasPrefix(">"), quoteDepth < Self.maxQuoteDepth {
                closeOpenBlocks()
                parseQuote()
            } else if let item = Self.listItem(text) {
                flushParagraph()
                appendListItem(item, indent: indent)
                index += 1
            } else if parseTable() {
                continue
            } else {
                appendText(text, indent: indent)
                index += 1
            }
        }
        flushParagraph()
        return blocks
    }

    // MARK: - Open blocks

    private mutating func flushParagraph() {
        guard !paragraph.isEmpty else { return }
        blocks.append(.paragraph(paragraph.joined(separator: "\n")))
        paragraph = []
    }

    private mutating func closeOpenBlocks() {
        flushParagraph()
        listIndents = []
    }

    /// Plain text continues the list item above it when it follows directly, or when it
    /// is indented; otherwise it belongs to a paragraph.
    private mutating func appendText(_ rawText: String, indent: Int) {
        // A trailing backslash is a hard line break; breaks are already kept.
        let text = rawText.hasSuffix("\\") ? String(rawText.dropLast()) : rawText
        let followsBlank = index > 0 && lines[index - 1].trimmingCharacters(in: .whitespaces).isEmpty
        if paragraph.isEmpty, !listIndents.isEmpty, !followsBlank || indent > listIndents[0],
           case let .listItem(marker, depth, itemText)? = blocks.last
        {
            let separator = itemText.isEmpty ? "" : "\n"
            blocks[blocks.count - 1] = .listItem(marker: marker, depth: depth, text: itemText + separator + text)
        } else {
            listIndents = []
            paragraph.append(text)
        }
    }

    private mutating func appendListItem(_ item: (marker: MarkdownBlock.Marker, text: String), indent: Int) {
        while let last = listIndents.last, indent < last {
            listIndents.removeLast()
        }
        // One space of drift is still the same level.
        if listIndents.isEmpty || indent > listIndents[listIndents.count - 1] + 1 {
            listIndents.append(indent)
        }
        blocks.append(.listItem(marker: item.marker, depth: listIndents.count - 1, text: item.text))
    }

    // MARK: - Multi-line blocks

    private mutating func parseCode(fence: String, indent: Int) {
        index += 1
        var code: [String] = []
        while index < lines.count {
            let line = lines[index]
            let text = line.trimmingCharacters(in: .whitespaces)
            index += 1
            if text.hasPrefix(fence), text.allSatisfy({ $0 == fence.first }) { break }
            let removable = min(indent, line.prefix { $0 == " " }.count)
            code.append(String(line.dropFirst(removable)))
        }
        blocks.append(.code(code.joined(separator: "\n")))
    }

    private mutating func parseQuote() {
        var quoted: [String] = []
        while index < lines.count {
            let text = lines[index].trimmingCharacters(in: .whitespaces)
            guard text.hasPrefix(">") else { break }
            let content = text.dropFirst()
            quoted.append(String(content.hasPrefix(" ") ? content.dropFirst() : content))
            index += 1
        }
        var parser = MarkdownBlockParser(source: quoted.joined(separator: "\n"), quoteDepth: quoteDepth + 1)
        blocks.append(.quote(parser.parse()))
    }

    /// A row of `=` or `-` right under a paragraph turns it into a heading.
    private mutating func parseSetextUnderline(_ text: String) -> Bool {
        guard !paragraph.isEmpty, let first = text.first, first == "=" || first == "-",
              text.allSatisfy({ $0 == first }) else { return false }
        blocks.append(.heading(level: first == "=" ? 1 : 2, text: paragraph.joined(separator: "\n")))
        paragraph = []
        return true
    }

    /// A header row, a `|---|---|` row, then rows as long as they hold a pipe.
    private mutating func parseTable() -> Bool {
        guard lines[index].contains("|"), index + 1 < lines.count else { return false }
        let header = Self.cells(lines[index])
        let delimiters = Self.cells(lines[index + 1])
        guard lines[index + 1].contains("|"), delimiters.count == header.count,
              delimiters.allSatisfy({ cell in
                  cell.contains("-") && cell.allSatisfy { $0 == "-" || $0 == ":" }
              })
        else { return false }
        closeOpenBlocks()
        index += 2
        var rows: [[String]] = []
        while index < lines.count, lines[index].contains("|") {
            let cells = Self.cells(lines[index]).prefix(header.count)
            rows.append(Array(cells) + Array(repeating: "", count: header.count - cells.count))
            index += 1
        }
        blocks.append(.table(header: header, rows: rows))
        return true
    }

    // MARK: - Line recognition

    private static func fence(_ text: String) -> String? {
        for character: Character in ["`", "~"] {
            let run = text.prefix { $0 == character }
            // "```code```" on one line is inline code, not a fence.
            if run.count >= 3, !text.dropFirst(run.count).contains("`") { return String(run) }
        }
        return nil
    }

    private static func isRule(_ text: String) -> Bool {
        let marks = text.filter { $0 != " " }
        guard marks.count >= 3, let first = marks.first, "-*_".contains(first) else { return false }
        return marks.allSatisfy { $0 == first }
    }

    private static func heading(_ text: String) -> MarkdownBlock? {
        let level = text.prefix { $0 == "#" }.count
        let rest = text.dropFirst(level)
        guard (1 ... 6).contains(level), rest.isEmpty || rest.hasPrefix(" ") else { return nil }
        var title = rest.trimmingCharacters(in: .whitespaces)
        // Optional closing hashes: "## Title ##".
        var trimmed = title
        while trimmed.hasSuffix("#") { trimmed.removeLast() }
        if trimmed.hasSuffix(" ") { title = trimmed.trimmingCharacters(in: .whitespaces) }
        return .heading(level: level, text: title)
    }

    private static func listItem(_ text: String) -> (marker: MarkdownBlock.Marker, text: String)? {
        if let first = text.first, "-*+".contains(first) {
            let rest = text.dropFirst()
            guard rest.isEmpty || rest.hasPrefix(" ") else { return nil }
            let content = rest.trimmingCharacters(in: .whitespaces)
            for (prefix, isDone) in [("[ ]", false), ("[x]", true), ("[X]", true)]
                where content == prefix || content.hasPrefix(prefix + " ")
            {
                return (.task(isDone: isDone), content.dropFirst(3).trimmingCharacters(in: .whitespaces))
            }
            return (.bullet, content)
        }
        let digits = text.prefix { $0.isASCII && $0.isNumber }
        let rest = text.dropFirst(digits.count)
        guard (1 ... 9).contains(digits.count), let number = Int(digits),
              rest.hasPrefix(". ") || rest.hasPrefix(") ") else { return nil }
        return (.number(number), rest.dropFirst(2).trimmingCharacters(in: .whitespaces))
    }

    /// Cells of a table row, honoring `\|`.
    private static func cells(_ line: String) -> [String] {
        let escapedPipe = "\u{0}"
        var text = line.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\|", with: escapedPipe)
        if text.hasPrefix("|") { text.removeFirst() }
        if text.hasSuffix("|") { text.removeLast() }
        return text.components(separatedBy: "|").map {
            $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: escapedPipe, with: "|")
        }
    }
}
