import SwiftUI
import XCTest
@testable import TransFlex

/// DESIGN.md › MarkdownView: inline code sits on its own fill, in a
/// monospaced font 15/17 the size of the text around it, and keeps every
/// character as written so a selection copies the code exactly.
final class MarkdownInlineCodeTests: XCTestCase {
    private func paragraph(_ markdown: String) throws -> AttributedString {
        let block = try XCTUnwrap(MarkdownDocument(markdown).blocks.first)
        guard case .paragraph(let text) = block.kind else {
            XCTFail("expected a paragraph, got \(block.kind)")
            return AttributedString()
        }
        return text
    }

    private func runs(_ text: AttributedString, _ code: Bool) -> [AttributedString.Runs.Run] {
        text.runs.filter { ($0.inlinePresentationIntent?.contains(.code) == true) == code }
    }

    func testCodeInASentenceSitsOnTheFillInASmallerMonospacedFont() throws {
        let styled = MarkdownInlineCode.styled(try paragraph("Bấm `⌘P` để ghim."), size: 17)

        let code = runs(styled, true)
        XCTAssertEqual(code.map { String(styled[$0.range].characters) }, ["⌘P"])
        XCTAssertEqual(code.first?.backgroundColor, Color.primary.opacity(0.10))
        XCTAssertEqual(code.first?.font, .system(size: 15, weight: .regular, design: .monospaced))
        for prose in runs(styled, false) {
            XCTAssertNil(prose.backgroundColor, "prose: \(String(styled[prose.range].characters))")
            XCTAssertNil(prose.font, "prose: \(String(styled[prose.range].characters))")
        }
    }

    func testCodeInAHeadingKeepsItsScaleAndWeight() throws {
        let styled = MarkdownInlineCode.styled(try paragraph("Lệnh `defaults`"), size: 28, weight: .semibold)

        let code = try XCTUnwrap(runs(styled, true).first)
        XCTAssertEqual(code.font, .system(size: 28 * 15 / 17, weight: .semibold, design: .monospaced))
        XCTAssertEqual(code.backgroundColor, Color.primary.opacity(0.10))
    }

    func testEveryCodeSpanIsStyledAndNoCharacterChanges() throws {
        let source = try paragraph("Chạy `git push origin feat/x` rồi `⌘P`, không phải `⌘ P`.")
        let styled = MarkdownInlineCode.styled(source, size: 17)

        XCTAssertEqual(String(styled.characters), "Chạy git push origin feat/x rồi ⌘P, không phải ⌘ P.")
        XCTAssertEqual(String(styled.characters), String(source.characters))
        XCTAssertEqual(runs(styled, true).count, 3)
        XCTAssertTrue(runs(styled, true).allSatisfy { $0.backgroundColor == Color.primary.opacity(0.10) })
    }

    /// A quote's text is secondary grey, which on the fill falls under 4.5:1,
    /// so code is drawn in the normal text colour wherever it sits.
    func testCodeIsDrawnInTheNormalTextColour() throws {
        let styled = MarkdownInlineCode.styled(try paragraph("Bấm `⌘P` để ghim."), size: 17)

        XCTAssertEqual(runs(styled, true).first?.foregroundColor, .primary)
        XCTAssertTrue(runs(styled, false).allSatisfy { $0.foregroundColor == nil })
    }

    func testCodeInBoldTextIsAsBoldAsTheText() throws {
        let styled = MarkdownInlineCode.styled(try paragraph("**Bấm `⌘P` để ghim**"), size: 17)

        let code = try XCTUnwrap(runs(styled, true).first)
        XCTAssertEqual(code.font, .system(size: 15, weight: .bold, design: .monospaced))
    }

    /// Bold text in a semibold heading or header cell is drawn semibold.
    func testCodeInBoldTextInAHeadingKeepsTheHeadingWeight() throws {
        let styled = MarkdownInlineCode.styled(try paragraph("Lệnh **x `y`**"), size: 28, weight: .semibold)

        let code = try XCTUnwrap(runs(styled, true).first)
        XCTAssertEqual(code.font, .system(size: 28 * 15 / 17, weight: .semibold, design: .monospaced))
    }

    func testTextWithoutCodeIsUnchanged() throws {
        let source = try paragraph("**Ghim** giữ popup mở, *kể cả* khi bấm ra ngoài.")
        XCTAssertEqual(MarkdownInlineCode.styled(source, size: 17), source)
    }
}
