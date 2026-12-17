import SwiftUI

/// Draws markdown as blocks: headings, lists, code, quotes, tables and rules, with inline styling and links in
/// the text. The text of every block can be selected.
struct MarkdownView: View {
    let blocks: [MarkdownBlock]
    let font: Font

    init(_ markdown: String, font: Font) {
        self.blocks = MarkdownBlock.parse(markdown)
        self.font = font
    }

    var body: some View {
        MarkdownBlocksView(blocks: blocks, font: font, listDepth: 0)
            .textSelection(.enabled)
    }
}

private struct MarkdownBlocksView: View {
    let blocks: [MarkdownBlock]
    let font: Font
    let listDepth: Int

    var body: some View {
        VStack(alignment: .leading, spacing: listDepth == 0 ? 8 : 4) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .paragraph(let text):
            Text(text).font(font)
        case .heading(let level, let text):
            Text(text).font(Self.headingFont(level)).padding(.top, level <= 2 ? 4 : 0)
        case .code(_, let text):
            CodeBlockView(text: text)
        case .list(let ordered, let items):
            listView(ordered: ordered, items: items)
        case .quote(let inner):
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5).fill(.secondary.opacity(0.5)).frame(width: 3)
                MarkdownBlocksView(blocks: inner, font: font, listDepth: listDepth)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .table(let table):
            MarkdownTableView(table: table, font: font)
        case .rule:
            Divider()
        }
    }

    private func listView(ordered: Bool, items: [MarkdownListItem]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Self.marker(for: item, depth: listDepth))
                        .font(font.monospacedDigit())
                        .frame(minWidth: ordered ? 20 : 10, alignment: .trailing)
                    MarkdownBlocksView(blocks: item.blocks, font: font, listDepth: listDepth + 1)
                }
            }
        }
    }

    static func marker(for item: MarkdownListItem, depth: Int) -> String {
        if let number = item.number { return "\(number)." }
        return ["•", "◦", "▪"][depth % 3]
    }

    static func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: .title2.bold()
        case 2: .title3.bold()
        case 3: .headline
        default: .subheadline.bold()
        }
    }
}

private struct CodeBlockView: View {
    let text: String

    var body: some View {
        ScrollView(.horizontal) {
            Text(text)
                .font(.system(.callout, design: .monospaced))
                .fixedSize(horizontal: true, vertical: true)
                .padding(8)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    }
}

private struct MarkdownTableView: View {
    let table: MarkdownTable
    let font: Font

    var body: some View {
        ViewThatFits(in: .horizontal) {
            grid
            ScrollView(.horizontal) { grid.fixedSize() }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
    }

    private var grid: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
            GridRow {
                ForEach(Array(table.header.enumerated()), id: \.offset) { column, cell in
                    Text(cell).font(font.bold()).gridColumnAlignment(alignment(of: column))
                }
            }
            Divider().gridCellUnsizedAxes(.horizontal)
            ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                        Text(cell).font(font)
                    }
                }
            }
        }
    }

    private func alignment(of column: Int) -> HorizontalAlignment {
        guard table.alignments.indices.contains(column) else { return .leading }
        switch table.alignments[column] {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

#Preview("Block markdown") {
    MarkdownView(
        """
        ## Summary

        The **Bracket** part has `3` features:

        1. `Box1` — base plate
           - width `60 mm`
           - height `8 mm`
        2. `Hole1` — through hole

        > Check the fillet before exporting.

        | Feature | Status | Volume |
        |:--|:-:|--:|
        | `Box1` | ok | 12 000 |
        | `Hole1` | ok | 11 400 |

        ```swift
        let x = 1
        ```

        ---

        See [the docs](https://example.com).
        """,
        font: .body
    )
    .padding()
    .frame(width: 380)
}
