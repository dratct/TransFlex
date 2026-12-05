import Foundation
@testable import TransFlex

/// Configurable mock with a local model catalog. Used by the majority of
/// TranslationService tests that exercise the local-preflight code path.
final class MockLLMProvider: LLMProvider, @unchecked Sendable {
    let id = "mock"
    let maxImageDim = 1024

    var capturedMessages: [ChatMessage] = []
    var capturedImage: Data?
    var capturedConfig: ProviderConfig?
    var scriptedEvents: [LLMEvent] = []
    var scriptedError: Error?
    var scriptedModels: [Model] = [Model(id: "m1", name: "Mock", supportsVision: false)]
    /// Keeps the stream open after the scripted events, like a slow provider.
    var holdsOpen = false
    /// A pause before each scripted event, so the text arrives piece by piece
    /// as a real provider streams it.
    var eventDelay: UInt64 = 0
    /// The stream a test keeps open with `holdsOpen`, to send it more later.
    private var openStream: AsyncThrowingStream<LLMEvent, Error>.Continuation?

    /// More text into the open stream, at the moment the test chooses.
    func send(_ event: LLMEvent) { openStream?.yield(event) }

    func finish() { openStream?.finish() }

    var localModels: [Model]? { scriptedModels }
    func availableModels(apiKey: String) async throws -> [Model] { scriptedModels }

    func stream(
        messages: [ChatMessage],
        image: Data?,
        config: ProviderConfig
    ) -> AsyncThrowingStream<LLMEvent, Error> {
        capturedMessages = messages
        capturedImage = image
        capturedConfig = config
        let events = scriptedEvents
        let error = scriptedError
        let holdsOpen = holdsOpen
        let eventDelay = eventDelay
        if eventDelay > 0 {
            return AsyncThrowingStream { continuation in
                Task {
                    for event in events {
                        try? await Task.sleep(nanoseconds: eventDelay)
                        continuation.yield(event)
                    }
                    if holdsOpen { return }
                    if let error { continuation.finish(throwing: error) } else { continuation.finish() }
                }
            }
        }
        return AsyncThrowingStream { continuation in
            for event in events { continuation.yield(event) }
            if holdsOpen {
                self.openStream = continuation
                return
            }
            if let error { continuation.finish(throwing: error) } else { continuation.finish() }
        }
    }
}

/// Mock provider with `localModels == nil`, simulating OpenAI-compatible
/// endpoints where the catalog requires a `/models` network fetch. Tracks
/// whether `availableModels()` is called so tests can assert it is NOT
/// invoked on the hot translate path.
final class NoLocalCatalogMockProvider: LLMProvider, @unchecked Sendable {
    let id = "no-catalog-mock"
    let maxImageDim = 1024

    var availableModelsCalled = false
    var scriptedEvents: [LLMEvent] = []
    var scriptedError: Error?

    var localModels: [Model]? { nil }

    func availableModels(apiKey: String) async throws -> [Model] {
        availableModelsCalled = true
        return []
    }

    func stream(
        messages: [ChatMessage],
        image: Data?,
        config: ProviderConfig
    ) -> AsyncThrowingStream<LLMEvent, Error> {
        let events = scriptedEvents
        let error = scriptedError
        return AsyncThrowingStream { continuation in
            for event in events { continuation.yield(event) }
            if let error { continuation.finish(throwing: error) } else { continuation.finish() }
        }
    }
}
