import AppKit
import QuartzCore

/// The full-screen layer Translate Area drags on: one panel per display,
/// showing that display's snapshot dimmed, with the dragged rectangle shown
/// undimmed. TransFlex becomes the active app while it is up, for Esc and the
/// crosshair, and hands the keyboard back to the app that was in front when it
/// ends, so the popup that follows opens over that app as it does for
/// Translate Selection. ⌘Tab ends it too, and leaves the keyboard where the
/// user sent it.
@MainActor
final class AreaSelectionOverlay {
    struct Selection {
        /// Points, AppKit global coordinates.
        let rect: CGRect
        let snapshot: DisplaySnapshot
    }

    /// Nil when the user presses Esc, clicks without dragging, switches app,
    /// or a display is added, removed or rearranged.
    static func select(on snapshots: [DisplaySnapshot]) async -> Selection? {
        guard !snapshots.isEmpty else { return nil }
        let overlay = AreaSelectionOverlay(snapshots: snapshots)
        let selection = await withCheckedContinuation { overlay.open(continuation: $0) }
        if !overlay.endedByAppSwitch { await overlay.giveBackKeyboard() }
        return selection
    }

    private let snapshots: [DisplaySnapshot]
    private let appInFront = NSWorkspace.shared.frontmostApplication
    /// Kept until `select` returns: a panel may still be inside the event
    /// that ended the selection.
    private var panels: [AreaSelectionPanel] = []
    private var continuation: CheckedContinuation<Selection?, Never>?
    private var observers: [NSObjectProtocol] = []
    private var endedByAppSwitch = false

    private init(snapshots: [DisplaySnapshot]) {
        self.snapshots = snapshots
    }

    private func open(continuation: CheckedContinuation<Selection?, Never>) {
        self.continuation = continuation
        NSApp.activate(ignoringOtherApps: true)
        let mouse = NSEvent.mouseLocation
        for snapshot in snapshots {
            let panel = AreaSelectionPanel(snapshot: snapshot)
            panel.selectionView.onFinish = { [weak self] local in
                let rect = local?.offsetBy(dx: snapshot.frame.minX, dy: snapshot.frame.minY)
                self?.finish(rect.map { Selection(rect: $0, snapshot: snapshot) })
            }
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        let keyPanel = panels.first { $0.frame.contains(mouse) } ?? panels[0]
        keyPanel.makeKeyAndOrderFront(nil)
        keyPanel.makeFirstResponder(keyPanel.selectionView)
        NSCursor.crosshair.set()
        // A panel above every app would otherwise stay up, and keep the mouse,
        // after ⌘Tab hands the keyboard to another app.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.endedByAppSwitch = true
                self?.finish(nil)
            }
        })
        // The stills and the panels' frames no longer match the displays.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish(nil) }
        })
    }

    private func finish(_ selection: Selection?) {
        guard let continuation else { return }
        self.continuation = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        for panel in panels { panel.orderOut(nil) }
        NSCursor.arrow.set()
        continuation.resume(returning: selection)
    }

    /// Activation is asynchronous; waiting for it keeps the popup's own
    /// `makeKey` from racing the app coming back.
    private func giveBackKeyboard() async {
        guard let app = appInFront, app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              !app.isTerminated
        else { return }
        app.activate()
        for _ in 0..<25 where !app.isActive {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }
}

private final class AreaSelectionPanel: NSPanel {
    let selectionView: AreaSelectionView

    init(snapshot: DisplaySnapshot) {
        selectionView = AreaSelectionView(image: snapshot.image, size: snapshot.frame.size)
        super.init(contentRect: snapshot.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        hasShadow = false
        isOpaque = true
        backgroundColor = .black
        contentView = selectionView
    }

    override var canBecomeKey: Bool { true }

    /// A borderless window may cover the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class AreaSelectionView: NSView {
    /// The finished rectangle in this view's points, or nil for a cancel.
    var onFinish: ((CGRect?) -> Void)?

    private let image: CGImage
    private let dimLayer = CAShapeLayer()
    private let borderLayer = CAShapeLayer()
    private var dragStart: CGPoint?
    private var selection: CGRect? {
        didSet { redrawSelection() }
    }

    init(image: CGImage, size: CGSize) {
        self.image = image
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        needsDisplay = true
        dimLayer.fillColor = NSColor.black.withAlphaComponent(0.4).cgColor
        dimLayer.fillRule = .evenOdd
        borderLayer.fillColor = nil
        borderLayer.strokeColor = NSColor.white.cgColor
        borderLayer.lineWidth = 1
        layer?.addSublayer(dimLayer)
        layer?.addSublayer(borderLayer)
        // `.activeAlways` does not deliver cursorUpdate; TransFlex is active
        // while the overlay is up.
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.cursorUpdate, .activeInActiveApp, .inVisibleRect], owner: self
        ))
        redrawSelection()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    /// The still is the layer's contents; nothing is drawn with `draw(_:)`.
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.contents = image
        layer?.contentsGravity = .resize
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        matchBackingScale()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        matchBackingScale()
    }

    /// Layers added by hand do not follow the window's scale on their own.
    private func matchBackingScale() {
        let scale = window?.backingScaleFactor ?? 2
        dimLayer.contentsScale = scale
        borderLayer.contentsScale = scale
    }

    override func layout() {
        super.layout()
        redrawSelection()
    }

    override func mouseDown(with event: NSEvent) {
        dragStart = clamped(convert(event.locationInWindow, from: nil))
        selection = nil
    }

    /// The window that got the mouse-down keeps the drag even past its display,
    /// so the rectangle stays on the display where it started.
    override func mouseDragged(with event: NSEvent) {
        guard let dragStart else { return }
        let point = clamped(convert(event.locationInWindow, from: nil))
        selection = CGRect(
            x: min(dragStart.x, point.x), y: min(dragStart.y, point.y),
            width: abs(point.x - dragStart.x), height: abs(point.y - dragStart.y)
        )
    }

    override func mouseUp(with event: NSEvent) {
        guard dragStart != nil else { return }
        dragStart = nil
        guard let selection, !AreaSelection.isTooSmall(selection) else {
            onFinish?(nil)
            return
        }
        onFinish?(selection)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onFinish?(nil) } else { super.keyDown(with: event) }
    }

    override func cancelOperation(_ sender: Any?) { onFinish?(nil) }

    private func clamped(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, bounds.minX), bounds.maxX), y: min(max(point.y, bounds.minY), bounds.maxY))
    }

    private func redrawSelection() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dimLayer.frame = bounds
        borderLayer.frame = bounds
        let dim = CGMutablePath()
        dim.addRect(bounds)
        if let selection {
            dim.addRect(selection)
            // Under 1 pt on a side, insetting gives a null rect.
            borderLayer.path = selection.width >= 1 && selection.height >= 1
                ? CGPath(rect: selection.insetBy(dx: 0.5, dy: 0.5), transform: nil)
                : nil
        } else {
            borderLayer.path = nil
        }
        dimLayer.path = dim
        CATransaction.commit()
    }
}
