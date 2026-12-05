import SwiftUI

/// A translation drawn as Markdown (DESIGN.md › Components › MarkdownView).
struct MarkdownView: View {
    let text: String

    var body: some View {
        let document = MarkdownDocument(text)
        VStack(alignment: .leading, spacing: MarkdownType.blockSpacing) {
            ForEach(document.blocks) { block in
                MarkdownBlockView(block: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
        .tint(.accentText)
        // The document keeps only web links; this holds even if one slipped through.
        .environment(\.openURL, OpenURLAction { url in
            MarkdownDocument.isWeb(url) ? .systemAction : .discarded
        })
    }
}

private struct MarkdownBlockView: View {
    let block: MarkdownBlock

    var body: some View {
        switch block.kind {
        case .heading(let level, let text):
            Text(text)
                .font(.system(size: MarkdownType.headingSize(level: level), weight: MarkdownType.headingWeight))
                .accessibilityAddTraits(.isHeader)
        case .paragraph(let text):
            Text(text)
                .font(ReadingType.translation)
                .lineSpacing(ReadingType.translationLineSpacing)
        }
    }
}
