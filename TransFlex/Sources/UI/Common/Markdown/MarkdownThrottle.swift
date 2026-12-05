import Foundation

/// Reads a translation as Markdown while it streams in: the newest text at
/// most once per `interval`, off the main thread. A throttle, not a debounce:
/// text that keeps arriving faster than the interval is still read every
/// interval, and the text that arrived last is always read in the end.
/// The first text, and a text that has stopped streaming, are read at once,
/// so the view never shows a frame without them.
@MainActor
final class MarkdownThrottle: ObservableObject {
    @Published private(set) var blocks: [MarkdownBlock]
    /// Counts the readings after the first, so a view can follow the text as it grows.
    @Published private(set) var reads = 0

    private let interval: Duration
    private let parse: @Sendable (String) -> [MarkdownBlock]
    private let now: () -> ContinuousClock.Instant
    private let sleep: @Sendable (ContinuousClock.Instant) async -> Void

    private var latest: String
    private var lastRead: ContinuousClock.Instant
    /// A reading waiting for its turn or running; it reads `latest` when it starts.
    private var pending: Task<Void, Never>?

    init(
        text: String,
        interval: Duration = .milliseconds(100),
        parse: @escaping @Sendable (String) -> [MarkdownBlock] = { MarkdownDocument($0).blocks },
        now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
        sleep: @escaping @Sendable (ContinuousClock.Instant) async -> Void = { try? await ContinuousClock().sleep(until: $0) }
    ) {
        self.interval = interval
        self.parse = parse
        self.now = now
        self.sleep = sleep
        latest = text
        lastRead = now()
        blocks = parse(text)
    }

    func update(text: String, isStreaming: Bool) {
        latest = text
        guard isStreaming else {
            pending?.cancel()
            pending = nil
            lastRead = now()
            blocks = parse(text)
            reads += 1
            return
        }
        guard pending == nil else { return }
        let due = lastRead + interval
        pending = Task { [weak self, sleep] in
            await sleep(due)
            await self?.readLatest()
        }
    }

    private func readLatest() async {
        guard !Task.isCancelled else { return }
        let text = latest
        lastRead = now()
        let parse = parse
        let read = await Task.detached(priority: .userInitiated) { parse(text) }.value
        // A finished text was read meanwhile; this older one must not replace it.
        guard !Task.isCancelled else { return }
        blocks = read
        reads += 1
        pending = nil
        if latest != text {
            update(text: latest, isStreaming: true)
        }
    }
}
