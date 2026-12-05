import XCTest
@testable import TransFlex

/// CONTEXT.md › Markdown view: a translation read as Markdown keeps every
/// word, and nothing in it reaches outside the app.
final class MarkdownDocumentTests: XCTestCase {
    private func text(_ attributed: AttributedString) -> String {
        String(attributed.characters)
    }

    private func paragraphs(_ document: MarkdownDocument) -> [AttributedString] {
        document.blocks.compactMap { block in
            if case .paragraph(let text) = block.kind { return text }
            return nil
        }
    }

    func testHeadingsKeepTheirLevel() {
        let document = MarkdownDocument("# One\n\n## Two\n\n###### Six\n\nBody")

        let headings = document.blocks.compactMap { block -> String? in
            if case .heading(let level, let text) = block.kind { return "\(level) \(self.text(text))" }
            return nil
        }
        XCTAssertEqual(headings, ["1 One", "2 Two", "6 Six"])
        XCTAssertEqual(paragraphs(document).map(text), ["Body"])
    }

    func testInlineStylesSurvive() throws {
        let document = MarkdownDocument("**bold** *italic* `code` ~~gone~~")
        let paragraph = try XCTUnwrap(paragraphs(document).first)

        func intent(of word: String) -> InlinePresentationIntent? {
            paragraph.runs.first { text(AttributedString(paragraph[$0.range])) == word }?.inlinePresentationIntent
        }
        XCTAssertEqual(intent(of: "bold"), .stronglyEmphasized)
        XCTAssertEqual(intent(of: "italic"), .emphasized)
        XCTAssertEqual(intent(of: "code"), .code)
        XCTAssertEqual(intent(of: "gone"), .strikethrough)
    }

    func testLinkShowsItsTextAndOnlyWebLinksOpen() throws {
        let document = MarkdownDocument(
            "[web](https://example.org/a) [file](file:///Applications/Calculator.app) [script](javascript:alert(1)) <http://example.org/b>"
        )
        let paragraph = try XCTUnwrap(paragraphs(document).first)

        XCTAssertEqual(text(paragraph), "web file script http://example.org/b")
        let links = paragraph.runs.compactMap(\.link)
        XCTAssertEqual(links, [URL(string: "https://example.org/a")!, URL(string: "http://example.org/b")!])
    }

    func testImageBecomesItsDescriptionWithNoURL() throws {
        let document = MarkdownDocument("See ![a cat](https://example.org/cat.png) and ![](https://example.org/dog.png).")
        let paragraph = try XCTUnwrap(paragraphs(document).first)

        XCTAssertEqual(text(paragraph), "See a cat and Image.")
        XCTAssertTrue(paragraph.runs.allSatisfy { $0.imageURL == nil }, "nothing may load the image")
        XCTAssertTrue(paragraph.runs.allSatisfy { $0.link == nil })
    }

    func testHTMLStaysTextAndCommentsHide() {
        let document = MarkdownDocument("<!-- hidden -->\n\nx <span>y</span> <!-- also hidden -->z\n\n<div>block</div>")

        XCTAssertEqual(paragraphs(document).map(text), ["x <span>y</span> z", "<div>block</div>"])
    }

    func testEmptyCommentsHideAndTheTextAfterThemStays() {
        let document = MarkdownDocument("a <!-->b<!--->c\n\n<!--> keep <!-- x -->")

        XCTAssertEqual(paragraphs(document).map(text), ["a bc", "keep"])
    }

    func testTheSampleReadsExactlyAsExpected() throws {
        let sample = """
        # Release notes

        Line one
        line two, then a hard break\\
        after it. Fish &amp; chips, \\*not italic\\*, 2*3*4.

        See [the docs](https://example.org/docs) for more.
        """

        XCTAssertEqual(MarkdownDocument(sample).visibleText, """
        Release notes
        Line one
        line two, then a hard break
        after it. Fish & chips, *not italic*, 234.
        See the docs for more.
        """)
        let line = try XCTUnwrap(paragraphs(MarkdownDocument(sample)).first { text($0).hasPrefix("Line one") })
        let three = line.runs.first { text(AttributedString(line[$0.range])) == "3" }
        XCTAssertEqual(three?.inlinePresentationIntent, .emphasized, "2*3*4 as CommonMark reads it")
    }

    func testAParseErrorShowsThePlainText() {
        struct Failure: Error {}

        let document = MarkdownDocument("**not** read", parse: { _ in throw Failure() })

        XCTAssertEqual(document.blocks.count, 1)
        XCTAssertEqual(paragraphs(document).map(text), ["**not** read"])
    }

    func testHeadingSizesShrinkByLevel() {
        let sizes = (1...6).map { MarkdownType.headingSize(level: $0) }

        XCTAssertEqual(sizes, sizes.sorted(by: >))
        XCTAssertEqual(Set(sizes).count, 6, "each level has its own size")
        XCTAssertGreaterThan(sizes[0], ReadingType.translationSize)
    }

    /// The blocks as lines: `- ` or `3. ` opens a list item, `☐ `/`☑ ` a task
    /// box, `> ` a quote; a line inside an item is indented two spaces.
    private func outline(_ blocks: [MarkdownBlock]) -> [String] {
        blocks.flatMap { block -> [String] in
            switch block.kind {
            case .heading(let level, let words):
                return [String(repeating: "#", count: level) + " " + text(words)]
            case .paragraph(let words):
                return [text(words)]
            case .quote(let inner):
                return outline(inner).map { "> " + $0 }
            case .code(let language, let code):
                return ["```" + (language ?? "")] + code.components(separatedBy: "\n") + ["```"]
            case .table(let alignments, let header, let rows):
                let marks = alignments.map { alignment -> String in
                    switch alignment {
                    case .leading: ":--"
                    case .center: ":-:"
                    case .trailing: "--:"
                    }
                }
                return ([header.map(text), marks] + rows.map { $0.map(text) }).map { "|" + $0.joined(separator: "|") + "|" }
            case .rule:
                return ["---"]
            case .list(let ordered, let items):
                return items.flatMap { item -> [String] in
                    let box = item.checked.map { $0 ? "☑ " : "☐ " } ?? ""
                    let marker = (ordered ? "\(item.ordinal)." : "-") + " " + box
                    return outline(item.blocks).enumerated().map { $0.offset == 0 ? marker + $0.element : "  " + $0.element }
                }
            }
        }
    }

