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

    // MARK: - Helpers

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
