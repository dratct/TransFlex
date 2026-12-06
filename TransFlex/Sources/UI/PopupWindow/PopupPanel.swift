import AppKit

/// Floating, non-activating panel used as the translator popup.
///
/// Why a custom subclass: `NSPanel` returns `false` from `canBecomeKey` by
/// default when `.nonactivatingPanel` is set; we override so the search
/// `TextField` can receive keyboard input without stealing app focus.
final class PopupPanel: NSPanel {
    /// Called whenever the panel is hidden — covers all paths (controller
    /// `hide()`, ESC via `cancelOperation`, app-activation observer in
    /// `PopupWindowController`). The controller wires this to its
    /// `PopupHideClock` so the user-configured `PopupResetPolicy` sees
    /// an accurate "time since last hide".
    var onHide: (() -> Void)?
    /// ⌘C handler; returns true when it consumed the key.
    var onCopyCommand: (() -> Bool)?
    /// ⌘, — the controller picks the tab from the popup's state.
    var onOpenSettings: (() -> Void)?
    /// ⌘↩ handler; returns true when it consumed the key.
    var onTranslateAgainCommand: (() -> Bool)?
    /// ⌘P — pins or unpins the popup.
    var onPinCommand: (() -> Void)?
    /// ⌘M — shows the Translation as Markdown or as plain text.
    var onMarkdownCommand: (() -> Void)?

    init(contentRect: NSRect) {
        // Borderless panel — no `.titled`, so AppKit draws no titlebar, no
        // hairline separator, no traffic-light area. Resize is still allowed
        // via `.resizable`; `.nonactivatingPanel` keeps focus in the host app.
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )

        self.level = .floating
        self.isFloatingPanel = true
        self.becomesKeyOnlyIfNeeded = true
        self.hidesOnDeactivate = false
        self.isMovableByWindowBackground = true
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        self.hasShadow = true
        self.isReleasedWhenClosed = false
        self.backgroundColor = .clear
        // The app stays in the background behind the popup. AppKit then shows
        // tooltips only while the panel holds the keyboard: a pinned popup the
        // user has clicked away from would name none of its icons.
        self.allowsToolTipsWhenApplicationIsInactive = true
    }

    /// How often the keyboard was asked for. A locked or headless screen
    /// refuses key status, so tests count the requests instead.
    private(set) var keyRequests = 0

    override func makeKey() {
        keyRequests += 1
        super.makeKey()
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Single chokepoint for hide notifications. AppKit calls `orderOut` from
    /// every dismiss path (our subclass methods, controller, system) so this
    /// override guarantees `onHide` fires exactly once per real transition
    /// to hidden — no events when the panel was already hidden.
    override func orderOut(_ sender: Any?) {
        let wasVisible = isVisible
        super.orderOut(sender)
        if wasVisible { onHide?() }
    }

    /// Esc, whatever holds focus; the controller decides what it does.
    var onEscape: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        if let onEscape { onEscape() } else { orderOut(nil) }
    }

    /// Esc is caught here, before the responder chain: a focused text view
    /// turns it into `complete:` and it would never reach `cancelOperation`.
    /// An input method composing text (Vietnamese Telex) still gets it first.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53,
           event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
           (firstResponder as? NSTextView)?.hasMarkedText() != true,
           let onEscape {
            onEscape()
            return
        }
        if event.type == .leftMouseDown { willPress(at: event.locationInWindow) }
        super.sendEvent(event)
    }

    /// A press anywhere but the drag area gives the popup the keyboard.
    /// `becomesKeyOnlyIfNeeded` alone brings it only for a press on a text
    /// field, so a pinned popup with nothing to type into ignored ⌘I and ⌘C.
    /// Dragging the popup aside leaves the keyboard with the other app.
    func willPress(at locationInWindow: NSPoint) {
        guard let content = contentView else { return }
        let hit = content.hitTest(content.superview?.convert(locationInWindow, from: nil) ?? locationInWindow)
        if !(hit is WindowDragView) { makeKey() }
    }

    // Intentionally NOT overriding `resignKey` to dismiss: window-key
    // changes fire for same-process child UI (Settings, NSOpenPanel,
    // NSAlert, Welcome wizard) which would dismiss the popup unexpectedly.
    // Dismissal is driven by app-level activation in `PopupWindowController`.

    /// `⌘,` fallback. SwiftUI `.keyboardShortcut` on a Button can be eaten by
    /// a focused TextEditor, and `.nonactivatingPanel` apps don't route the
    /// shortcut via the system menu bar, so intercept directly at panel level.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if mods == .command, event.charactersIgnoringModifiers == "," {
            if let onOpenSettings { onOpenSettings() } else { AppCommands.openSettings() }
            return true
        }
        if mods == .command, event.charactersIgnoringModifiers == "p", let onPinCommand {
            onPinCommand()
            return true
        }
        if mods == .command, event.charactersIgnoringModifiers == "m", let onMarkdownCommand {
            onMarkdownCommand()
            return true
        }
        // Checked before the responder chain, so a text selection in the
        // result cannot turn ⌘C into a partial copy.
        if mods == .command, event.charactersIgnoringModifiers == "c", onCopyCommand?() == true {
            return true
        }
        // A SwiftUI shortcut on a hidden button never fired here, and the
        // stacked layout has no visible Translate again button to carry one.
        if mods == .command, event.keyCode == 36 || event.keyCode == 76,
           onTranslateAgainCommand?() == true {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
