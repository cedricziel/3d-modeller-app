import Foundation
import Testing

@testable import SwiftUIAssistant

private func fail(_ message: String, at location: SourceLocation = #_sourceLocation) {
    Issue.record(Comment(rawValue: message), sourceLocation: location)
}

@Suite("MarkdownBlock parsing")
struct MarkdownBlockTests {
    private func plain(_ text: AttributedString) -> String { String(text.characters) }

    @Test("A plain paragraph is one paragraph block")
    func paragraph() {
        let blocks = MarkdownBlock.parse("Hello **bold** world")
        #expect(blocks.count == 1)
        guard case .paragraph(let text) = blocks[0] else { return fail("not a paragraph: \(blocks)") }
        #expect(plain(text) == "Hello bold world")
        #expect(text.runs.contains { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true })
    }

    @Test("Empty and whitespace-only input yields no blocks")
    func empty() {
        #expect(MarkdownBlock.parse("").isEmpty)
        #expect(MarkdownBlock.parse("  \n ").isEmpty)
    }

    @Test("Single newlines inside a paragraph stay line breaks")
    func softBreaks() {
        let blocks = MarkdownBlock.parse("Line 1\nLine 2")
        guard case .paragraph(let text) = blocks.first else { return fail("not a paragraph: \(blocks)") }
        #expect(plain(text) == "Line 1\nLine 2")
    }

    @Test("Headings carry their level")
    func headings() {
        let blocks = MarkdownBlock.parse("# One\n\n### Three")
        #expect(blocks.count == 2)
        guard case .heading(let l1, let t1) = blocks[0], case .heading(let l3, let t3) = blocks[1] else {
            return fail("not headings: \(blocks)")
        }
        #expect(l1 == 1 && plain(t1) == "One")
        #expect(l3 == 3 && plain(t3) == "Three")
    }

    @Test("Fenced code keeps its text, blank lines and language")
    func codeBlock() {
        let blocks = MarkdownBlock.parse("```swift\nlet x = 1\n\nlet y = 2\n```\n\nafter")
        #expect(blocks.count == 2)
        guard case .code(let language, let code) = blocks[0] else { return fail("not code: \(blocks)") }
        #expect(language == "swift")
        #expect(code == "let x = 1\n\nlet y = 2")
        guard case .paragraph = blocks[1] else { return fail("not a paragraph: \(blocks)") }
    }

    @Test("A fence without a language has no language")
    func codeBlockWithoutLanguage() {
        guard case .code(let language, let code) = MarkdownBlock.parse("```\nplain\n```").first else {
            return fail("not code")
        }
        #expect(language == nil)
        #expect(code == "plain")
    }

    @Test("Bullet lists keep their items")
    func bulletList() {
        let blocks = MarkdownBlock.parse("- one\n- two **b**\n- three")
        guard case .list(let ordered, let items) = blocks.first else { return fail("not a list: \(blocks)") }
        #expect(!ordered)
        #expect(items.count == 3)
        guard case .paragraph(let second) = items[1].blocks.first else { return fail("no paragraph") }
        #expect(plain(second) == "two b")
    }

    @Test("Numbered lists number their items")
    func numberedList() {
        let blocks = MarkdownBlock.parse("1. first\n2. second")
        guard case .list(let ordered, let items) = blocks.first else { return fail("not a list: \(blocks)") }
        #expect(ordered)
        #expect(items.map(\.number) == [1, 2])
    }

    @Test("Nested lists sit inside their parent item, whatever the marker")
    func nestedLists() {
        let markdown = "- parent\n  1. child a\n  2. child b\n- sibling"
        let blocks = MarkdownBlock.parse(markdown)
        #expect(blocks.count == 1)
        guard case .list(false, let items) = blocks[0] else { return fail("not a bullet list: \(blocks)") }
        #expect(items.count == 2)
        #expect(items[0].blocks.count == 2)
        guard case .list(true, let children) = items[0].blocks[1] else {
            return fail("no nested numbered list: \(items[0].blocks)")
        }
        #expect(children.count == 2)
        #expect(plain(inline(children[1])) == "child b")
    }

