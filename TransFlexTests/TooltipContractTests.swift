import AppKit
import XCTest
@testable import TransFlex

/// The popup and the Replace Selection capsule float over another app, which
/// stays in front. AppKit shows a tooltip in a background app's window only
/// while that window holds the keyboard, unless the window allows it: a pinned
/// popup the user has clicked away from would show no tooltip on its icons.
@MainActor
final class TooltipContractTests: XCTestCase {
    func testThePopupShowsTooltipsWhileAnotherAppIsInFront() {
        let panel = PopupPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300))
        XCTAssertTrue(panel.allowsToolTipsWhenApplicationIsInactive)
    }

    func testTheReplaceCapsuleShowsItsTooltipWhileTheEditedAppIsInFront() {
        let hud = ReplaceHUD(escapeHold: RecordingEscapeHold())
        XCTAssertTrue(hud.panel.allowsToolTipsWhenApplicationIsInactive)
    }

    /// The header icons are named only in their tooltips, and macOS waits
    /// 1.5 s before showing one. AppKit reads this value once, so the app has
    /// registered it by the time the tests run. This pins the value, not a
    /// tooltip on screen; a value set with `defaults write` cannot stand in for it.
    func testTooltipsAppearAfterHalfASecond() {
        XCTAssertEqual(Self.registeredDelay, 500)
    }

    /// The value only counts if AppKit had not set up its tooltips before
    /// the app registered it. Reads the delay AppKit itself holds, through a
    /// private field: skipped on a macOS that lays it out differently, and
    /// where a delay set outside the app takes precedence.
    func testAppKitWaitsHalfASecondInTheLaunchedApp() throws {
        guard UserDefaults.standard.object(forKey: Self.delayKey) as? Int == Self.registeredDelay else {
            throw XCTSkip("A tooltip delay set outside the app takes precedence on this Mac")
        }
        let shared = NSSelectorFromString("sharedToolTipManager")
        guard let manager = NSClassFromString("NSToolTipManager"),
              (manager as AnyObject).responds(to: shared),
              let instance = (manager as AnyObject).perform(shared)?.takeUnretainedValue(),
              let field = class_getInstanceVariable(manager, "_toolTipDelay"),
              String(cString: ivar_getTypeEncoding(field)!) == "d" else {
            throw XCTSkip("This macOS keeps its tooltip delay elsewhere")
        }
        let delay = (Unmanaged.passUnretained(instance).toOpaque() + ivar_getOffset(field)).load(as: Double.self)
        XCTAssertEqual(delay, 0.5, accuracy: 0.001)
    }

    private static let delayKey = "NSInitialToolTipDelay"

    private static var registeredDelay: Int? {
        UserDefaults.standard.volatileDomain(forName: UserDefaults.registrationDomain)[delayKey] as? Int
    }
}
