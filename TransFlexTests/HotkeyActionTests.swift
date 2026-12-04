import XCTest
import KeyboardShortcuts
@testable import TransFlex

final class HotkeyActionTests: XCTestCase {
    func testOpenPopupNameStable() {
        XCTAssertEqual(KeyboardShortcuts.Name.openPopup.rawValue, "openPopup")
    }
    
    func testDefaultPopupShortcutDiffersBetweenDebugAndRelease() {
        // Debug and Release can run side by side; distinct defaults keep them from sharing a hotkey.
        XCTAssertEqual(
            KeyboardShortcuts.Name.defaultPopupShortcut(debugBuild: true),
            KeyboardShortcuts.Shortcut(.q, modifiers: [.option])
        )
        XCTAssertEqual(
            KeyboardShortcuts.Name.defaultPopupShortcut(debugBuild: false),
            KeyboardShortcuts.Shortcut(.t, modifiers: [.option])
        )
    }

    func testPresetNameEmbedsUUID() {
        let id = UUID()
        let name = KeyboardShortcuts.Name.preset(id)
        XCTAssertTrue(name.rawValue.contains(id.uuidString))
    }

    func testHotkeyActionEquality() {
        let id = UUID()
        XCTAssertEqual(HotkeyAction.openPopup, HotkeyAction.openPopup)
        XCTAssertEqual(HotkeyAction.preset(id), HotkeyAction.preset(id))
        XCTAssertNotEqual(HotkeyAction.preset(id), HotkeyAction.preset(UUID()))
    }
}

final class PresetQuickHotkeyNameTests: XCTestCase {
    func testQuickNamesAreDistinctPerPresetAndEmbedUUID() {
        let id = UUID()
        let names = KeyboardShortcuts.Name.allPresetNames(id).map(\.rawValue)
        XCTAssertEqual(Set(names).count, 4)
        XCTAssertTrue(names.allSatisfy { $0.contains(id.uuidString) })
        XCTAssertNotEqual(
            KeyboardShortcuts.Name.presetQuickPopup(id),
            KeyboardShortcuts.Name.presetQuickPopup(UUID())
        )
    }

    /// Stored under its own key, and removed with the preset's other names.
    func testTranslateAreaIsAPresetShortcut() {
        let id = UUID()
        XCTAssertEqual(KeyboardShortcuts.Name.presetQuickArea(id).rawValue, "preset-\(id.uuidString)-area")
        XCTAssertEqual(HotkeyAction.presetQuickArea(id).shortcutName, .presetQuickArea(id))
        XCTAssertTrue(KeyboardShortcuts.Name.allPresetNames(id).contains(.presetQuickArea(id)))
    }

    /// TransFlex assigns no Translate area key: the recorder starts empty.
    @MainActor
    func testTranslateAreaHasNoShortcutUntilTheUserRecordsOne() {
        let id = UUID()
        XCTAssertNil(KeyboardShortcuts.Name.presetQuickArea(id).defaultShortcut)
        XCTAssertNil(KeyboardShortcuts.getShortcut(for: .presetQuickArea(id)))
    }
}
