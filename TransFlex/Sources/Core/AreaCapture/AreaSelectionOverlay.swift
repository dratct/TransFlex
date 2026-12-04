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
            panel.selectionView.onPress = { [weak self] in self?.endHints() }
            panel.selectionView.onHintShown = { [weak self, weak panel] in
                guard let panel else { return }
                self?.hideHints(except: panel)
            }
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        let start = AreaSelectionHint.start(mouse: mouse, displays: snapshots.map(\.frame))
        let keyPanel = panels[start?.index ?? 0]
        if let start { keyPanel.selectionView.showHint(at: start.point) }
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

    /// The hint has come onto `shown`'s display: one display shows it at a time.
    private func hideHints(except shown: AreaSelectionPanel) {
        for panel in panels where panel !== shown { panel.selectionView.hideHint() }
    }

    /// A drag has started: no display shows the hint again.
    private func endHints() {
        for panel in panels {
            panel.selectionView.hintsAllowed = false
            panel.selectionView.hideHint()
        }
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
        // Shown at once: while a window plays its opening zoom, the mouse events
        // AppKit sends it carry points of the smaller window, and the hint would
        // start a few points off the pointer.
        animationBehavior = .none
        isOpaque = true
        backgroundColor = .black
        contentView = selectionView
    }

    override var canBecomeKey: Bool { true }

    /// A borderless window may cover the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// One display of the overlay: its still, dimmed, the dragged rectangle, and
/// before the drag a hint beside the pointer with two guide lines through it.
final class AreaSelectionView: NSView {
    /// The finished rectangle in this view's points, or nil for a cancel.
    var onFinish: ((CGRect?) -> Void)?
    /// The press that starts a drag, so the overlay can end the hint on every
    /// display.
    var onPress: (() -> Void)?
    /// The hint has just come onto this display, so the overlay can take it
    /// off the others.
    var onHintShown: (() -> Void)?
    /// False once a drag has started on any display: the hint does not come back.
    var hintsAllowed = true
    /// Where the guide lines cross, or nil while the hint is hidden.
    private(set) var guidesCrossing: CGPoint?
    var hintIsShown: Bool { guidesCrossing != nil }

