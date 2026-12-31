import Foundation
import Testing
@testable import Boardly

@MainActor
@Suite("MarkdownInline")
struct MarkdownInlineTests {
    private func text(_ source: String) -> String {
        String(MarkdownInline.attributed(source, size: 14).characters)
    }

    private func links(_ source: String) -> [String] {
        MarkdownInline.attributed(source, size: 14).runs.compactMap { $0.link?.absoluteString }
    }

    @Test("inline markers are interpreted, line breaks kept")
    func markers() {
        #expect(text("**Qui : Claude** — `villemont-visite`\nsuite") == "Qui : Claude — villemont-visite\nsuite")
        #expect(text("villemont_get_lang") == "villemont_get_lang")
    }

    @Test("a mention shows the name, not a link")
    func mention() {
        #expect(text("cc @[alice](123)") == "cc @alice")
        #expect(links("cc @[alice](123)").isEmpty)
    }

    @Test("only web, mail and phone links stay active")
    func linkSchemes() {
        #expect(links("[ok](https://example.com)") == ["https://example.com"])
        #expect(links("[no](boardly://do-something)").isEmpty)
    }

    @Test("bare URLs become links, except in code")
    func bareURLs() {
        #expect(links("see https://example.com/a now") == ["https://example.com/a"])
        #expect(links("`https://example.com/a`").isEmpty)
    }
}