    @Test("Block quotes hold blocks")
    func blockQuote() {
        let blocks = MarkdownBlock.parse("> quoted\n> text\n\nplain")
        #expect(blocks.count == 2)
        guard case .quote(let inner) = blocks[0], case .paragraph(let text) = inner.first else {
            return fail("not a quote: \(blocks)")
        }
        #expect(plain(text) == "quoted\ntext")
    }

    @Test("Thematic breaks become rules")
    func rule() {
        let blocks = MarkdownBlock.parse("above\n\n---\n\nbelow")
        #expect(blocks.count == 3)
        guard case .rule = blocks[1] else { return fail("not a rule: \(blocks)") }
    }

    @Test("Tables keep header, rows, alignment and inline code")
    func table() {
        let markdown = "| Name | Size |\n|:--|--:|\n| `Plate` | 12 |\n| Rod | **3** |"
        let blocks = MarkdownBlock.parse(markdown)
        #expect(blocks.count == 1)
        guard case .table(let table) = blocks[0] else { return fail("not a table: \(blocks)") }
        #expect(table.alignments == [.leading, .trailing])
        #expect(table.header.map(plain) == ["Name", "Size"])
        #expect(table.rows.count == 2)
        #expect(table.rows[0].map(plain) == ["Plate", "12"])
        #expect(table.rows[0][0].runs.contains { $0.inlinePresentationIntent?.contains(.code) == true })
        #expect(table.rows[1].map(plain) == ["Rod", "3"])
    }

    @Test("A row with fewer cells than the header is padded")
    func shortRowIsPadded() {
        guard case .table(let table) = MarkdownBlock.parse("| a | b |\n|---|---|\n| 1 |").first else {
            return fail("not a table")
        }
        #expect(table.rows.count == 1)
        #expect(table.rows[0].map(plain) == ["1", ""])
    }

    @Test("Links stay links")
    func link() {
        guard case .paragraph(let text) = MarkdownBlock.parse("see [docs](https://example.com)").first else {
            return fail("not a paragraph")
        }
        #expect(text.runs.contains { $0.link == URL(string: "https://example.com") })
    }

    @Test("Mixed content keeps its order")
    func mixed() {
        let markdown = "# T\n\nintro\n\n- a\n\n| x |\n|---|\n| 1 |\n\n```\ncode\n```"
        let kinds = MarkdownBlock.parse(markdown).map { block -> String in
            switch block {
            case .heading: "heading"
            case .paragraph: "paragraph"
            case .list: "list"
            case .table: "table"
            case .code: "code"
            case .quote: "quote"
            case .rule: "rule"
            }
        }
        #expect(kinds == ["heading", "paragraph", "list", "table", "code"])
    }

    // MARK: Streaming prefixes

    @Test("An unclosed fence renders as code so far")
    func unclosedFence() {
        let blocks = MarkdownBlock.parse("Here:\n\n```swift\nlet x = 1\nlet y")
        #expect(blocks.count == 2)
        guard case .code(let language, let code) = blocks[1] else { return fail("not code: \(blocks)") }
        #expect(language == "swift")
        #expect(code == "let x = 1\nlet y")
    }

    @Test("A table cut after its header is a table, before its delimiter a paragraph")
    func halfTable() {
        let header = MarkdownBlock.parse("| a | b |\n|---|---|")
        guard case .table(let table) = header.first else { return fail("not a table: \(header)") }
        #expect(table.header.map(plain) == ["a", "b"])
        #expect(table.rows.isEmpty)

        let cut = MarkdownBlock.parse("| a | b |\n|---")
        #expect(!cut.isEmpty)
    }

    @Test("Every prefix of a rich reply parses without crashing")
    func everyPrefix() {
        let markdown = """
            # Result

            The part has **3 features**:

            1. `Box1` — a box
               - nested `a | b`
            2. `Hole1`

            > note

            | Feature | Status |
            |---|---|
            | `Box1` | ok |

            ```swift
            let x = 1
            ```

            ---

            done
            """
        for end in markdown.indices {
            _ = MarkdownBlock.parse(String(markdown[..<end]))
        }
        #expect(!MarkdownBlock.parse(markdown).isEmpty)
    }

    private func inline(_ item: MarkdownListItem) -> AttributedString {
        guard case .paragraph(let text) = item.blocks.first else { return AttributedString() }
        return text
    }
}
