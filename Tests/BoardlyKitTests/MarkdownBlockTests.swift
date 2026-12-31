import XCTest
@testable import BoardlyKit

final class MarkdownBlockTests: XCTestCase {
    func testParagraphsKeepInlineSyntaxAndLineBreaks() {
        XCTAssertEqual(
            MarkdownBlock.parse("**Qui :** `depot`\nligne 2\r\n\r\nSuite"),
            [.paragraph("**Qui :** `depot`\nligne 2"), .paragraph("Suite")])
    }

    func testBoldAtLineStartIsNotAList() {
        XCTAssertEqual(MarkdownBlock.parse("**Bold** text"), [.paragraph("**Bold** text")])
    }

    func testHeadings() {
        XCTAssertEqual(
            MarkdownBlock.parse("# One\n### Three ##\nTitle\n---\n#nope"),
            [
                .heading(level: 1, text: "One"),
                .heading(level: 3, text: "Three"),
                .heading(level: 2, text: "Title"),
                .paragraph("#nope"),
            ])
    }

    func testNestedListsNumbersAndTasks() {
        XCTAssertEqual(
            MarkdownBlock.parse("- a\n  - b\n    more\n- c\n\n3. d\n- [x] done\n- [ ] todo"),
            [
                .listItem(marker: .bullet, depth: 0, text: "a"),
                .listItem(marker: .bullet, depth: 1, text: "b\nmore"),
                .listItem(marker: .bullet, depth: 0, text: "c"),
                .listItem(marker: .number(3), depth: 0, text: "d"),
                .listItem(marker: .task(isDone: true), depth: 0, text: "done"),
                .listItem(marker: .task(isDone: false), depth: 0, text: "todo"),
            ])
    }

    func testTextAfterABlankLineLeavesTheList() {
        XCTAssertEqual(
            MarkdownBlock.parse("- a\n\nafter"),
            [.listItem(marker: .bullet, depth: 0, text: "a"), .paragraph("after")])
    }

    func testCodeFenceIsLeftUntouched() {
        XCTAssertEqual(
            MarkdownBlock.parse("```swift\n# not a title\n  - x\n```\nend"),
            [.code("# not a title\n  - x"), .paragraph("end")])
        XCTAssertEqual(MarkdownBlock.parse("```\nunclosed"), [.code("unclosed")])
    }

    func testQuoteAndRule() {
        XCTAssertEqual(
            MarkdownBlock.parse("> a\n> - b\n\n***"),
            [.quote([.paragraph("a"), .listItem(marker: .bullet, depth: 0, text: "b")]), .rule])
    }

    func testTable() {
        XCTAssertEqual(
            MarkdownBlock.parse("| A | B |\n|---|:-:|\n| 1 | x \\| y |\n| 2 |"),
            [.table(header: ["A", "B"], rows: [["1", "x | y"], ["2", ""]])])
        XCTAssertEqual(MarkdownBlock.parse("a | b"), [.paragraph("a | b")])
    }

    func testDeeplyNestedQuotesTerminate() {
        XCTAssertEqual(MarkdownBlock.parse(String(repeating: ">", count: 50000)).count, 1)
    }

    func testEmpty() {
        XCTAssertEqual(MarkdownBlock.parse(" \n\n"), [])
    }
}
