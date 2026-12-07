import SwiftUI

/// A translation drawn as Markdown (DESIGN.md › Components › MarkdownView).
struct MarkdownView: View {
    let text: String
    let isStreaming: Bool
    /// After each reading of a changed text, once it is drawn.
    let onRead: () -> Void
    @StateObject private var throttle: MarkdownThrottle

    init(text: String, isStreaming: Bool, onRead: @escaping () -> Void = {}) {
        self.text = text
        self.isStreaming = isStreaming
        self.onRead = onRead
        _throttle = StateObject(wrappedValue: MarkdownThrottle(text: text))
    }

    var body: some View {
        MarkdownBlocksView(blocks: throttle.blocks, spacing: MarkdownType.blockSpacing, listDepth: 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
            .tint(.accentText)
            // The document keeps only web links; this holds even if one slipped through.
            .environment(\.openURL, OpenURLAction { url in
                MarkdownDocument.isWeb(url) ? .systemAction : .discarded
            })
            .onChange(of: text) { throttle.update(text: text, isStreaming: isStreaming) }
            .onChange(of: isStreaming) { throttle.update(text: text, isStreaming: isStreaming) }
            .onChange(of: throttle.reads) { onRead() }
    }
}

private struct MarkdownBlocksView: View {
    let blocks: [MarkdownBlock]
    let spacing: CGFloat
    /// How many lists these blocks sit in, which picks the bullet.
    let listDepth: Int

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(blocks) { block in
                MarkdownBlockView(block: block, listDepth: listDepth)
            }
        }
    }
}

private struct MarkdownBlockView: View {
    let block: MarkdownBlock
    let listDepth: Int

    var body: some View {
        switch block.kind {
        case .heading(let level, let text):
            Text(MarkdownInlineCode.styled(text, size: MarkdownType.headingSize(level: level), weight: MarkdownType.headingWeight))
                .font(.system(size: MarkdownType.headingSize(level: level), weight: MarkdownType.headingWeight))
                .accessibilityAddTraits(.isHeader)
        case .paragraph(let text):
            Text(MarkdownInlineCode.styled(text, size: ReadingType.translationSize))
                .font(ReadingType.translation)
                .lineSpacing(ReadingType.translationLineSpacing)
        case .list(let ordered, let items):
            MarkdownListView(ordered: ordered, items: items, depth: listDepth)
        case .code(let language, let text):
            MarkdownCodeView(language: language, text: text)
        case .table(let alignments, let header, let rows):
            MarkdownTableView(alignments: alignments, header: header, rows: rows)
        case .rule:
            Divider()
        case .quote(let blocks):
            MarkdownBlocksView(blocks: blocks, spacing: MarkdownType.blockSpacing, listDepth: listDepth)
                .foregroundStyle(.secondary)
                .padding(.leading, MarkdownType.quoteBarWidth + MarkdownType.quoteGap)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Color(nsColor: .separatorColor))
                        .frame(width: MarkdownType.quoteBarWidth)
                }
        }
    }
}

private struct MarkdownListView: View {
    let ordered: Bool
    let items: [MarkdownListItem]
    let depth: Int

    var body: some View {
        VStack(alignment: .leading, spacing: MarkdownType.listItemSpacing) {
            ForEach(items) { item in
                HStack(alignment: .firstTextBaseline, spacing: MarkdownType.listMarkerGap) {
                    marker(for: item)
                        .font(ReadingType.translation)
                        .frame(minWidth: markerWidth, alignment: .trailing)
                    MarkdownBlocksView(blocks: item.blocks, spacing: MarkdownType.listItemSpacing, listDepth: depth + 1)
                }
            }
        }
    }

    /// Numbers line up on their right edge; a list of long numbers indents further.
    private var markerWidth: CGFloat {
        guard ordered, let widest = items.map(\.ordinal).max() else { return MarkdownType.listMarkerWidth }
        return max(MarkdownType.listMarkerWidth, CGFloat(String(widest).count + 1) * MarkdownType.listDigitWidth)
    }

    @ViewBuilder
    private func marker(for item: MarkdownListItem) -> some View {
        if let checked = item.checked {
            Text(Image(systemName: checked ? "checkmark.square" : "square"))
                .foregroundStyle(.secondary)
                .accessibilityLabel(checked ? "Done" : "Not done")
        } else if ordered {
            Text("\(item.ordinal).").monospacedDigit()
        } else {
            Bullet(depth: depth)
        }
    }
}

