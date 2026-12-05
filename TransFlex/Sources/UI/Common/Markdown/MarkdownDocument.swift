import Foundation

/// A translation read as Markdown (CONTEXT.md › Markdown view): its blocks in
/// order, built from Foundation's parser. Nothing in it reaches outside the
/// app: an image keeps only its description, HTML stays text, and only web
/// links stay links.
struct MarkdownDocument: Sendable {
    let blocks: [MarkdownBlock]

    init(_ markdown: String) {
        self.init(markdown, parse: {
            try AttributedString(markdown: $0, options: .init(interpretedSyntax: .full))
        })
    }

    /// `parse` is Foundation's parser outside tests; no input is known to make it throw.
    init(_ markdown: String, parse: (String) throws -> AttributedString) {
        guard let parsed = try? parse(markdown) else {
            blocks = [MarkdownBlock(id: 0, kind: .paragraph(AttributedString(markdown)))]
            return
        }
        var builder = Builder(parsed: parsed)
        blocks = builder.blocks(of: parsed.runs.map { Piece(run: $0) }, depth: 0)
    }

    /// The words as the view shows them, one block per line.
    var visibleText: String {
        MarkdownBlock.visibleText(of: blocks)
    }

    /// The runs' text as shown, one line per inner block, for a kind of block this app does not know.
    fileprivate static func text(of runs: [AttributedString.Runs.Run], in parsed: AttributedString) -> AttributedString {
        var result = AttributedString()
        var lastInner: Int?
        for run in runs {
            let inner = run.presentationIntent?.components.first?.identity
            if let lastInner, let inner, inner != lastInner, !result.characters.isEmpty {
                result.append(AttributedString("\n"))
            }
            lastInner = inner ?? lastInner
            result.append(shown(AttributedString(parsed[run.range]), run: run))
        }
        while result.characters.last?.isNewline == true {
            result.removeSubrange(result.characters.index(before: result.endIndex)..<result.endIndex)
        }
        return result
    }

    /// One run as the view shows it.
    private static func shown(_ piece: AttributedString, run: AttributedString.Runs.Run) -> AttributedString {
        var piece = piece
        piece.presentationIntent = nil
        let intent = run.inlinePresentationIntent ?? []
        if intent.contains(.softBreak) {
            // A translation's own line breaks stay where the model put them.
            return AttributedString("\n")
        }
        if run.imageURL != nil {
            // An image with no description reads as U+FFFC.
            let description = String(piece.characters).replacingOccurrences(of: "\u{FFFC}", with: "")
            var image = AttributedString(description.isEmpty ? "Image" : description)
            image.inlinePresentationIntent = .emphasized
            return image
        }
        if intent.contains(.inlineHTML) || intent.contains(.blockHTML) {
            // CommonMark's comment: `<!-->`, `<!--->`, or `<!--` up to the next `-->`.
            let html = String(piece.characters).replacingOccurrences(
                of: "<!--(?:-?>|[\\s\\S]*?-->)", with: "", options: .regularExpression
            )
            return AttributedString(intent.contains(.blockHTML) ? html.trimmingCharacters(in: .whitespacesAndNewlines) : html)
        }
        if let link = piece.link, !isWeb(link) {
            piece.link = nil
        }
        return piece
    }

    static func isWeb(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "")
    }
}

/// One run of the parsed text with its blocks, outermost first.
private struct Piece {
    let run: AttributedString.Runs.Run
    let path: [PresentationIntent.IntentType]

    init(run: AttributedString.Runs.Run) {
        self.run = run
        // The parser lists a run's blocks from the innermost out.
        path = (run.presentationIntent?.components ?? []).reversed()
    }
}

/// Turns the parser's runs into nested blocks, one level of nesting at a time.
private struct Builder {
    let parsed: AttributedString
    /// HTML blocks carry no intent; they get negative ids, apart from the parser's.
    private var looseBlocks = 0

    init(parsed: AttributedString) {
        self.parsed = parsed
    }

    mutating func blocks(of pieces: [Piece], depth: Int) -> [MarkdownBlock] {
        groups(of: pieces, depth: depth).compactMap { group in
            switch group.intent?.kind {
            case .header(let level):
                return MarkdownBlock(id: group.id, kind: .heading(level: level, text: text(of: group.pieces)))
            case .unorderedList, .orderedList:
                let ordered = if case .orderedList = group.intent?.kind { true } else { false }
                let items = groups(of: group.pieces, depth: depth + 1).map { item in
                    var ordinal = 0
                    if case .listItem(let number) = item.intent?.kind { ordinal = number }
                    var blocks = blocks(of: item.pieces, depth: depth + 2)
                    let checked = Self.takeTaskBox(from: &blocks)
                    return MarkdownListItem(id: item.id, ordinal: ordinal, checked: checked, blocks: blocks)
                }
                return MarkdownBlock(id: group.id, kind: .list(ordered: ordered, items: items))
            case .blockQuote:
                return MarkdownBlock(id: group.id, kind: .quote(blocks(of: group.pieces, depth: depth + 1)))
            case .codeBlock(let language):
                // Code is shown as typed: no Markdown, no HTML, no links inside.
                var code = group.pieces.map { String(parsed[$0.run.range].characters) }.joined()
                if code.hasSuffix("\n") { code.removeLast() }
                return MarkdownBlock(id: group.id, kind: .code(language: language, text: code))
            case .table(let columns):
                return MarkdownBlock(id: group.id, kind: table(columns: columns, pieces: group.pieces, depth: depth))
            case .thematicBreak:
                return MarkdownBlock(id: group.id, kind: .rule)
            default:
                let text = text(of: group.pieces)
                guard !text.characters.isEmpty else { return nil }
                return MarkdownBlock(id: group.id, kind: .paragraph(text))
            }
        }
    }

