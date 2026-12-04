import CoreGraphics

/// One display as it looked when Translate Area was pressed.
struct DisplaySnapshot {
    let displayID: CGDirectDisplayID
    /// The display's `NSScreen.frame`: points, AppKit global coordinates.
    let frame: CGRect
    let image: CGImage
}

/// The rectangle the user dragged, turned into pixels of a snapshot.
enum AreaSelection {
    /// A drag shorter than this on either side is a click, not a selection.
    static let minimumSide: CGFloat = 8

    static func isTooSmall(_ rect: CGRect) -> Bool {
        rect.width < minimumSide || rect.height < minimumSide
    }

    /// `rect` is in points, AppKit global coordinates (origin at the bottom
    /// left of the main display). The part outside the display is cut off; a
    /// rect wholly outside it gives nil.
    static func crop(_ rect: CGRect, from snapshot: DisplaySnapshot) -> CGImage? {
        let frame = snapshot.frame
        let local = rect.offsetBy(dx: -frame.minX, dy: -frame.minY)
            .intersection(CGRect(origin: .zero, size: frame.size))
        guard !local.isNull, !local.isEmpty else { return nil }
        let scaleX = CGFloat(snapshot.image.width) / frame.width
        let scaleY = CGFloat(snapshot.image.height) / frame.height
        // An image's rows run from the top; AppKit's y runs up from the bottom.
        let pixels = CGRect(
            x: local.minX * scaleX,
            y: (frame.height - local.maxY) * scaleY,
            width: local.width * scaleX,
            height: local.height * scaleY
        ).integral
        return snapshot.image.cropping(to: pixels)
    }
}

/// Where Translate Area's hint goes, in one display's own points (y runs up,
/// so the top edge is `maxY`).
enum AreaSelectionHint {
    /// Between the pointer and the label.
    static let gap: CGFloat = 12

    /// Above and to the left of the pointer, clear of the text a drag usually
    /// starts at the top-left corner of. Where that would leave the display,
    /// the label goes to the other side of the pointer.
    static func labelFrame(pointer: CGPoint, size: CGSize, in bounds: CGRect) -> CGRect {
        var x = pointer.x - gap - size.width
        if x < bounds.minX { x = pointer.x + gap }
        var y = pointer.y + gap
        if y + size.height > bounds.maxY { y = pointer.y - gap - size.height }
        return CGRect(
            x: min(max(x, bounds.minX), bounds.maxX - size.width),
            y: min(max(y, bounds.minY), bounds.maxY - size.height),
            width: size.width, height: size.height
        )
    }

    /// The display the pointer is on and the pointer in that display's own
    /// points, or nil when it is on none of them (a display the capture skipped
    /// has no frame here). An edge belongs where macOS puts the pointer: a
    /// display has its left column and its top row (y == maxY), not x == maxX
    /// or y == minY. `mouse` and `displays` are AppKit global coordinates.
    static func start(mouse: CGPoint, displays: [CGRect]) -> (index: Int, point: CGPoint)? {
        guard let index = displays.firstIndex(where: {
            mouse.x >= $0.minX && mouse.x < $0.maxX && mouse.y > $0.minY && mouse.y <= $0.maxY
        }) else { return nil }
        let frame = displays[index]
        return (index, CGPoint(x: mouse.x - frame.minX, y: mouse.y - frame.minY))
    }
}
