import XCTest
@testable import TransFlex

final class ScreenRecordingPermissionTests: XCTestCase {
    /// The permission card names the list the way System Settings titles it:
    /// macOS 15 renamed it.
    func testThePaneIsNamedAsSystemSettingsShowsIt() {
        let sequoia = OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0)
        if ProcessInfo.processInfo.isOperatingSystemAtLeast(sequoia) {
            XCTAssertEqual(ScreenRecordingPermission.settingsPaneName, "Screen & System Audio Recording")
        } else {
            XCTAssertEqual(ScreenRecordingPermission.settingsPaneName, "Screen Recording")
        }
    }
}

/// Sparkle offers an update only to a Mac at least this version, so a
/// macOS 13 user is never offered a build that cannot open.
final class MinimumMacOSTests: XCTestCase {
    func testTheAppDeclaresMacOS14AsItsMinimum() {
        XCTAssertEqual(Bundle.main.infoDictionary?["LSMinimumSystemVersion"] as? String, "14.0")
    }
}
