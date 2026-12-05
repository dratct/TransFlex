import XCTest
@testable import TransFlex

/// CONTEXT.md › Markdown view, while a translation streams: the formatted text
/// keeps up, and the last words are never left unread.
@MainActor
final class MarkdownThrottleTests: XCTestCase {
    private var clock: ManualClock!
    private var log: ParseLog!

    override func setUp() async throws {
        try await super.setUp()
        clock = ManualClock()
        log = ParseLog()
    }

    private func throttle(_ text: String) -> MarkdownThrottle {
        let clock = clock!, log = log!
        return MarkdownThrottle(
            text: text,
            interval: .milliseconds(100),
            parse: { log.parse($0) },
            now: { clock.now },
            sleep: { await clock.sleep(until: $0) }
        )
    }

    private func shown(_ throttle: MarkdownThrottle) -> String {
        MarkdownBlock.visibleText(of: throttle.blocks)
    }

    func testKeepsParsingWhileTextChangesFasterThanTheInterval() async throws {
        let throttle = throttle("a")
        XCTAssertEqual(shown(throttle), "a", "the first words show at once")

        clock.advance(by: .milliseconds(50))
        throttle.update(text: "a b", isStreaming: true)
        clock.advance(by: .milliseconds(40))
        throttle.update(text: "a b c", isStreaming: true)
        clock.advance(by: .milliseconds(40))
        try await waitUntil({ self.shown(throttle) == "a b c" }, "100 ms on, the newest words, though they keep coming")

        clock.advance(by: .milliseconds(20))
        throttle.update(text: "a b c d", isStreaming: true)
        clock.advance(by: .milliseconds(40))
        throttle.update(text: "a b c d e", isStreaming: true)
        clock.advance(by: .milliseconds(40))
        try await waitUntil({ self.shown(throttle) == "a b c d e" }, "and again 100 ms after that")

        XCTAssertEqual(log.texts, ["a", "a b c", "a b c d e"], "every 100 ms, not on every change")
        XCTAssertEqual(log.onMainThread, [true, false, false], "only the first reading holds up the main thread")
    }

    func testTheLastTextIsAlwaysParsed() async throws {
        let throttle = throttle("a")
        log.hold("a b")
        clock.advance(by: .milliseconds(150))
        throttle.update(text: "a b", isStreaming: true)
        try await waitUntil({ self.log.texts.contains("a b") }, "reading a b")

        throttle.update(text: "a b c", isStreaming: true)
        log.release()
        try await waitUntil({ self.shown(throttle) == "a b" }, "a b is read")
        clock.advance(by: .milliseconds(100))

        try await waitUntil({ self.shown(throttle) == "a b c" }, "the words that came while a b was read, with no change after them")
    }

    func testAFinishedTextParsesAtOnce() async throws {
        let throttle = throttle("a")
        log.hold("a b")
        clock.advance(by: .milliseconds(150))
        throttle.update(text: "a b", isStreaming: true)
        try await waitUntil({ self.log.texts.contains("a b") }, "reading a b")

        throttle.update(text: "a b c", isStreaming: false)

        XCTAssertEqual(shown(throttle), "a b c", "no frame without the end of the text")
        log.release()
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(shown(throttle), "a b c", "the reading that was running does not bring back older words")
        clock.advance(by: .milliseconds(200))
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(shown(throttle), "a b c")
        XCTAssertEqual(log.texts, ["a", "a b", "a b c"])
    }
}

/// Time that moves only when the test says so.
@MainActor
private final class ManualClock {
    private(set) var now = ContinuousClock.now
    private var sleepers: [(deadline: ContinuousClock.Instant, wake: CheckedContinuation<Void, Never>)] = []

    func sleep(until deadline: ContinuousClock.Instant) async {
        guard deadline > now else { return }
        await withCheckedContinuation { sleepers.append((deadline, $0)) }
    }

    func advance(by duration: Duration) {
        now += duration
        let due = sleepers.filter { $0.deadline <= now }
        sleepers.removeAll { $0.deadline <= now }
        due.forEach { $0.wake.resume() }
    }
}

/// Records each text read, and can hold one reading until released.
private final class ParseLog: @unchecked Sendable {
    private let lock = NSLock()
    private var read: [String] = []
    private var threads: [Bool] = []
    private var held: String?
    private let gate = DispatchSemaphore(value: 0)

    var texts: [String] { lock.withLock { read } }

    /// Per reading, whether it ran on the main thread.
    var onMainThread: [Bool] { lock.withLock { threads } }

    func hold(_ text: String) { lock.withLock { held = text } }

    func release() { gate.signal() }

    func parse(_ text: String) -> [MarkdownBlock] {
        let waits = lock.withLock {
            read.append(text)
            threads.append(Thread.isMainThread)
            return held == text
        }
        if waits { gate.wait() }
        return MarkdownDocument(text).blocks
    }
}
