import CoreGraphics
import XCTest
@testable import TransFlex

/// Rects are AppKit screen coordinates: points, origin at the bottom left of
/// the main display. Each test image is red in its top half and blue in its
/// bottom half, so a crop that flips y the wrong way comes back the wrong colour.
final class AreaSelectionTests: XCTestCase {
    func testCropOnAOneTimesDisplayHasThePointSizeInPixels() throws {
        let snapshot = Self.snapshot(frame: CGRect(x: 0, y: 0, width: 100, height: 50), scale: 1)
        let image = try XCTUnwrap(AreaSelection.crop(CGRect(x: 10, y: 10, width: 20, height: 10), from: snapshot))
        XCTAssertEqual(image.width, 20)
        XCTAssertEqual(image.height, 10)
    }

    func testCropOnARetinaDisplayHasTwicePointSizeInPixels() throws {
        let snapshot = Self.snapshot(frame: CGRect(x: 0, y: 0, width: 100, height: 50), scale: 2)
        let image = try XCTUnwrap(AreaSelection.crop(CGRect(x: 10, y: 10, width: 20, height: 10), from: snapshot))
        XCTAssertEqual(image.width, 40)
        XCTAssertEqual(image.height, 20)
    }

    func testAnAreaAtTheTopOfTheScreenComesFromTheTopOfTheImage() throws {
        let snapshot = Self.snapshot(frame: CGRect(x: 0, y: 0, width: 100, height: 50), scale: 2)
        let top = try XCTUnwrap(AreaSelection.crop(CGRect(x: 0, y: 40, width: 10, height: 10), from: snapshot))
        let bottom = try XCTUnwrap(AreaSelection.crop(CGRect(x: 0, y: 0, width: 10, height: 10), from: snapshot))
        XCTAssertEqual(Self.centreColour(of: top), .red)
        XCTAssertEqual(Self.centreColour(of: bottom), .blue)
    }

    func testADisplayToTheRightCropsInItsOwnCoordinates() throws {
        let snapshot = Self.snapshot(frame: CGRect(x: 1920, y: 0, width: 1280, height: 800), scale: 1)
        let image = try XCTUnwrap(AreaSelection.crop(CGRect(x: 1930, y: 780, width: 10, height: 10), from: snapshot))
        XCTAssertEqual(image.width, 10)
        XCTAssertEqual(Self.centreColour(of: image), .red)
    }

    func testADisplayAboveCropsInItsOwnCoordinates() throws {
        let snapshot = Self.snapshot(frame: CGRect(x: 0, y: 1080, width: 1440, height: 900), scale: 2)
        let top = try XCTUnwrap(AreaSelection.crop(CGRect(x: 100, y: 1080 + 880, width: 10, height: 10), from: snapshot))
        let bottom = try XCTUnwrap(AreaSelection.crop(CGRect(x: 100, y: 1080 + 10, width: 10, height: 10), from: snapshot))
        XCTAssertEqual(top.width, 20)
        XCTAssertEqual(Self.centreColour(of: top), .red)
        XCTAssertEqual(Self.centreColour(of: bottom), .blue)
    }

    func testADisplayLeftOfTheMainOneHasANegativeOrigin() throws {
        let snapshot = Self.snapshot(frame: CGRect(x: -1440, y: -200, width: 1440, height: 900), scale: 2)
        let top = try XCTUnwrap(AreaSelection.crop(CGRect(x: -1400, y: 680, width: 10, height: 10), from: snapshot))
        let bottom = try XCTUnwrap(AreaSelection.crop(CGRect(x: -1400, y: -190, width: 10, height: 10), from: snapshot))
        XCTAssertEqual(top.width, 20)
        XCTAssertEqual(Self.centreColour(of: top), .red)
        XCTAssertEqual(Self.centreColour(of: bottom), .blue)
    }

    func testAnAreaPastTheEdgeIsCutToTheDisplay() throws {
        let snapshot = Self.snapshot(frame: CGRect(x: 0, y: 0, width: 100, height: 50), scale: 1)
        let image = try XCTUnwrap(AreaSelection.crop(CGRect(x: 90, y: 40, width: 30, height: 30), from: snapshot))
        XCTAssertEqual(image.width, 10)
        XCTAssertEqual(image.height, 10)
    }

    func testAnAreaOnAnotherDisplayGivesNothing() {
        let snapshot = Self.snapshot(frame: CGRect(x: 0, y: 0, width: 100, height: 50), scale: 1)
        XCTAssertNil(AreaSelection.crop(CGRect(x: 200, y: 10, width: 20, height: 10), from: snapshot))
    }

    func testAnAreaUnderEightPointsOnASideIsTooSmall() {
        XCTAssertTrue(AreaSelection.isTooSmall(CGRect(x: 0, y: 0, width: 7, height: 20)))
        XCTAssertTrue(AreaSelection.isTooSmall(CGRect(x: 0, y: 0, width: 20, height: 7.5)))
        XCTAssertFalse(AreaSelection.isTooSmall(CGRect(x: 0, y: 0, width: 8, height: 8)))
    }

    // MARK: - Helpers

    private enum Colour { case red, blue, other }

    private static func snapshot(frame: CGRect, scale: Int) -> DisplaySnapshot {
        let width = Int(frame.width) * scale
        let height = Int(frame.height) * scale
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        // A bitmap context's y runs up, so the top half is y >= height / 2.
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height / 2))
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: height / 2, width: width, height: height - height / 2))
        return DisplaySnapshot(displayID: 1, frame: frame, image: context.makeImage()!)
    }

    private static func centreColour(of image: CGImage) -> Colour {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        // Draw the image so that only its centre pixel lands on the 1×1 canvas.
        context.draw(image, in: CGRect(
            x: -CGFloat(image.width / 2), y: -CGFloat(image.height / 2),
            width: CGFloat(image.width), height: CGFloat(image.height)
        ))
        switch (pixel[0], pixel[1], pixel[2]) {
        case (255, 0, 0): return .red
        case (0, 0, 255): return .blue
        default: return .other
        }
    }
}