/// Inline code on its own fill, in a monospaced font a little smaller than
/// the text around it (`size`, `weight`; bold inside bold body text), and in the
/// normal text colour even in a quote, whose secondary grey falls under 4.5:1
/// on the fill. Only attributes change, never a character, so a selection
/// copies the code as written.
enum MarkdownInlineCode {
    static func styled(_ text: AttributedString, size: CGFloat, weight: Font.Weight = .regular) -> AttributedString {
        var text = text
        for run in text.runs {
            guard let intent = run.inlinePresentationIntent, intent.contains(.code) else { continue }
            // Bold text in a semibold heading or header cell is drawn semibold.
            let runWeight = intent.contains(.stronglyEmphasized) && weight == .regular ? .bold : weight
            text[run.range].font = .system(size: MarkdownType.inlineCodeSize(around: size), weight: runWeight, design: .monospaced)
            text[run.range].backgroundColor = MarkdownType.inlineCodeFill
            text[run.range].foregroundColor = .primary
        }
        return text
    }
}

/// Code as typed, in a box; a long line scrolls sideways instead of wrapping.
private struct MarkdownCodeView: View {
    let language: String?
    let text: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: MarkdownType.codeRadius)
        VStack(alignment: .leading, spacing: MarkdownType.codeLabelGap) {
            if let language, !language.isEmpty {
                Text(language)
                    .font(MarkdownType.codeLabel)
            }
            ScrollView(.horizontal) {
                Text(text)
                    .font(MarkdownType.code)
                    .lineSpacing(MarkdownType.codeLineSpacing)
            }
        }
        // The label and the code in the normal text colour, even in a quote:
        // a lighter grey falls under 4.5:1 on the fill.
        .foregroundStyle(.primary)
        .padding(.vertical, MarkdownType.codePadding.height)
        .padding(.horizontal, MarkdownType.codePadding.width)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(MarkdownType.codeFill))
    }
}

/// Columns as wide as their widest cell, up to a reading width; a table wider
/// than the Translation scrolls sideways.
private struct MarkdownTableView: View {
    let alignments: [MarkdownColumnAlignment]
    let header: [AttributedString]
    let rows: [[AttributedString]]

    var body: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(header.indices, id: \.self) { column in
                        cell(header[column], column: column, weight: .semibold)
                            .gridColumnAlignment(horizontal(alignments[column]))
                    }
                }
                ForEach(rows.indices, id: \.self) { row in
                    rule
                    GridRow {
                        ForEach(rows[row].indices, id: \.self) { column in
                            cell(rows[row][column], column: column)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var rule: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(height: 1)
            .gridCellUnsizedAxes(.horizontal)
    }

    private func cell(_ text: AttributedString, column: Int, weight: Font.Weight = .regular) -> some View {
        WrapWidth(maxWidth: MarkdownType.tableCellMaxWidth) {
            Text(MarkdownInlineCode.styled(text, size: ReadingType.translationSize, weight: weight))
                .font(ReadingType.translation.weight(weight))
                .multilineTextAlignment(textAlignment(alignments[column]))
        }
        .frame(maxWidth: MarkdownType.tableCellMaxWidth, alignment: Alignment(horizontal: horizontal(alignments[column]), vertical: .top))
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, MarkdownType.tableCellPadding.height)
        .padding(.horizontal, MarkdownType.tableCellPadding.width)
    }

    private func horizontal(_ alignment: MarkdownColumnAlignment) -> HorizontalAlignment {
        switch alignment {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    private func textAlignment(_ alignment: MarkdownColumnAlignment) -> TextAlignment {
        switch alignment {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

/// Measures its content at most `maxWidth` wide, wrapped there, even when the
/// parent proposes no width: a sideways scroll view proposes none, and text
/// measured without one counts as a single line, so its row would be too short.
private struct WrapWidth: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = min(proposal.width ?? maxWidth, maxWidth)
        return subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: nil)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// A list bullet by level: a disc, a ring, a square, then round again.
/// Drawn, because a ring from the font closes up into a dot on a 1x screen.
private struct Bullet: View {
    let depth: Int

    var body: some View {
        let size = MarkdownType.bulletSize
        Group {
            switch depth % 3 {
            case 0: Circle().fill(.primary)
            case 1: Circle().strokeBorder(.primary, lineWidth: 1.2)
            default: Rectangle().fill(.primary).padding(0.5)
            }
        }
        .frame(width: size, height: size)
        // Centred on the x-height of the item's first line.
        .alignmentGuide(.firstTextBaseline) { $0.height / 2 + MarkdownType.bulletRise }
        .accessibilityHidden(true)
    }
}