    func testNestedListsKeepTheirDepthAndOrder() {
        let document = MarkdownDocument("""
        - a
          - b
            - c
        - d

        3. three
        4. four
           1. inner
        """)

        XCTAssertEqual(outline(document.blocks), [
            "- a", "  - b", "    - c", "- d",
            "3. three", "4. four", "  1. inner",
        ])
    }

    func testAnOrderedListKeepsItsNumbers() {
        let document = MarkdownDocument("2026. A good year.\n\nThen:\n\n1. one\n2. two")

        XCTAssertEqual(outline(document.blocks), ["2026. A good year.", "Then:", "1. one", "2. two"])
    }

    func testListItemKeepsItsLaterParagraphsAndCode() {
        let document = MarkdownDocument("""
        - first

          second

          ```
          code
          ```
        - next
        """)

        XCTAssertEqual(outline(document.blocks), ["- first", "  second", "  ```", "  code", "  ```", "- next"])
    }

    func testTaskItemsBecomeBoxes() {
        let document = MarkdownDocument("""
        - [ ] todo
        - [x] done
        - [X] **also** done
        - plain
        - [y] not a box
        """)

        XCTAssertEqual(outline(document.blocks), [
            "- ☐ todo", "- ☑ done", "- ☑ also done", "- plain", "- [y] not a box",
        ])
    }

    func testQuoteKeepsEveryParagraph() {
        let document = MarkdownDocument("> one *two*\n>\n> three\n>> nested\n\nafter")

        XCTAssertEqual(outline(document.blocks), ["> one two", "> three", "> > nested", "after"])
    }

    func testListInsideQuote() {
        let document = MarkdownDocument("> intro\n>\n> - li\n> - lj")

        XCTAssertEqual(outline(document.blocks), ["> intro", "> - li", "> - lj"])
    }

    func testCodeBlockKeepsItsTextExactly() {
        let document = MarkdownDocument("```swift\nlet a = 1\n\n    indented()  \n```\n\n    plain")

        XCTAssertEqual(document.blocks.map(\.kind), [
            .code(language: "swift", text: "let a = 1\n\n    indented()  "),
            .code(language: nil, text: "plain"),
        ])
    }

    func testCodeBlockIgnoresMarkdownInside() {
        let document = MarkdownDocument("```\n**not bold** [x](https://example.org) <b>&amp;</b> <!-- c -->\n```")

        XCTAssertEqual(document.blocks.map(\.kind), [
            .code(language: nil, text: "**not bold** [x](https://example.org) <b>&amp;</b> <!-- c -->"),
        ])
    }

    func testTableKeepsHeaderRowsCellsAndAlignment() {
        let document = MarkdownDocument("""
        | Key | Does | Cost |
        |:----|:----:|-----:|
        | ⌘P | Pin | $0 |
        | ⌘M | Markdown | $1 |
        """)

        XCTAssertEqual(outline(document.blocks), [
            "|Key|Does|Cost|", "|:--|:-:|--:|", "|⌘P|Pin|$0|", "|⌘M|Markdown|$1|",
        ])
    }

    func testTableCellKeepsInlineStyles() throws {
        let document = MarkdownDocument("| a |\n|---|\n| **b** `c` [d](https://example.org) [e](file:///etc) |")
        guard case .table(_, _, let rows)? = document.blocks.first?.kind else { return XCTFail("no table") }
        let cell = try XCTUnwrap(rows.first?.first)

        func run(_ word: String) -> AttributedString.Runs.Run? {
            cell.runs.first { text(AttributedString(cell[$0.range])) == word }
        }
        XCTAssertEqual(run("b")?.inlinePresentationIntent, .stronglyEmphasized)
        XCTAssertEqual(run("c")?.inlinePresentationIntent, .code)
        XCTAssertEqual(run("d")?.link, URL(string: "https://example.org"))
        XCTAssertNil(run("e")?.link, "only web links open, in a table too")
    }

    func testEmptyCellKeepsItsColumn() {
        let document = MarkdownDocument("""
        | A | B | C |
        |---|---|---|
        | x | | z |
        | 1 | 2 |
        | | | |
        | end | | |
        """)

        XCTAssertEqual(outline(document.blocks), [
            "|A|B|C|", "|:--|:--|:--|", "|x||z|", "|1|2||", "||||", "|end|||",
        ])
    }

    func testThematicBreak() {
        let document = MarkdownDocument("above\n\n---\n\nbelow")

        XCTAssertEqual(outline(document.blocks), ["above", "---", "below"])
    }

    func testEveryKindOfBlockReadsInOrder() {
        let sample = """
        # Notes
        - one
          > quoted
        1. two

        | K | V |
        |---|---|
        | a | b |

        ```
        x = 1
        ```

        ***

        <p>raw</p>

        end
        """

        XCTAssertEqual(MarkdownDocument(sample).visibleText, """
        Notes
        one
        quoted
        two
        K | V
        a | b
        x = 1
        <p>raw</p>
        end
        """)
    }
}
