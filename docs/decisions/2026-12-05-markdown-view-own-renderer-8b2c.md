# The Markdown view is drawn by the app on Foundation's parser

Status: accepted — 2026-12-05

## Context

Translations often carry Markdown: the source was a README, a pull request,
a chat message or a model's answer, and the model keeps the marks. The
popup shows the Translation as plain text, so `**`, `#`, `|` and backticks
get in the way of reading. The owner asked for ⌘M to show the Translation
formatted: headings at sizes by level, nested lists, quotes, code blocks
and full tables, live while the translation streams.

The text comes from outside the app: the source the user copied, then the
model's reply. Whatever draws it must not load an image, run HTML or
JavaScript, or open a file.

## Decision

- The app draws the Markdown view itself. Foundation's
  `AttributedString(markdown:, interpretedSyntax: .full)` reads the text,
  and its `presentationIntent` gives the blocks: headings with their level,
  lists with their nesting, quotes, code blocks, tables with column
  alignment, thematic breaks. Each block is a plain SwiftUI view, and
  SwiftUI `Text` draws the inline styles.
- No package is added.
- An image shows its description and is never loaded. HTML shows as the
  text it is, and HTML comments are hidden. Only `http` and `https` links
  can be clicked.
- A soft line break shows as a line break, so a translation keeps the lines
  the model gave it.

Checked on macOS 27.2.1 on 2026-12-05: the parser gives each block its own
identity, keeps every paragraph of a block quote and of a list item, keeps
table alignment, and reads 2,861 characters in 3.6 ms.

## Consequences

- The app owns a few hundred lines of drawing code and their tests.
- Code blocks are not syntax-highlighted.
- Text can be selected one block at a time, not across blocks. ⌘C still
  copies the whole plain translation.
- A line that Markdown reads as a link definition (`[x]: url`) is not
  shown in the Markdown view; the plain text still has it. Footnotes are not
  drawn: `[^1]: a note` shows as text, but a one-word body (`[^1]: note`)
  reads as a link definition, so it is hidden and the reference shows as `^1`.
- An empty list item (`1.` with nothing after it) is not shown, and neither
  is its number: the parser gives it no text.
- Two HTML blocks in a row show as one block, each line kept but not the
  blank line between them: the parser hands them back as one run.
- The parser's output on macOS 14 has not been checked on that system.

## Rejected

Libraries, read at their latest tags on 2026-12-05:

- `LiYanan2004/MarkdownView` 3.0.0. It draws an HTML block in a
  `WKWebView` that no hook can replace. It links JavaScriptCore through
  Highlightr. Its RichText dependency reads SwiftUI internals with
  `Mirror`.
- `gonzalezreal/swift-markdown-ui` 2.4.1. Its README has said it is in
  maintenance mode since 2025. It has open reports of freezing on
  moderately long text with nested lists (issues 426 and 445).
- `apparata/MarkdownUI` 1.0.3. It groups the parser's runs wrongly and
  drops text: later paragraphs of a quote or list item, and HTML blocks.
- `gonzalezreal/textual` 0.5.0 needs macOS 15.
- `microsoft/SwiftStreamingMarkdown` v0.7.0 needs a macro package. On
  macOS it selects text only one paragraph at a time.
- `Lakr233/MarkdownView` 4.8.7 draws every heading level at one size. It
  always reads `$…$` as math.

Other approaches:

- Inline styles only, with `.inlineOnlyPreservingWhitespace`: headings,
  lists and tables would stay as typed.
- One `NSTextView` for the whole text: selection across blocks, but more
  AppKit code and a harder height to measure for the Output-only popup.