    /// The parser leaves out an empty cell, and a row with only empty cells;
    /// each comes back here as an empty cell, so every cell keeps its column.
    private mutating func table(columns: [PresentationIntent.TableColumn], pieces: [Piece], depth: Int) -> MarkdownBlock.Kind {
        let alignments = columns.map { column -> MarkdownColumnAlignment in
            switch column.alignment {
            case .center: .center
            case .right: .trailing
            default: .leading
            }
        }
        let emptyRow = Array(repeating: AttributedString(), count: columns.count)
        var header = emptyRow
        var rows: [Int: [AttributedString]] = [:]
        for row in groups(of: pieces, depth: depth + 1) {
            var cells = emptyRow
            for cell in groups(of: row.pieces, depth: depth + 2) {
                if case .tableCell(let column) = cell.intent?.kind, cells.indices.contains(column) {
                    cells[column] = text(of: cell.pieces)
                }
            }
            switch row.intent?.kind {
            case .tableRow(let index): rows[index] = cells
            default: header = cells
            }
        }
        let count = rows.keys.max() ?? 0
        return .table(alignments: alignments, header: header, rows: (0..<count).map { rows[$0 + 1] ?? emptyRow })
    }

    /// Runs side by side in the same block at this depth, in order.
    private mutating func groups(of pieces: [Piece], depth: Int)
        -> [(id: Int, intent: PresentationIntent.IntentType?, pieces: [Piece])] {
        var groups: [(id: Int, intent: PresentationIntent.IntentType?, pieces: [Piece])] = []
        for piece in pieces {
            let intent = depth < piece.path.count ? piece.path[depth] : nil
            if let intent, let last = groups.last, last.id == intent.identity {
                groups[groups.count - 1].pieces.append(piece)
                continue
            }
            let id: Int
            if let intent {
                id = intent.identity
            } else {
                looseBlocks += 1
                id = -looseBlocks
            }
            groups.append((id, intent, [piece]))
        }
        return groups
    }

    private func text(of pieces: [Piece]) -> AttributedString {
        MarkdownDocument.text(of: pieces.map(\.run), in: parsed)
    }

    /// GitHub's task item: `[ ]`, `[x]` or `[X]` and a space open the item's
    /// first paragraph. The parser leaves them as text.
    private static func takeTaskBox(from blocks: inout [MarkdownBlock]) -> Bool? {
        guard let first = blocks.first, case .paragraph(var text) = first.kind else { return nil }
        let start = String(text.characters.prefix(4))
        let checked: Bool
        switch start {
        case "[ ] ", "[ ]\t": checked = false
        case "[x] ", "[x]\t", "[X] ", "[X]\t": checked = true
        default: return nil
        }
        text.removeSubrange(text.startIndex..<text.characters.index(text.startIndex, offsetBy: 4))
        blocks[0] = MarkdownBlock(id: first.id, kind: .paragraph(text))
        return checked
    }
}

struct MarkdownBlock: Identifiable, Sendable, Equatable {
    /// The parser's identity for the block, which stays put while text is
    /// appended, so a streamed block is not rebuilt.
    let id: Int
    let kind: Kind

    indirect enum Kind: Sendable, Equatable {
        case heading(level: Int, text: AttributedString)
        case paragraph(AttributedString)
        case list(ordered: Bool, items: [MarkdownListItem])
        case quote([MarkdownBlock])
        case code(language: String?, text: String)
        /// Every row has one cell per column; a cell the text left out is empty.
        case table(alignments: [MarkdownColumnAlignment], header: [AttributedString], rows: [[AttributedString]])
        case rule
    }

    var visibleText: String {
        switch kind {
        case .heading(_, let text), .paragraph(let text): String(text.characters)
        case .list(_, let items): Self.visibleText(of: items.flatMap(\.blocks))
        case .quote(let blocks): Self.visibleText(of: blocks)
        case .code(_, let text): text
        case .table(_, let header, let rows):
            ([header] + rows).map { $0.map { String($0.characters) }.joined(separator: " | ") }.joined(separator: "\n")
        case .rule: ""
        }
    }

    /// One block per line; a block with no words, like a rule, takes no line.
    static func visibleText(of blocks: [MarkdownBlock]) -> String {
        blocks.map(\.visibleText).filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

enum MarkdownColumnAlignment: Sendable, Equatable {
    case leading, center, trailing
}

struct MarkdownListItem: Identifiable, Sendable, Equatable {
    let id: Int
    /// The item's number in an ordered list; the parser counts from the list's first number.
    let ordinal: Int
    /// A task item's box: `- [ ]` is false, `- [x]` true; nil for any other item.
    let checked: Bool?
    let blocks: [MarkdownBlock]
}
