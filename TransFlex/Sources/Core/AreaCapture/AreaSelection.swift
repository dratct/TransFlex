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
