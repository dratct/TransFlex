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
}