    private let image: CGImage
    private let dimLayer = CAShapeLayer()
    private let borderLayer = CAShapeLayer()
    /// The guide lines: white and black dashes in turn, seen on any still.
    private let lightGuidesLayer = CAShapeLayer()
    private let darkGuidesLayer = CAShapeLayer()
    private let hintLayer = CALayer()
    private let hintTitleLayer = CATextLayer()
    private let hintDetailLayer = CATextLayer()
    private let hintKeyLayer = CALayer()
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
        setUpHint()
        // `.activeAlways` does not deliver cursorUpdate; TransFlex is active
        // while the overlay is up.
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.cursorUpdate, .mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self
        ))
        setAccessibilityHelp("\(Self.hintTitle). Release to translate. Esc to cancel.")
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
        for layer in [dimLayer, borderLayer, lightGuidesLayer, darkGuidesLayer, hintLayer, hintTitleLayer, hintDetailLayer] {
            layer.contentsScale = scale
        }
        // Text drawn at the old scale stays blurred until it is drawn again.
        hintTitleLayer.setNeedsDisplay()
        hintDetailLayer.setNeedsDisplay()
    }

    override func layout() {
        super.layout()
        redrawSelection()
        redrawHint()
    }

    func showHint(at point: CGPoint) {
        guard hintsAllowed else { return }
        guidesCrossing = point
        redrawHint()
    }

    func hideHint() {
        guidesCrossing = nil
        redrawHint()
    }

    override func mouseMoved(with event: NSEvent) { followPointer(event) }
    override func mouseEntered(with event: NSEvent) { followPointer(event) }
    override func mouseExited(with event: NSEvent) { hideHint() }

    private func followPointer(_ event: NSEvent) {
        guard dragStart == nil else { return }
        let wasShown = hintIsShown
        showHint(at: clamped(convert(event.locationInWindow, from: nil)))
        if hintIsShown, !wasShown { onHintShown?() }
    }

    override func mouseDown(with event: NSEvent) {
        hintsAllowed = false
        hideHint()
        onPress?()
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

    // MARK: - Hint

    private static let hintTitle = "Drag a box around the text"
    private static let hintDetail = "Release to translate · esc to cancel"
    /// Shown on a keycap.
    private static let hintKey = "esc"
    private static let hintPadding = CGSize(width: 12, height: 8)
    private static let hintLineGap: CGFloat = 4
    /// How far the keycap reaches past "esc", and the extra room on both sides of it.
    private static let hintKeyInset: CGFloat = 4
    /// TransFlex green, fixed rather than the system accent: white text clears
    /// 4.5:1 on it, and not on every accent a user can pick (yellow, graphite).
    private static let hintFill = NSColor(srgbRed: 0x0E / 255, green: 0x84 / 255, blue: 0x66 / 255, alpha: 1)

    private func setUpHint() {
        for (guides, color, phase) in [(darkGuidesLayer, NSColor.black, CGFloat(6)), (lightGuidesLayer, .white, 0)] {
            guides.fillColor = nil
            guides.strokeColor = color.cgColor
            guides.lineWidth = 1
            guides.lineDashPattern = [6, 6]
            guides.lineDashPhase = phase
            layer?.addSublayer(guides)
        }
        let title = NSAttributedString(string: Self.hintTitle, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white,
        ])
        let detail = NSMutableAttributedString(string: Self.hintDetail, attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.white,
        ])
        let key = (Self.hintDetail as NSString).range(of: Self.hintKey)
        let inset = Self.hintKeyInset
        let keyFont = NSFont.systemFont(ofSize: 10.5, weight: .medium)
        detail.addAttribute(.font, value: keyFont, range: key)
        // Widen the spaces either side of the key, so its cap clears the dot and "to".
        for space in [key.location - 1, NSMaxRange(key)] {
            detail.addAttribute(.kern, value: inset, range: NSRange(location: space, length: 1))
        }
        let titleSize = title.size(), detailSize = detail.size()
        let padding = Self.hintPadding
        hintTitleLayer.string = title
        hintDetailLayer.string = detail
        hintDetailLayer.frame = CGRect(origin: CGPoint(x: padding.width, y: padding.height), size: detailSize)
        let line = CTLineCreateWithAttributedString(detail)
        let keyStart = CTLineGetOffsetForStringIndex(line, key.location, nil)
        let keyEnd = CTLineGetOffsetForStringIndex(line, NSMaxRange(key), nil)
        var ascent: CGFloat = 0
        _ = CTLineGetTypographicBounds(line, &ascent, nil, nil)
        // The text layer draws the line from its top, so the baseline sits `ascent` below it.
        // Centre the cap on the lowercase letters, which fill only the x-height above it.
        let baseline = padding.height + detailSize.height - ascent
        let keyHeight = ceil(keyFont.ascender - keyFont.descender)
        hintKeyLayer.frame = CGRect(
            x: padding.width + keyStart - inset, y: baseline + keyFont.xHeight / 2 - keyHeight / 2,
            width: keyEnd - keyStart + 2 * inset, height: keyHeight
        ).integral // whole points, so its 1 pt border is not split across two pixels
        hintKeyLayer.backgroundColor = NSColor.white.withAlphaComponent(0.22).cgColor
        hintKeyLayer.borderColor = NSColor.white.withAlphaComponent(0.28).cgColor
        hintKeyLayer.borderWidth = 1
        hintKeyLayer.cornerRadius = hintKeyLayer.frame.height / 2
        hintTitleLayer.frame = CGRect(
            origin: CGPoint(x: padding.width, y: padding.height + detailSize.height + Self.hintLineGap), size: titleSize
        )
        hintLayer.bounds = CGRect(
            x: 0, y: 0,
            width: ceil(max(titleSize.width, detailSize.width) + 2 * padding.width),
            height: ceil(titleSize.height + Self.hintLineGap + detailSize.height + 2 * padding.height)
        )
        hintLayer.backgroundColor = Self.hintFill.cgColor
        hintLayer.cornerRadius = 10
        // The white edge keeps the label apart from a dark still; the shadow, from a light one.
        hintLayer.borderColor = NSColor.white.withAlphaComponent(0.9).cgColor
        hintLayer.borderWidth = 1.5
        hintLayer.shadowColor = NSColor.black.cgColor
        hintLayer.shadowOpacity = 0.45
        hintLayer.shadowRadius = 12
        hintLayer.shadowOffset = CGSize(width: 0, height: -8)
        hintLayer.shadowPath = CGPath(roundedRect: hintLayer.bounds, cornerWidth: 10, cornerHeight: 10, transform: nil)
        hintLayer.addSublayer(hintKeyLayer)
        hintLayer.addSublayer(hintTitleLayer)
        hintLayer.addSublayer(hintDetailLayer)
        layer?.addSublayer(hintLayer)
        redrawHint()
    }

    private func redrawHint() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let point = guidesCrossing {
            // On the centre of the pointer's own pixels, so a 1 pt line is not
            // smeared over two. macOS puts a pointer at whole y in the row
            // below it (a display's top row is y == maxY), and at whole x in
            // the column to its right. Kept on the display at its edges.
            let x = min(floor(point.x), bounds.maxX - 1) + 0.5
            let y = max(ceil(point.y), bounds.minY + 1) - 0.5
            let guides = CGMutablePath()
            guides.move(to: CGPoint(x: bounds.minX, y: y))
            guides.addLine(to: CGPoint(x: bounds.maxX, y: y))
            guides.move(to: CGPoint(x: x, y: bounds.minY))
            guides.addLine(to: CGPoint(x: x, y: bounds.maxY))
            for layer in [lightGuidesLayer, darkGuidesLayer] {
                layer.frame = bounds
                layer.path = guides
                layer.isHidden = false
            }
            hintLayer.frame = AreaSelectionHint.labelFrame(pointer: point, size: hintLayer.bounds.size, in: bounds)
            hintLayer.isHidden = false
        } else {
            for layer in [lightGuidesLayer, darkGuidesLayer, hintLayer] { layer.isHidden = true }
        }
        CATransaction.commit()
    }
}
