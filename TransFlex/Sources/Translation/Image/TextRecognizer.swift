import CoreText
import Vision

/// Reads the text in an image on this Mac with Vision. Translate Area uses it
/// for a preset that does not read images, so only the text leaves the Mac.
enum TextRecognizer {
    /// The lines Vision reads, one per line, in the order it returns them.
    static func text(in image: CGImage, priority: TaskPriority = .userInitiated) async throws -> String {
        try await Task.detached(priority: priority) {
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
        _ = try? await text(in: image, priority: .utility)
    }

    /// Only a preset with a Translate area shortcut that does not read images
    /// ever has its area read on this Mac.
    static func isNeeded(by presets: [Preset], hasAreaShortcut: (UUID) -> Bool) -> Bool {
        presets.contains { !$0.supportsVision && hasAreaShortcut($0.id) }
    }

    /// "Warm up" in black on white at 2×, drawn with Core Graphics and Core
    /// Text because the warm-up runs off the main thread.
    static func sampleImage() -> CGImage? {
        let width = 320, height = 80
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateUIFontForLanguage(.system, 30, nil)
        let text = NSAttributedString(string: "Warm up", attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font as Any,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)
        ])
        context.textPosition = CGPoint(x: 24, y: 24)
        CTLineDraw(CTLineCreateWithAttributedString(text), context)
        return context.makeImage()
    }
}
