import CoreGraphics

/// Translate Area's capture: freeze every display, let the user drag a
/// rectangle on the frozen screen, and return that part as an image.
enum AreaCapture {
    enum Failure: Error, Equatable {
        case screenRecordingNotGranted
        /// ScreenCaptureKit matched none of the displays AppKit lists.
        case noDisplays
    }

    /// Nil when the user cancels. Without Screen Recording it throws before
    /// anything is captured.
    @MainActor
    static func run() async throws -> CGImage? {
        guard ScreenRecordingPermission.isGranted() else { throw Failure.screenRecordingNotGranted }
        let snapshots = try await ScreenSnapshot.captureAllDisplays()
        guard !snapshots.isEmpty else { throw Failure.noDisplays }
        guard let selection = await AreaSelectionOverlay.select(on: snapshots) else { return nil }
        return AreaSelection.crop(selection.rect, from: selection.snapshot)
    }
}
