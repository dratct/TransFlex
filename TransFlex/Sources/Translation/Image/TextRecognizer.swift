import AppKit
import Vision

/// Reads the text in an image on this Mac with Vision. Translate Area uses it
/// for a preset that does not read images, so only the text leaves the Mac.
enum TextRecognizer {
    /// The lines Vision reads, one per line, in the order it returns them.
    static func text(in image: CGImage) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.automaticallyDetectsLanguage = true
            request.usesLanguageCorrection = true
            try VNImageRequestHandler(cgImage: image).perform([request])
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            return joinedText(lines)
        }.value
    }

    static func joinedText(_ lines: [String]) -> String {
        lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// The first request of a newly installed app loads Vision's models, which
    /// took about 40 s on an M2. One throwaway request after launch keeps that
    /// wait out of the user's first Translate Area.
    static func warmUp() async {
        guard let image = sampleImage() else { return }
        _ = try? await text(in: image)
    }

    private static func sampleImage() -> CGImage? {
        let size = NSSize(width: 160, height: 40)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        NSAttributedString(string: "Warm up", attributes: [
            .font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.black
        ]).draw(at: NSPoint(x: 12, y: 12))
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }
}
