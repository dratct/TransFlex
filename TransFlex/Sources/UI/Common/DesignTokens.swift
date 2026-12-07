import SwiftUI

/// Spacing scale from docs/design/DESIGN.md › Layout.
enum Spacing {
    /// Icon ↔ label.
    static let xs: CGFloat = 4
    /// Inside a group.
    static let s: CGFloat = 8
    /// Pane padding, between footer buttons.
    static let m: CGFloat = 12
    /// Window edge.
    static let l: CGFloat = 16
    /// Between sections.
    static let xl: CGFloat = 24
}

/// Corner radii from docs/design/DESIGN.md › Shapes.
enum Radius {
    /// Inner controls: search field, chips.
    static let control: CGFloat = 6
    /// Cards, notices, sheets drawn by the app.
    static let pane: CGFloat = 10
    /// The popup window.
    static let window: CGFloat = 12
}

/// The popup's two reading sizes. Line height is 1.6 of the font size;
/// SwiftUI adds `lineSpacing` on top of SF Pro's own ~1.2 line height.
enum ReadingType {
    static let original = Font.system(size: 15)
    static let originalLineSpacing: CGFloat = 6
    static let translationSize: CGFloat = 17
    static let translation = Font.system(size: translationSize)
    static let translationLineSpacing: CGFloat = 7
    /// "ORIGINAL" / "TRANSLATION" column labels.
    static let columnLabel = Font.system(size: 11, weight: .semibold)
    static let columnLabelTracking: CGFloat = 0.66
}

/// The Markdown view (DESIGN.md › Components › MarkdownView).
enum MarkdownType {
    /// `#` is the largest; every level has its own size, the deepest ones
    /// near the 17pt translation text.
    static func headingSize(level: Int) -> CGFloat {
        let sizes: [CGFloat] = [28, 24, 21, 19, 17, 15]
        return sizes[min(max(level, 1), sizes.count) - 1]
    }
    static let headingWeight = Font.Weight.semibold
    static let blockSpacing: CGFloat = 12
    /// Between list items, and between the blocks inside one.
    static let listItemSpacing: CGFloat = 6
    /// Marker column plus gap: each level of list indents by 20pt.
    static let listMarkerWidth: CGFloat = 14
    static let listMarkerGap: CGFloat = 6
    /// A digit of a 17pt list number, to size a column of numbers.
    static let listDigitWidth: CGFloat = 10
    static let bulletSize: CGFloat = 6
    /// The bullet's centre above the baseline: half the 17pt x-height.
    static let bulletRise: CGFloat = 4.5
    static let quoteBarWidth: CGFloat = 3
    static let quoteGap: CGFloat = 12
    /// Behind inline code; a short span needs more tint than a block to register.
    static let inlineCodeFill = Color.primary.opacity(0.10)
    /// Inline code beside 17pt text is 15pt: a monospaced face looks larger
    /// than the text face at the same size. Headings scale the same way.
    static func inlineCodeSize(around size: CGFloat) -> CGFloat { size * 15 / 17 }
    /// A code block's box. The text colour at a low opacity, because `content`
    /// is almost the popup's own colour in light and in dark.
    static let codeFill = Color.primary.opacity(0.07)
    static let code = Font.system(size: 15, design: .monospaced)
    static let codeLineSpacing: CGFloat = 4
    static let codeLabel = Font.system(size: 11)
    static let codeLabelGap: CGFloat = 6
    static let codeRadius: CGFloat = 6
    /// Horizontal × vertical.
    static let codePadding = CGSize(width: 12, height: 10)
    static let tableCellPadding = CGSize(width: 10, height: 6)
    /// A longer cell wraps instead of widening its column further.
    static let tableCellMaxWidth: CGFloat = 320
}

/// The popup's column layout (DESIGN.md › Components › TranslationColumns).
enum ColumnLayout {
    static let sideMargin: CGFloat = 28
    static let gutter: CGFloat = 26
    /// Narrower than this, the columns stack.
    static let sideBySideMinWidth: CGFloat = 720
    /// Stacked, the Original takes this share of the height, whatever the state.
    static let stackedOriginalShare: CGFloat = 0.38
    /// The Translation column's widest, alone in the Popup with the Original hidden.
    static let readingMaxWidth: CGFloat = 660
}

enum Motion {
    /// Toast and state swaps. Frame changes are never animated.
    static let stateSwap = Animation.easeOut(duration: 0.15)
}
