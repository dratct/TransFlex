import AppKit

/// macOS's Screen Recording grant, which Translate Area needs to read the
/// screen. Checking never prompts; only `openSettings` does.
enum ScreenRecordingPermission {
    static func isGranted() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// Puts TransFlex in the Settings list (macOS adds an app only once it has
    /// asked), then opens that list.
    static func openSettings() {
        _ = CGRequestScreenCaptureAccess()
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        else { return }
        NSWorkspace.shared.open(url)
    }

    /// The name of the list in System Settings › Privacy & Security.
    static var settingsPaneName: String {
        let sequoia = OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0)
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(sequoia)
            ? "Screen & System Audio Recording"
            : "Screen Recording"
    }
}
