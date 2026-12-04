import CoreGraphics
import OSLog

/// Translate Area's capture: freeze every display, let the user drag a
/// rectangle on the frozen screen, and return that part as an image.
enum AreaCapture {
    private static let logger = Logger(subsystem: "io.aiaz.transflex", category: "TranslateArea")

    enum Failure: LocalizedError, Equatable {
        case screenRecordingNotGranted
        /// ScreenCaptureKit matched none of the displays AppKit lists.
        case noDisplays

        var errorDescription: String? {
            switch self {
            case .screenRecordingNotGranted: return "TransFlex does not have the Screen Recording permission."
            case .noDisplays: return "macOS did not list any display to capture."
            }
        }
    }

    /// Nil when the user cancels. Without Screen Recording it throws before
    /// anything is captured.
    @MainActor
    static func run() async throws -> CGImage? {
        guard ScreenRecordingPermission.isGranted() else { throw Failure.screenRecordingNotGranted }
        let start = Date()
        let snapshots = try await ScreenSnapshot.captureAllDisplays()
        guard !snapshots.isEmpty else { throw Failure.noDisplays }
        let elapsedMs = Date().timeIntervalSince(start) * 1000
        logger.info("Captured \(snapshots.count, privacy: .public) displays in \(elapsedMs, privacy: .public) ms")
        guard let selection = await AreaSelectionOverlay.select(on: snapshots) else { return nil }
        return AreaSelection.crop(selection.rect, from: selection.snapshot)
    }
}
