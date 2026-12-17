import Foundation

/// One block of a markdown message, with its inline styling kept in `AttributedString`s.
indirect enum MarkdownBlock: Equatable {
    case paragraph(AttributedString)
    case heading(level: Int, AttributedString)
    case code(language: String?, text: String)
    case list(ordered: Bool, items: [MarkdownListItem])
    case quote([MarkdownBlock])
    case table(MarkdownTable)
    case rule
}

struct MarkdownListItem: Equatable {
    /// The item's position in a numbered list; nil in a bullet list.
    var number: Int?
    var blocks: [MarkdownBlock]
}

struct MarkdownTable: Equatable {
    enum Alignment: Equatable {
        case leading, center, trailing
    }

    var alignments: [Alignment]
    var header: [AttributedString]
    var rows: [[AttributedString]]
}

extension MarkdownBlock {
    /// Splits markdown into blocks. Any prefix of a reply parses, so a half-streamed reply renders sensibly: an
    /// unclosed fence is code so far, and a table row with missing cells is padded.
    static func parse(_ markdown: String) -> [MarkdownBlock] {
        let parsed: AttributedString
        do {
            parsed = try AttributedString(
                markdown: markdown,
                options: AttributedString.MarkdownParsingOptions(
                    interpretedSyntax: .full,
                    failurePolicy: .returnPartiallyParsedIfPossible
                )
            )
        } catch {
            return markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? [] : [.paragraph(AttributedString(markdown))]
        }

        let root = BlockNode(intent: nil)
        for run in parsed.runs {
            let path = (run.presentationIntent?.components ?? []).reversed()
            var node = root
            for component in path {
                if let last = node.children.last, last.intent?.identity == component.identity {
                    node = last
                } else {
                    let child = BlockNode(intent: component)
                    node.children.append(child)
                    node = child
                }
            }
            node.text += inlineText(of: run, in: parsed)
        }
        if !root.text.characters.isEmpty {
            root.children.insert(BlockNode(intent: nil, text: root.text), at: 0)
        }
        return blocks(of: root.children)
    }

    /// A run's text with the parser's line breaks turned into real ones, as chat replies expect.
    private static func inlineText(of run: AttributedString.Runs.Run, in text: AttributedString) -> AttributedString {
        var piece = AttributedString(text[run.range])
        piece.presentationIntent = nil
        if let inline = run.inlinePresentationIntent, !inline.isDisjoint(with: [.softBreak, .lineBreak]) {
            piece = AttributedString("\n")
        }
        return piece
    }

    private static func blocks(of nodes: [BlockNode]) -> [MarkdownBlock] {
        nodes.compactMap(block(of:))
    }

    private static func block(of node: BlockNode) -> MarkdownBlock? {
        guard let kind = node.intent?.kind else {
            return node.text.characters.isEmpty ? nil : .paragraph(node.text)
        }
        switch kind {
        case .paragraph:
            return .paragraph(node.text)
        case .header(let level):
            return .heading(level: level, node.text)
        case .codeBlock(let language):
            var code = String(node.text.characters)
            if code.hasSuffix("\n") { code.removeLast() }
            return .code(language: language?.isEmpty == false ? language : nil, text: code)
        case .thematicBreak:
            return .rule
        case .blockQuote:
            return .quote(blocks(of: node.children))
        case .orderedList, .unorderedList:
            let ordered = kind == .orderedList
            let items = node.children.compactMap { child -> MarkdownListItem? in
                guard case .listItem(let ordinal) = child.intent?.kind else { return nil }
                return MarkdownListItem(number: ordered ? ordinal : nil, blocks: blocks(of: child.children))
            }
            return .list(ordered: ordered, items: items)
        case .table(let columns):
            return .table(table(of: node, columns: columns))
        default:
            return nil
        }
    }

    private static func table(of node: BlockNode, columns: [PresentationIntent.TableColumn]) -> MarkdownTable {
        func cells(of row: BlockNode) -> [AttributedString] {
            var cells = [AttributedString](repeating: AttributedString(), count: columns.count)
            for cell in row.children {
                guard case .tableCell(let index) = cell.intent?.kind, cells.indices.contains(index) else { continue }
                cells[index] = cell.text
            }
            return cells
        }

        var header: [AttributedString] = []
        var rows: [[AttributedString]] = []
        for row in node.children {
            switch row.intent?.kind {
            case .tableHeaderRow: header = cells(of: row)
            case .tableRow: rows.append(cells(of: row))
            default: break
            }
        }
        let alignments = columns.map { column -> MarkdownTable.Alignment in
            switch column.alignment {
            case .center: .center
            case .right: .trailing
            default: .leading
            }
        }
        return MarkdownTable(alignments: alignments, header: header, rows: rows)
    }
}

/// A block under construction: the parser reports each inline run with its chain of enclosing blocks, and a node
/// collects everything under one of them.
private final class BlockNode {
    let intent: PresentationIntent.IntentType?
    var children: [BlockNode] = []
    var text: AttributedString

    init(intent: PresentationIntent.IntentType?, text: AttributedString = AttributedString()) {
        self.intent = intent
        self.text = text
    }
}
