import AppKit
import XCTest
@testable import TransFlex

/// The hint on one display of the Translate Area overlay, driven with made-up
/// mouse events. The view has no window here, so event locations are its own
/// points (y runs up).
@MainActor
final class AreaSelectionViewTests: XCTestCase {
    private var view: AreaSelectionView!

    override func setUp() async throws {
        view = AreaSelectionView(image: Self.image(), size: CGSize(width: 800, height: 500))
    }

    func testANewViewShowsNoHint() {
        XCTAssertFalse(view.hintIsShown)
        XCTAssertNil(view.guidesCrossing)
    }

    func testTheHintFollowsThePointerBeforeTheDrag() {
        view.showHint(at: CGPoint(x: 100, y: 120))
        XCTAssertTrue(view.hintIsShown)
        XCTAssertEqual(view.guidesCrossing, CGPoint(x: 100, y: 120))

        view.mouseMoved(with: Self.mouse(.mouseMoved, at: CGPoint(x: 300, y: 200)))
        XCTAssertTrue(view.hintIsShown)
        XCTAssertEqual(view.guidesCrossing, CGPoint(x: 300, y: 200))
    }

    func testPressingTheButtonHidesTheHint() {
        var presses = 0
        view.onPress = { presses += 1 }
        view.showHint(at: CGPoint(x: 100, y: 120))

        view.mouseDown(with: Self.mouse(.leftMouseDown, at: CGPoint(x: 100, y: 120)))
        XCTAssertFalse(view.hintIsShown)
        XCTAssertNil(view.guidesCrossing)
        XCTAssertEqual(presses, 1)

        view.mouseMoved(with: Self.mouse(.mouseMoved, at: CGPoint(x: 150, y: 90)))
        XCTAssertFalse(view.hintIsShown, "the hint stays hidden for the rest of the selection")
    }

    func testLeavingTheDisplayHidesItsHint() {
        view.showHint(at: CGPoint(x: 100, y: 120))
        view.mouseExited(with: Self.crossing(.mouseExited, at: CGPoint(x: 0, y: 120)))
        XCTAssertFalse(view.hintIsShown)
        XCTAssertNil(view.guidesCrossing)
    }

    func testEnteringADisplayShowsItsHint() {
        view.mouseEntered(with: Self.crossing(.mouseEntered, at: CGPoint(x: 50, y: 60)))
        XCTAssertTrue(view.hintIsShown)
        XCTAssertEqual(view.guidesCrossing, CGPoint(x: 50, y: 60))
    }

    func testWhenHintsAreNoLongerAllowedEnteringShowsNothing() {
        view.hintsAllowed = false
        view.mouseEntered(with: Self.crossing(.mouseEntered, at: CGPoint(x: 50, y: 60)))
        view.mouseMoved(with: Self.mouse(.mouseMoved, at: CGPoint(x: 70, y: 80)))
        XCTAssertFalse(view.hintIsShown)
    }

    func testTheHintAppearingOnADisplayTellsTheOverlayOnce() {
        var appearances = 0
        view.onHintShown = { appearances += 1 }
        view.mouseEntered(with: Self.crossing(.mouseEntered, at: CGPoint(x: 50, y: 60)))
        view.mouseMoved(with: Self.mouse(.mouseMoved, at: CGPoint(x: 70, y: 80)))
        XCTAssertEqual(appearances, 1, "once as the hint appears, not on every move")

        view.mouseExited(with: Self.crossing(.mouseExited, at: CGPoint(x: 0, y: 80)))
        view.mouseEntered(with: Self.crossing(.mouseEntered, at: CGPoint(x: 0, y: 80)))
        XCTAssertEqual(appearances, 2)

        view.hintsAllowed = false
        view.hideHint()
        view.mouseMoved(with: Self.mouse(.mouseMoved, at: CGPoint(x: 90, y: 100)))
        XCTAssertEqual(appearances, 2, "no hint, nothing to tell")
    }

    func testTheGuideLinesRunThroughThePointersOwnPixels() {
        // macOS puts a pointer at y = 426 in the pixel row from 425 up to 426,
        // and one at x = 300 in the column from 300 to 301.
        view.showHint(at: CGPoint(x: 300, y: 426))
        XCTAssertEqual(guideLines()?.x, 300.5)
        XCTAssertEqual(guideLines()?.y, 425.5)
    }

    func testOnTheEdgesTheGuideLinesStayOnTheDisplay() {
        view.showHint(at: CGPoint(x: 800, y: 500))
        XCTAssertEqual(guideLines()?.x, 799.5)
        XCTAssertEqual(guideLines()?.y, 499.5)

        view.showHint(at: CGPoint(x: 0, y: 0))
        XCTAssertEqual(guideLines()?.x, 0.5)
        XCTAssertEqual(guideLines()?.y, 0.5)
    }

    // MARK: - Helpers

    /// Where the shown dashed lines run: the vertical one's x and the horizontal one's y.
    private func guideLines() -> (x: CGFloat, y: CGFloat)? {
        guard let path = view.layer?.sublayers?
            .compactMap({ $0 as? CAShapeLayer })
            .first(where: { $0.lineDashPattern != nil && !$0.isHidden })?.path else { return nil }
        var points: [CGPoint] = []
        path.applyWithBlock { points.append($0.pointee.points[0]) }
        var x: CGFloat?, y: CGFloat?
        for i in stride(from: 0, to: points.count - 1, by: 2) {
            let (a, b) = (points[i], points[i + 1])
            if a.x == b.x { x = a.x } else if a.y == b.y { y = a.y }
        }
        guard let x, let y else { return nil }
        return (x, y)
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

    private static func image() -> CGImage {
        let context = CGContext(
            data: nil, width: 8, height: 5, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 5))
        return context.makeImage()!
    }
}
