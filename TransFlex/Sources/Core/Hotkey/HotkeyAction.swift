import Foundation
import KeyboardShortcuts

/// Discrete hotkey triggers exposed by the app.
public enum HotkeyAction: Hashable {
    case openPopup
    case preset(UUID)
    /// Translate the current selection and show only the result in the popup.
    case presetQuickPopup(UUID)
    /// Translate the current selection and paste the result over it.
    case presetQuickReplace(UUID)
    /// Translate an area of the screen the user drags over.
    case presetQuickArea(UUID)
}

extension HotkeyAction {
    /// Where `KeyboardShortcuts` stores this action's key combination.
    var shortcutName: KeyboardShortcuts.Name {
        switch self {
        case .openPopup: return .openPopup
        case .preset(let id): return .preset(id)
        case .presetQuickPopup(let id): return .presetQuickPopup(id)
        case .presetQuickReplace(let id): return .presetQuickReplace(id)
        case .presetQuickArea(let id): return .presetQuickArea(id)
        }
    }
}

extension KeyboardShortcuts.Name {
    /// Default global popup hotkey: ⌥T in Release, ⌥Q in Debug. User-rebindable in Settings → Hotkeys.
    static let openPopup: Self = {
        #if DEBUG
        let debugBuild = true
        #else
        let debugBuild = false
        #endif
        return Self("openPopup", initial: defaultPopupShortcut(debugBuild: debugBuild))
    }()

    /// Debug and Release run side by side, so they must not claim the same hotkey.
    static func defaultPopupShortcut(debugBuild: Bool) -> KeyboardShortcuts.Shortcut {
        debugBuild ? .init(.q, modifiers: [.option]) : .init(.t, modifiers: [.option])
    }

    /// Per-preset hotkey name. Stable across launches via the UUID string.
    static func preset(_ id: UUID) -> Self {
        Self("preset.\(id.uuidString)")
    }

    // KeyboardShortcuts 3.x rejects dots in names; `preset.<uuid>` predates
    // that rule and keeps its key so stored bindings survive.
    static func presetQuickPopup(_ id: UUID) -> Self {
        Self("preset-\(id.uuidString)-popup")
    }

    static func presetQuickReplace(_ id: UUID) -> Self {
        Self("preset-\(id.uuidString)-replace")
    }

    static func presetQuickArea(_ id: UUID) -> Self {
        Self("preset-\(id.uuidString)-area")
    }

    /// Every per-preset name, so add/remove paths cannot miss one.
    static func allPresetNames(_ id: UUID) -> [Self] {
        [.preset(id), .presetQuickPopup(id), .presetQuickReplace(id), .presetQuickArea(id)]
    }
}
