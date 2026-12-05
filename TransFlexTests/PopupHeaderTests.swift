import XCTest
@testable import TransFlex

/// DESIGN.md › Pin: which buttons the header shows, pinned or not.
final class PopupHeaderTests: XCTestCase {
    func testUnpinnedHeaderHasNoClose() {
        let items = PopupHeader.items(isPinned: false, isMarkdownViewOn: false)

        XCTAssertEqual(items.map(\.action), [.history, .settings, .markdown, .pin])
        let pin = items[3]
        XCTAssertEqual(pin.title, "Pin")
        XCTAssertEqual(pin.symbol, "pin")
        XCTAssertEqual(pin.keys, ["⌘", "P"])
    }

    func testPinnedHeaderAddsClose() {
        let items = PopupHeader.items(isPinned: true, isMarkdownViewOn: false)

        XCTAssertEqual(items.map(\.action), [.history, .settings, .markdown, .pin, .close])
        let pin = items[3]
        XCTAssertEqual(pin.title, "Unpin", "VoiceOver names what the button does now")
        XCTAssertEqual(pin.symbol, "pin.fill")
        XCTAssertEqual(pin.keys, ["⌘", "P"])
        let close = items[4]
        XCTAssertEqual(close.title, "Close")
        // Esc sometimes stops a stream or goes back to the text instead.
        XCTAssertEqual(close.keys, [])
    }

    func testHistoryAndSettingsKeepTheirKeys() {
        let items = PopupHeader.items(isPinned: false, isMarkdownViewOn: false)

        XCTAssertEqual(items[0].keys, ["⌘", "Y"])
        XCTAssertEqual(items[1].keys, ["⌘", ","])
    }

    /// CONTEXT.md › Markdown view: the button beside Pin names what it does now.
    func testHeaderShowsMarkdownBeforePin() {
        let off = PopupHeader.items(isPinned: false, isMarkdownViewOn: false)[2]
        XCTAssertEqual(off.action, .markdown)
        XCTAssertEqual(off.title, "Show Markdown")
        XCTAssertEqual(off.symbol, "doc.richtext")
        XCTAssertEqual(off.keys, ["⌘", "M"])

        let on = PopupHeader.items(isPinned: false, isMarkdownViewOn: true)[2]
        XCTAssertEqual(on.action, .markdown)
        XCTAssertEqual(on.title, "Show plain text")
        XCTAssertEqual(on.symbol, "doc.richtext.fill")
        XCTAssertEqual(on.keys, ["⌘", "M"])
    }
}
