import AppKit
import XCTest
@testable import TransFlex

/// What the Translate Area hint promises, read from the layers one display of
/// the overlay draws and from the callbacks it makes. Rendering, real event
/// delivery and several physical displays are beyond these tests.
/// The view has no window here, so event locations are its own points (y runs up).
@MainActor
final class AreaSelectionHintBehaviourTests: XCTestCase {
    private let size = CGSize(width: 800, height: 500)
    private var view: AreaSelectionView!

    override func setUp() async throws {
        view = AreaSelectionView(image: Self.image(width: 8, height: 5), size: size)
    }

    // MARK: - The label

    func testTheLabelSaysToDragABoxAndWhatReleaseAndEscDo() {
        view.showHint(at: CGPoint(x: 400, y: 250))
        let lines = textLines.map { ($0.string as? NSAttributedString)?.string ?? $0.string as? String }
        XCTAssertEqual(lines, ["Drag a box around the text", "Release to translate · esc to cancel"])
        XCTAssertEqual(view.accessibilityHelp(), "Drag a box around the text. Release to translate. Esc to cancel.")
    }

    /// Fixed, not the system accent: white text is unreadable on some of those
    /// (yellow, graphite), and the dimmed still behind it may be dark or light.
    func testTheLabelIsTransFlexGreenWithAWhiteBorder() throws {
        // In light appearance the AccentColor asset is #0F7A5F, so a label that took the
        // asset instead of the fixed green would fail here even on a Mac set to dark mode.
        NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance {
            view = AreaSelectionView(image: Self.image(width: 8, height: 5), size: size)
        }
        view.showHint(at: CGPoint(x: 400, y: 250))
        let fill = try XCTUnwrap(hintLayer.backgroundColor.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) })
        XCTAssertEqual(fill.redComponent * 255, 0x0E, accuracy: 0.5)
        XCTAssertEqual(fill.greenComponent * 255, 0x84, accuracy: 0.5)
        XCTAssertEqual(fill.blueComponent * 255, 0x66, accuracy: 0.5)
        XCTAssertEqual(fill.alphaComponent, 1)
        XCTAssertEqual(hintLayer.borderWidth, 1.5)
        let border = try XCTUnwrap(hintLayer.borderColor.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) })
        XCTAssertEqual(border.redComponent, 1, accuracy: 0.01)
        XCTAssertEqual(border.greenComponent, 1, accuracy: 0.01)
        XCTAssertEqual(border.blueComponent, 1, accuracy: 0.01)
        XCTAssertEqual(border.alphaComponent, 0.9, accuracy: 0.01)
    }

    func testTheEscKeycapSitsBehindTheWordEscAndClearOfItsNeighbours() throws {
        view.showHint(at: CGPoint(x: 400, y: 250))
        let detail = try XCTUnwrap(textLines.last)
        let text = try XCTUnwrap(detail.string as? NSAttributedString)
        let keycap = try XCTUnwrap(hintLayer.sublayers?.first { !($0 is CATextLayer) })
        let line = CTLineCreateWithAttributedString(text)
        let characters = text.string as NSString
        func x(_ index: Int) -> CGFloat { detail.frame.minX + CTLineGetOffsetForStringIndex(line, index, nil) }
        let esc = characters.range(of: "esc")
        let dot = characters.range(of: "·")
        let nextWord = characters.range(of: "to cancel")
        XCTAssertLessThan(keycap.frame.minX, x(esc.location), "starts before the e")
        XCTAssertGreaterThan(keycap.frame.maxX, x(NSMaxRange(esc)), "ends after the c")
        XCTAssertGreaterThan(keycap.frame.minX, x(NSMaxRange(dot)), "clear of the dot")
        XCTAssertLessThan(keycap.frame.maxX, x(nextWord.location), "clear of the next word")
        XCTAssertLessThan(keycap.frame.minY, detail.frame.maxY)
        XCTAssertGreaterThan(keycap.frame.maxY, detail.frame.minY)
        XCTAssertEqual(keycap.cornerRadius, keycap.frame.height / 2, "a capsule, like KeyHint")
    }

    func testTheLabelSitsAboveAndLeftOfThePointer() {
        let pointer = CGPoint(x: 400, y: 250)
        view.showHint(at: pointer)
        let label = hintLayer.frame
        XCTAssertFalse(hintLayer.isHidden)
        XCTAssertLessThan(label.maxX, pointer.x, "left of the pointer")
        XCTAssertGreaterThan(label.minY, pointer.y, "above the pointer")
    }

    /// A drag usually starts at the top-left corner of the text it covers, so
    /// that text lies below and to the right of the pointer.
    func testTheLabelNeverCoversTheAreaBelowAndRightOfThePointer() {
        for pointer in [CGPoint(x: 400, y: 250), CGPoint(x: 20, y: 250), CGPoint(x: 400, y: 490), CGPoint(x: 790, y: 10)] {
            let label = AreaSelectionHint.labelFrame(
                pointer: pointer, size: CGSize(width: 220, height: 44), in: CGRect(origin: .zero, size: size)
            )
            let belowRight = CGRect(x: pointer.x, y: 0, width: size.width - pointer.x, height: pointer.y)
            XCTAssertFalse(label.intersects(belowRight), "pointer \(pointer): label \(label)")
        }
    }

    func testNearTheLeftEdgeTheLabelGoesRightOfThePointerAndStaysOnTheDisplay() {
        let pointer = CGPoint(x: 15, y: 250)
        view.showHint(at: pointer)
        let label = hintLayer.frame
        XCTAssertGreaterThan(label.minX, pointer.x)
        XCTAssertGreaterThan(label.minY, pointer.y, "still above")
        XCTAssertTrue(view.bounds.contains(label))
    }

    func testNearTheTopEdgeTheLabelGoesBelowThePointerAndStaysOnTheDisplay() {
        let pointer = CGPoint(x: 400, y: 495)
        view.showHint(at: pointer)
        let label = hintLayer.frame
        XCTAssertLessThan(label.maxY, pointer.y)
        XCTAssertLessThan(label.maxX, pointer.x, "still left")
        XCTAssertTrue(view.bounds.contains(label))
    }

    func testInEveryCornerTheLabelStaysOnTheDisplayAndOffThePointer() {
        for pointer in [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 500), CGPoint(x: 800, y: 0), CGPoint(x: 800, y: 500)] {
            view.showHint(at: pointer)
            XCTAssertTrue(view.bounds.contains(hintLayer.frame), "pointer \(pointer)")
            XCTAssertFalse(hintLayer.frame.contains(pointer), "pointer \(pointer)")
        }
    }

    // MARK: - The guide lines

    func testTwoDashedGuideLinesSpanTheDisplayAndCrossAtThePointer() {
        let pointer = CGPoint(x: 300, y: 200)
        view.showHint(at: pointer)
        XCTAssertEqual(guideLayers.count, 2)
        for guides in guideLayers {
            XCTAssertFalse(guides.isHidden)
            XCTAssertNotNil(guides.lineDashPattern, "dashed")
            let segments = Self.segments(of: guides.path)
            XCTAssertEqual(segments.count, 2)
            let horizontal = segments.first { $0.0.y == $0.1.y }
            let vertical = segments.first { $0.0.x == $0.1.x }
            XCTAssertEqual(Set([horizontal?.0.x, horizontal?.1.x]), [0, 800], "full width")
            XCTAssertEqual(horizontal?.0.y ?? -99, 200, accuracy: 1, "through the pointer")
            XCTAssertEqual(Set([vertical?.0.y, vertical?.1.y]), [0, 500], "full height")
            XCTAssertEqual(vertical?.0.x ?? -99, 300, accuracy: 1, "through the pointer")
            XCTAssertLessThanOrEqual(guides.lineWidth, 1, "thin")
        }
    }

    /// Seen on a light still and a dark one: white dashes fill the gaps of black ones.
    func testTheGuideLinesAlternateWhiteAndBlackDashes() throws {
        view.showHint(at: CGPoint(x: 300, y: 200))
        let colours = guideLayers.compactMap { $0.strokeColor.flatMap(NSColor.init(cgColor:))?.usingColorSpace(.deviceRGB) }
        XCTAssertEqual(Set(colours.map(\.brightnessComponent)), [0, 1], "one black, one white")
        let patterns = guideLayers.map { $0.lineDashPattern?.map(\.doubleValue) ?? [] }
        XCTAssertEqual(patterns[0], patterns[1], "the same dashes")
        let dash = try XCTUnwrap(patterns[0].first)
        XCTAssertEqual(patterns[0], [dash, dash], "dash as long as gap")
        XCTAssertEqual(abs(guideLayers[0].lineDashPhase - guideLayers[1].lineDashPhase), CGFloat(dash),
                       "shifted by one dash, so each fills the other's gaps")
    }

    // MARK: - Following the pointer

    func testLabelAndLinesFollowThePointerBeforeTheDrag() {
        view.showHint(at: CGPoint(x: 400, y: 250))
        let before = hintLayer.frame
        view.mouseMoved(with: Self.mouse(.mouseMoved, at: CGPoint(x: 500, y: 150)))
        XCTAssertEqual(hintLayer.frame.offsetBy(dx: -100, dy: 100), before, "label moved with the pointer")
        for guides in guideLayers {
            let segments = Self.segments(of: guides.path)
            XCTAssertEqual(segments.first { $0.0.y == $0.1.y }?.0.y ?? -99, 150, accuracy: 1)
            XCTAssertEqual(segments.first { $0.0.x == $0.1.x }?.0.x ?? -99, 500, accuracy: 1)
        }
    }

    /// macOS sends `mouseMoved`, `mouseEntered` and `mouseExited` to a view only
    /// when a tracking area asks for them.
    func testTheViewAsksForPointerMovesAndDisplayCrossings() {
        let options = view.trackingAreas.reduce(into: NSTrackingArea.Options()) { $0.formUnion($1.options) }
        XCTAssertTrue(options.contains(.mouseMoved))
        XCTAssertTrue(options.contains(.mouseEnteredAndExited))
    }

    // MARK: - The drag

    func testPressingTheButtonHidesLabelAndLinesButKeepsTheDimmedStill() {
        view.showHint(at: CGPoint(x: 400, y: 250))
        view.mouseDown(with: Self.mouse(.leftMouseDown, at: CGPoint(x: 100, y: 400)))
        XCTAssertTrue(hintLayer.isHidden)
        for guides in guideLayers { XCTAssertTrue(guides.isHidden) }
        XCTAssertFalse(dimLayer.isHidden)
        XCTAssertNotNil(dimLayer.path)
    }

    func testDuringTheDragOnlyTheSelectionShows() {
        view.showHint(at: CGPoint(x: 400, y: 250))
        view.mouseDown(with: Self.mouse(.leftMouseDown, at: CGPoint(x: 100, y: 400)))
        view.mouseDragged(with: Self.mouse(.leftMouseDragged, at: CGPoint(x: 300, y: 300)))
        view.mouseMoved(with: Self.mouse(.mouseMoved, at: CGPoint(x: 310, y: 290)))
        view.mouseEntered(with: Self.crossing(.mouseEntered, at: CGPoint(x: 320, y: 280)))
        XCTAssertFalse(view.hintIsShown)
        XCTAssertTrue(hintLayer.isHidden)
        for guides in guideLayers { XCTAssertTrue(guides.isHidden) }
        XCTAssertEqual(borderLayer.path?.boundingBox, CGRect(x: 100.5, y: 300.5, width: 199, height: 99),
                       "the bright frame of the dragged rectangle")
    }

    /// The overlay ends the hint on every display when any display is pressed.
    func testAPressTellsTheOverlayBeforeTheDragStarts() {
        var pressed = false
        view.onPress = { [unowned view] in
            pressed = true
            XCTAssertFalse(view!.hintIsShown)
        }
        view.showHint(at: CGPoint(x: 400, y: 250))
        view.mouseDown(with: Self.mouse(.leftMouseDown, at: CGPoint(x: 100, y: 400)))
        XCTAssertTrue(pressed)
    }

    // MARK: - Several displays

    func testOnlyTheDisplayUnderThePointerShowsTheHint() {
        let left = view!
        let right = AreaSelectionView(image: Self.image(width: 8, height: 5), size: size)
        left.showHint(at: CGPoint(x: 790, y: 250))

        left.mouseExited(with: Self.crossing(.mouseExited, at: CGPoint(x: 800, y: 250)))
        right.mouseEntered(with: Self.crossing(.mouseEntered, at: CGPoint(x: 0, y: 250)))
        XCTAssertFalse(left.hintIsShown)
        XCTAssertTrue(right.hintIsShown)
        XCTAssertTrue(Self.hintLayer(of: left).isHidden)
        XCTAssertFalse(Self.hintLayer(of: right).isHidden)

        right.mouseExited(with: Self.crossing(.mouseExited, at: CGPoint(x: 0, y: 250)))
        left.mouseEntered(with: Self.crossing(.mouseEntered, at: CGPoint(x: 800, y: 250)))
        XCTAssertTrue(left.hintIsShown)
        XCTAssertFalse(right.hintIsShown)
    }

    func testTheHintOpensOnTheDisplayUnderThePointerInItsOwnPoints() {
        // A second display left of and lower than the main one: negative origin.
        let main = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let side = CGRect(x: -2560, y: -300, width: 2560, height: 1440)
        let onSide = AreaSelectionHint.start(mouse: CGPoint(x: -2000, y: -100), displays: [main, side])
        XCTAssertEqual(onSide?.index, 1)
        XCTAssertEqual(onSide?.point, CGPoint(x: 560, y: 200))
        let onMain = AreaSelectionHint.start(mouse: CGPoint(x: 700, y: 400), displays: [main, side])
        XCTAssertEqual(onMain?.index, 0)
        XCTAssertEqual(onMain?.point, CGPoint(x: 700, y: 400))
    }

    // MARK: - What stays as it was

    func testEscCancelsWithTheHintShown() {
        var results: [CGRect?] = []
        view.onFinish = { results.append($0) }
        view.showHint(at: CGPoint(x: 400, y: 250))
        view.keyDown(with: Self.escape())
        view.cancelOperation(nil)
        XCTAssertEqual(results.count, 2)
        XCTAssertTrue(results.allSatisfy { $0 == nil })
    }

    func testReleasingUnderEightPointsCancels() {
        var results: [CGRect?] = []
        view.onFinish = { results.append($0) }
        view.mouseMoved(with: Self.mouse(.mouseMoved, at: CGPoint(x: 100, y: 100)))
        view.mouseDown(with: Self.mouse(.leftMouseDown, at: CGPoint(x: 100, y: 100)))
        view.mouseDragged(with: Self.mouse(.leftMouseDragged, at: CGPoint(x: 107, y: 150)))
        view.mouseUp(with: Self.mouse(.leftMouseUp, at: CGPoint(x: 107, y: 150)))
        XCTAssertEqual(results.count, 1)
        XCTAssertNil(results.first ?? CGRect.zero)
    }

    func testAFinishedDragGivesTheDraggedRectangle() {
        var results: [CGRect?] = []
        view.onFinish = { results.append($0) }
        view.mouseMoved(with: Self.mouse(.mouseMoved, at: CGPoint(x: 100, y: 400)))
        view.mouseDown(with: Self.mouse(.leftMouseDown, at: CGPoint(x: 100, y: 400)))
        view.mouseDragged(with: Self.mouse(.leftMouseDragged, at: CGPoint(x: 300, y: 300)))
        view.mouseUp(with: Self.mouse(.leftMouseUp, at: CGPoint(x: 300, y: 300)))
        XCTAssertEqual(results, [CGRect(x: 100, y: 300, width: 200, height: 100)])
    }

    /// The image read for text is cut from the still taken before the overlay
    /// opened, so the hint drawn over it cannot be in it.
    func testTheCroppedImageHoldsOnlyTheStill() throws {
        let still = Self.image(width: 1600, height: 1000)
        let display = CGRect(x: 0, y: 0, width: 800, height: 500)
        let overlay = AreaSelectionView(image: still, size: display.size)
        var dragged: CGRect?
        overlay.onFinish = { dragged = $0 }
        overlay.mouseMoved(with: Self.mouse(.mouseMoved, at: CGPoint(x: 300, y: 300)))
        overlay.mouseDown(with: Self.mouse(.leftMouseDown, at: CGPoint(x: 300, y: 300)))
        overlay.mouseDragged(with: Self.mouse(.leftMouseDragged, at: CGPoint(x: 400, y: 200)))
        overlay.mouseUp(with: Self.mouse(.leftMouseUp, at: CGPoint(x: 400, y: 200)))

        let snapshot = DisplaySnapshot(displayID: 1, frame: display, image: still)
        let crop = try XCTUnwrap(AreaSelection.crop(try XCTUnwrap(dragged), from: snapshot))
        XCTAssertEqual(crop.width, 200)
        XCTAssertEqual(crop.height, 200)
        XCTAssertTrue(Self.isAllWhite(crop), "no label or guide line pixels")
    }

    // MARK: - Helpers

    private var hintLayer: CALayer { Self.hintLayer(of: view) }
    /// The label's text layers, top line first (y runs up).
    private var textLines: [CATextLayer] {
        (hintLayer.sublayers ?? []).compactMap { $0 as? CATextLayer }.sorted { $0.frame.minY > $1.frame.minY }
    }

    private static func hintLayer(of view: AreaSelectionView) -> CALayer {
        view.layer!.sublayers!.first { $0.sublayers?.contains { $0 is CATextLayer } == true }!
    }

    private var shapeLayers: [CAShapeLayer] { view.layer!.sublayers!.compactMap { $0 as? CAShapeLayer } }
    private var guideLayers: [CAShapeLayer] { shapeLayers.filter { $0.lineDashPattern != nil } }
    /// The 40% dimming over the still.
    private var dimLayer: CAShapeLayer { shapeLayers.first { $0.fillColor != nil }! }
    /// The bright frame around the dragged rectangle.
    private var borderLayer: CAShapeLayer {
        shapeLayers.first { $0.fillColor == nil && $0.lineDashPattern == nil }!
    }

    private static func segments(of path: CGPath?) -> [(CGPoint, CGPoint)] {
        var segments: [(CGPoint, CGPoint)] = []
        var current = CGPoint.zero
        path?.applyWithBlock { element in
            let e = element.pointee
            switch e.type {
            case .moveToPoint: current = e.points[0]
            case .addLineToPoint:
                segments.append((current, e.points[0]))
                current = e.points[0]
            default: break
            }
        }
        return segments
    }

    private static func mouse(_ type: NSEvent.EventType, at point: CGPoint) -> NSEvent {
        NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, eventNumber: 0, clickCount: type == .mouseMoved ? 0 : 1, pressure: 0
        )!
    }

    private static func crossing(_ type: NSEvent.EventType, at point: CGPoint) -> NSEvent {
        NSEvent.enterExitEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, eventNumber: 0, trackingNumber: 0, userData: nil
        )!
    }

    private static func escape() -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53
        )!
    }

    private static func image(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    private static func isAllWhite(_ image: CGImage) -> Bool {
        let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = context.data!.bindMemory(to: UInt8.self, capacity: image.width * image.height * 4)
        return (0..<image.width * image.height * 4).allSatisfy { bytes[$0] == 255 }
    }
}
