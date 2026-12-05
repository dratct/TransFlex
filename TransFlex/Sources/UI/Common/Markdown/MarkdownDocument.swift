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
        blocks = Self.blocks(in: parsed)
    }

    /// The words as the view shows them, one block per line.
    var visibleText: String {
        blocks.map(\.visibleText).joined(separator: "\n")
    }

    private static func blocks(in parsed: AttributedString) -> [MarkdownBlock] {
        var groups: [(id: Int, outer: PresentationIntent.IntentType?, runs: [AttributedString.Runs.Run])] = []
        var looseBlocks = 0
        for run in parsed.runs {
            // Components run from the innermost block out.
            let outer = run.presentationIntent?.components.last
            if let outer, let last = groups.last, last.id == outer.identity {
                groups[groups.count - 1].runs.append(run)
                continue
            }
            // HTML blocks carry no intent; negative ids keep them apart from the parser's.
            let id: Int
            if let outer {
                id = outer.identity
            } else {
                looseBlocks += 1
                id = -looseBlocks
            }
            groups.append((id, outer, [run]))
        }
        return groups.compactMap { group in
            let text = Self.text(of: group.runs, in: parsed)
            switch group.outer?.kind {
            case .header(let level):
                return MarkdownBlock(id: group.id, kind: .heading(level: level, text: text))
            default:
                guard !text.characters.isEmpty else { return nil }
                return MarkdownBlock(id: group.id, kind: .paragraph(text))
            }
        }
    }

    /// The runs' text as shown, one line per inner block for kinds not drawn yet.
    private static func text(of runs: [AttributedString.Runs.Run], in parsed: AttributedString) -> AttributedString {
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

struct MarkdownBlock: Identifiable, Sendable, Equatable {
    /// The parser's identity for the block, which stays put while text is
    /// appended, so a streamed block is not rebuilt.
    let id: Int
    let kind: Kind

    indirect enum Kind: Sendable, Equatable {
        case heading(level: Int, text: AttributedString)
        case paragraph(AttributedString)
    }

    var visibleText: String {
        switch kind {
        case .heading(_, let text), .paragraph(let text): String(text.characters)
        }
    }
}
