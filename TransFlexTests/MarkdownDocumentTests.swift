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
}
