import AppKit
import XCTest
@testable import TransFlex

final class TextRecognizerTests: XCTestCase {
    func testEachReadLineStaysOnItsOwnLine() {
        XCTAssertEqual(
            TextRecognizer.joinedText(["Unable to connect", "to the server."]),
            "Unable to connect\nto the server."
        )
    }

    func testBlankLinesAreDropped() {
        XCTAssertEqual(TextRecognizer.joinedText(["  ", "Retry", ""]), "Retry")
        XCTAssertEqual(TextRecognizer.joinedText(["  ", ""]), "")
    }

    /// Runs Vision itself. Skipped on CI: a runner's first Vision request can
    /// take tens of seconds, and its recognition models are not ours to pin.
    func testReadsTheTextInAnImage() async throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["CI"] != nil, "Vision is checked on a developer Mac only")
        let image = try XCTUnwrap(Self.render("Unable to connect to the server."))
        let text = try await TextRecognizer.text(in: image)
        XCTAssertEqual(text, "Unable to connect to the server.")
    }

    func testAnImageWithoutTextReadsAsEmpty() async throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["CI"] != nil, "Vision is checked on a developer Mac only")
        let image = try XCTUnwrap(Self.render(""))
        let text = try await TextRecognizer.text(in: image)
        XCTAssertEqual(text, "")
    }

    /// Black system text on white at 2× scale, the way a Retina screen shows it.
    private static func render(_ string: String) -> CGImage? {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.black
        ]
        let text = NSAttributedString(string: string, attributes: attributes)
        let size = NSSize(width: 420, height: 60)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        text.draw(at: NSPoint(x: 20, y: 20))
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }
}
