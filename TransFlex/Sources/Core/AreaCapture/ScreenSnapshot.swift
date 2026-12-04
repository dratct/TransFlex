import AppKit
import OSLog
import ScreenCaptureKit

/// Still images of every display, taken before the selection overlay opens so
/// the user drags over the screen as it was at the press.
enum ScreenSnapshot {
    private static let logger = Logger(subsystem: "io.aiaz.transflex", category: "TranslateArea")

    /// Leaves out TransFlex's own windows. Call only with Screen Recording
    /// granted: without it ScreenCaptureKit shows macOS's own prompt.
    @MainActor
    static func captureAllDisplays() async throws -> [DisplaySnapshot] {
        let content = try await SCShareableContent.current
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownApps = content.applications.filter { $0.processID == ownPID }
        var snapshots: [DisplaySnapshot] = []
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let display = content.displays.first(where: { $0.displayID == number.uint32Value })
            else {
                // That display gets no panel and stays live; the others still work.
                logger.warning("A display has no ScreenCaptureKit match and is left out")
                continue
            }
            let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
            let configuration = SCStreamConfiguration()
            configuration.width = Int(screen.frame.width * screen.backingScaleFactor)
            configuration.height = Int(screen.frame.height * screen.backingScaleFactor)
            configuration.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
            snapshots.append(DisplaySnapshot(displayID: display.displayID, frame: screen.frame, image: image))
        }
        return snapshots
    }
}
