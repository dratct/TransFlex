import XCTest
@testable import TransFlex

@MainActor
final class PopupViewModelTests: XCTestCase {
    private var presetStore: PresetStore!
    private var tempDir: URL!
    private var fileURL: URL!
    private var service: TranslationService!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PopupViewModelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        fileURL = tempDir.appendingPathComponent("presets.json")
        presetStore = PresetStore(fileURL: fileURL)
        try DefaultPresets.seedIfNeeded(into: presetStore)

        service = TranslationService(
            provider: { _ in fatalError("Not expected to run translation") },
            apiKey: { _ in "" }
        )
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempDir)
        try await super.tearDown()
    }

    func testInitDefaultsToFirstPreset() {
        let vm = PopupViewModel(
            translationService: service,
            presetStore: presetStore
        )
        XCTAssertEqual(vm.selectedPresetID, presetStore.presets.first?.id)
    }

    func testResetPreservesSelectedPreset() {
        let vm = PopupViewModel(
            translationService: service,
            presetStore: presetStore
        )
        XCTAssertEqual(vm.selectedPresetID, presetStore.presets.first?.id)

        if presetStore.presets.count > 1 {
            let secondPresetID = presetStore.presets[1].id
            vm.switchPreset(secondPresetID)
            XCTAssertEqual(vm.selectedPresetID, secondPresetID)

            vm.reset()
            XCTAssertEqual(vm.selectedPresetID, secondPresetID)
        }
    }

    func testTogglePinFlips() {
        let vm = PopupViewModel(translationService: service, presetStore: presetStore)
        XCTAssertFalse(vm.isPinned)

        vm.togglePin()
        XCTAssertTrue(vm.isPinned)

        vm.togglePin()
        XCTAssertFalse(vm.isPinned)
    }

    func testUnpinClearsThePin() {
        let vm = PopupViewModel(translationService: service, presetStore: presetStore)
        vm.togglePin()

        vm.unpin()

        XCTAssertFalse(vm.isPinned)
    }
}

@MainActor
final class PopupViewModelQuickModeTests: XCTestCase {
    private var presetStore: PresetStore!
    private var tempDir: URL!
    private var provider: MockLLMProvider!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PopupViewModelQuickModeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        presetStore = PresetStore(fileURL: tempDir.appendingPathComponent("presets.json"))
        try DefaultPresets.seedIfNeeded(into: presetStore)
        provider = MockLLMProvider()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempDir)
        try await super.tearDown()
    }

    private func makeViewModel(hasAPIKey: @escaping (Preset) -> Bool = { _ in true }) -> PopupViewModel {
        let provider = provider!
        let service = TranslationService(provider: { _ in provider }, apiKey: { _ in "" })
        return PopupViewModel(
            translationService: service,
            presetStore: presetStore,
            pasteboard: PasteboardHelper(pasteboard: NSPasteboard(name: .init("PopupVMQuick-\(UUID().uuidString)"))),
            hasAPIKey: hasAPIKey
        )
    }

    // MARK: Pin

    /// The window controller decides when a pin ends; a new session in the
    /// view model must not end it on the way.
    func testNewSelectionKeepsPin() throws {
        let vm = makeViewModel(hasAPIKey: { _ in false })
        let presetID = try XCTUnwrap(vm.selectedPresetID)
        vm.togglePin()

        vm.startQuickTranslation(text: "hello", presetID: presetID)
        XCTAssertTrue(vm.isPinned, "a selection shortcut keeps the pin")

        vm.openPopup(keepingDraft: false)
        XCTAssertTrue(vm.isPinned, "reopening keeps the pin")

        vm.reset()
        XCTAssertTrue(vm.isPinned, "a reset keeps the pin")
    }

    // MARK: Missing key (audit D2)

    func testMissingKeyShowsNoticeInsteadOfSending() throws {
        let vm = makeViewModel(hasAPIKey: { _ in false })
        let preset = try XCTUnwrap(vm.selectedPreset)
        vm.inputText = "hello"

        vm.translate()

        XCTAssertEqual(vm.state, .missingKey(providerID: preset.providerID))
        XCTAssertEqual(vm.inputText, "hello", "the user's text stays")
        XCTAssertNil(provider.capturedConfig, "nothing is sent without a key")
    }

    func testBackToTextFromMissingKeyReturnsToTheEditor() {
        let vm = makeViewModel(hasAPIKey: { _ in false })
        vm.inputText = "hello"
        vm.translate()

        vm.dismissError()

        XCTAssertEqual(vm.state, .idle)
        XCTAssertEqual(vm.inputText, "hello")
    }

    func testSelectionWithoutKeyShowsTheNoticeInTheOutputOnlyPopup() throws {
        let vm = makeViewModel(hasAPIKey: { _ in false })
        let target = try XCTUnwrap(presetStore.presets.last)

        vm.startQuickTranslation(text: "Hello", presetID: target.id)

        XCTAssertTrue(vm.isOutputOnly)
        XCTAssertEqual(vm.state, .missingKey(providerID: target.providerID))
    }

    func testQuickTranslationShowsOnlyOutputAndTranslatesSelection() async throws {
        provider.scriptedEvents = [.textDelta("Bonjour"), .stop(reason: .complete)]
        let vm = makeViewModel()
        let target = try XCTUnwrap(presetStore.presets.last?.id)

        vm.startQuickTranslation(text: "Hello", presetID: target)

        XCTAssertTrue(vm.isOutputOnly)
        XCTAssertEqual(vm.selectedPresetID, target)
        XCTAssertEqual(vm.inputText, "Hello")
        try await waitUntil({ vm.state == .done(result: "Bonjour") })
        XCTAssertEqual(vm.state, .done(result: "Bonjour"))
    }

    // MARK: Translate again from History

    func testTranslateAgainUsesSavedPresetAndText() async throws {
        provider.scriptedEvents = [.textDelta("Xin chao"), .stop(reason: .complete)]
        let vm = makeViewModel()
        let saved = try XCTUnwrap(presetStore.presets.last)
        XCTAssertNotEqual(vm.selectedPresetID, saved.id, "the saved preset is not the one already selected")
        vm.presentQuickError("earlier selection failed", presetID: saved.id)
        XCTAssertTrue(vm.isOutputOnly)
        vm.switchPreset(try XCTUnwrap(presetStore.presets.first?.id))

        vm.translateAgain(text: "Hello", presetID: saved.id)

        XCTAssertFalse(vm.isOutputOnly, "the full popup, with the source text, not the output-only one")
        XCTAssertEqual(vm.selectedPresetID, saved.id)
        XCTAssertEqual(vm.inputText, "Hello")
        try await waitUntil({ vm.state == .done(result: "Xin chao") })
        XCTAssertEqual(vm.state, .done(result: "Xin chao"))
        XCTAssertEqual(provider.capturedMessages.last?.content, "Hello")
    }

    // MARK: Footer cost, written like History

    private func footerAfterTranslating(with preset: Preset) async throws -> String? {
        provider.scriptedEvents = [.textDelta("Xin chao"), .usage(input: 40, output: 56), .stop(reason: .complete)]
        let vm = makeViewModel()
        vm.switchPreset(preset.id)
        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ vm.state == .done(result: "Xin chao") })
        XCTAssertEqual(vm.state, .done(result: "Xin chao"))
        return vm.costEstimate
    }

    func testFooterShowsTotalTokensThenDollarCost() async throws {
        let priced = try XCTUnwrap(presetStore.presets.first { $0.modelID == "gpt-4o" })

        // gpt-4o: 40 in × $0.0025/1k + 56 out × $0.01/1k = $0.00066
        let footer = try await footerAfterTranslating(with: priced)

        XCTAssertEqual(footer, "96 tokens · $0.0007")
    }

    func testFooterShowsOnlyTokensWhenTheModelHasNoPrice() async throws {
        var unpriced = try XCTUnwrap(presetStore.presets.first)
        unpriced.modelID = "gpt-6-luna"
        try presetStore.update(unpriced)

        let footer = try await footerAfterTranslating(with: unpriced)

        XCTAssertEqual(footer, "96 tokens · price unknown")
    }

    func testShowInputLeavesOutputOnlyAndNotifiesOnce() throws {
        let vm = makeViewModel()
        var notified = 0
        vm.onShowInput = { notified += 1 }
        vm.presentQuickError("No text selected.", presetID: try XCTUnwrap(presetStore.presets.first?.id))
        XCTAssertTrue(vm.isOutputOnly)
        XCTAssertEqual(vm.state, .error(message: "No text selected.", partial: nil))

        vm.showInput()
        vm.showInput()

        XCTAssertFalse(vm.isOutputOnly)
        XCTAssertEqual(notified, 1)
    }

    func testNewAndDismissFromQuickErrorRestoreFullPopup() throws {
        let vm = makeViewModel()
        var notified = 0
        vm.onShowInput = { notified += 1 }
        let id = try XCTUnwrap(presetStore.presets.first?.id)

        vm.presentQuickError("x", presetID: id)
        vm.startNewTranslation()
        XCTAssertFalse(vm.isOutputOnly)
        XCTAssertEqual(notified, 1)

        vm.presentQuickError("x", presetID: id)
        vm.dismissError()
        XCTAssertFalse(vm.isOutputOnly)
        XCTAssertEqual(vm.state, .idle)
        XCTAssertEqual(notified, 2)
    }

    // MARK: Draft rule (CONTEXT.md)

    func testPopupDraftComesBackAfterSelectionWhenKept() throws {
        let vm = makeViewModel()
        let draftPreset = try XCTUnwrap(presetStore.presets.first?.id)
        let shortcutPreset = try XCTUnwrap(presetStore.presets.last?.id)
        vm.switchPreset(draftPreset)
        vm.inputText = "half-typed draft"

        vm.presentQuickError("No text selected.", presetID: shortcutPreset)
        XCTAssertEqual(vm.selectedPresetID, shortcutPreset)
        XCTAssertEqual(vm.inputText, "", "the Output-only popup never shows the Draft")

        vm.openPopup(keepingDraft: true)

        XCTAssertFalse(vm.isOutputOnly)
        XCTAssertEqual(vm.inputText, "half-typed draft")
        XCTAssertEqual(vm.selectedPresetID, draftPreset)
        XCTAssertEqual(vm.state, .idle)
    }

    func testPopupResultComesBackWithItsDraft() throws {
        let vm = makeViewModel()
        vm.inputText = "hello"
        vm.state = .done(result: "xin chào")

        vm.presentQuickError("x", presetID: try XCTUnwrap(presetStore.presets.last?.id))
        vm.openPopup(keepingDraft: true)

        XCTAssertEqual(vm.inputText, "hello")
        XCTAssertEqual(vm.state, .done(result: "xin chào"))
    }

    func testPopupStartsEmptyAfterSelectionWhenCleared() throws {
        let vm = makeViewModel()
        let draftPreset = try XCTUnwrap(presetStore.presets.first?.id)
        vm.switchPreset(draftPreset)
        vm.inputText = "old draft"
        vm.state = .done(result: "cũ")

        vm.presentQuickError("x", presetID: try XCTUnwrap(presetStore.presets.last?.id))
        vm.openPopup(keepingDraft: false)

        XCTAssertFalse(vm.isOutputOnly)
        XCTAssertEqual(vm.inputText, "")
        XCTAssertEqual(vm.state, .idle)
        XCTAssertEqual(vm.selectedPresetID, draftPreset, "the preset is a choice, not part of the Draft")
    }

    func testPopupNeverInheritsTheSelectionResult() throws {
        let vm = makeViewModel()

        vm.presentQuickError("No text selected.", presetID: try XCTUnwrap(presetStore.presets.last?.id))
        vm.openPopup(keepingDraft: true)

        XCTAssertEqual(vm.state, .idle)
        XCTAssertEqual(vm.inputText, "")
    }

    func testTwoSelectionsInARowStillHandBackTheFirstDraft() throws {
        let vm = makeViewModel()
        let last = try XCTUnwrap(presetStore.presets.last?.id)
        vm.inputText = "draft"

        vm.presentQuickError("x", presetID: last)
        vm.presentQuickError("y", presetID: last)
        vm.openPopup(keepingDraft: true)

        XCTAssertEqual(vm.inputText, "draft")
    }

    func testReopeningThePopupClearsOnlyWhenTold() {
        let vm = makeViewModel()
        vm.inputText = "draft"

        vm.openPopup(keepingDraft: true)
        XCTAssertEqual(vm.inputText, "draft")

        vm.openPopup(keepingDraft: false)
        XCTAssertEqual(vm.inputText, "")
    }

    func testShowInputTurnsTheSelectionIntoThePopup() throws {
        let vm = makeViewModel()
        vm.inputText = "older draft"
        vm.presentQuickError("x", presetID: try XCTUnwrap(presetStore.presets.last?.id))
        vm.inputText = "selected text"

        vm.showInput()
        vm.openPopup(keepingDraft: true)

        XCTAssertEqual(vm.inputText, "selected text")
    }

    // MARK: Attaching images

    private static func makeImage() -> NSImage {
        NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
    }

    private func imageViewModel(vision: Bool, clipboardImage: Bool) throws -> PopupViewModel {
        if vision {
            var preset = try XCTUnwrap(presetStore.presets.first)
            preset.supportsVision = true
            try presetStore.update(preset)
        }
        let board = NSPasteboard(name: .init("PopupVMImage-\(UUID().uuidString)"))
        board.clearContents()
        if clipboardImage { board.writeObjects([Self.makeImage()]) }
        let service = TranslationService(provider: { [provider] _ in provider! }, apiKey: { _ in "" })
        return PopupViewModel(translationService: service, presetStore: presetStore, pasteboard: PasteboardHelper(pasteboard: board))
    }

    func testAttachOnPresetWithoutVisionExplainsInsteadOfAttaching() throws {
        let vm = try imageViewModel(vision: false, clipboardImage: false)
        XCTAssertFalse(try XCTUnwrap(vm.selectedPreset).supportsVision)

        vm.attachImage(Self.makeImage(), source: .paste)

        XCTAssertNil(vm.attachedImage)
        XCTAssertEqual(vm.state, .idle, "a failed attach is a note, not an error state")
        let message = try XCTUnwrap(vm.attachError)
        XCTAssertTrue(message.contains("Reads images"), message)
    }

    func testPasteImageTranslatesAtOnce() async throws {
        provider.scriptedEvents = [.textDelta("Bonjour"), .stop(reason: .complete)]
        let vm = try imageViewModel(vision: true, clipboardImage: true)

        vm.pasteImageAndTranslate()

        XCTAssertNotNil(vm.attachedImage)
        try await waitUntil({ vm.state == .done(result: "Bonjour") })
        XCTAssertEqual(vm.state, .done(result: "Bonjour"))
        XCTAssertNotNil(provider.capturedImage, "the pasted image was sent")
    }

    func testPasteImageWhenPresetCannotReadImagesDoesNotSend() async throws {
        let vm = try imageViewModel(vision: false, clipboardImage: true)

        vm.pasteImageAndTranslate()
        try await Task.sleep(nanoseconds: 20_000_000)

        XCTAssertNil(provider.capturedConfig, "nothing is sent")
        XCTAssertEqual(vm.state, .idle)
        XCTAssertNotNil(vm.attachError)
    }

    func testAttachFailureKeepsStateAndText() throws {
        let vm = try imageViewModel(vision: true, clipboardImage: false)
        vm.inputText = "typed"
        vm.state = .done(result: "Bonjour")

        vm.pasteImageFromClipboard()

        XCTAssertEqual(vm.attachError, "Clipboard does not contain an image.")
        XCTAssertEqual(vm.state, .done(result: "Bonjour"))
        XCTAssertEqual(vm.inputText, "typed")
    }

    func testTypingClearsAttachError() throws {
        let vm = try imageViewModel(vision: true, clipboardImage: false)
        vm.pasteImageFromClipboard()
        XCTAssertNotNil(vm.attachError)

        vm.inputText = "a"

        XCTAssertNil(vm.attachError)
    }

    func testRemovingImageRestoresTypedText() throws {
        let vm = try imageViewModel(vision: true, clipboardImage: false)
        vm.inputText = "typed"

        vm.attachImage(Self.makeImage(), source: .paste)
        XCTAssertNotNil(vm.attachedImage)
        XCTAssertEqual(vm.inputText, "")
        vm.removeAttachedImage()

        XCTAssertEqual(vm.inputText, "typed")
    }

    func testDropZoneRejectsOversizedFileWithReason() {
        XCTAssertEqual(ImageDropRules.rejection(forFileSize: ImageTranslationCoordinator.maxFileSizeBytes + 1),
                       "Image is too large (max 20 MB).")
        XCTAssertNil(ImageDropRules.rejection(forFileSize: 1_024))
    }

    // MARK: Stop

    private func streamingViewModel(received: String, history: HistoryStore? = nil) async throws -> PopupViewModel {
        provider.scriptedEvents = received.isEmpty ? [] : [.textDelta(received)]
        provider.holdsOpen = true
        let vm = makeViewModel()
        vm.historyStore = history
        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ vm.state == .streaming(accumulated: received) })
        XCTAssertEqual(vm.state, .streaming(accumulated: received))
        return vm
    }

    func testStopKeepsReceivedTextAsStoppedResult() async throws {
        let vm = try await streamingViewModel(received: "Bonj")

        vm.stop()

        XCTAssertEqual(vm.state, .done(result: "Bonj", stopped: true))
        XCTAssertTrue(vm.copyResultIfShown(), "Copy works on a stopped result")
    }

    func testStopBeforeAnyTextReturnsToIdle() async throws {
        let vm = try await streamingViewModel(received: "")

        vm.stop()

        XCTAssertEqual(vm.state, .idle)
    }

    func testStopWhileReadingTextClosesThePopup() throws {
        let vm = makeViewModel()
        var dismissed = 0
        vm.onDismissRequest = { dismissed += 1 }
        vm.presentReadingText(presetID: try XCTUnwrap(presetStore.presets.first).id)
        XCTAssertEqual(vm.state, .readingText)
        XCTAssertTrue(vm.isOutputOnly)

        vm.stop()

        XCTAssertEqual(dismissed, 1)
        vm.popupDidHide()
        XCTAssertEqual(vm.state, .idle, "a read that ends after the popup hid finds nothing to continue")
    }

    func testStoppedResultIsNotRecorded() async throws {
        let history = try HistoryStore(inMemory: true)
        let vm = try await streamingViewModel(received: "Bonj", history: history)

        vm.stop()
        try await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(try history.allEntries().count, 0, "History keeps only finished translations")
    }

    func testATranslationWithNoTextIsNotRecorded() async throws {
        let history = try HistoryStore(inMemory: true)
        provider.scriptedEvents = [.stop(reason: .complete)]
        let vm = makeViewModel()
        vm.historyStore = history
        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ vm.state == .error(message: "The provider returned an empty translation.", partial: nil) })
        try await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertEqual(try history.allEntries().count, 0)
    }

    // MARK: Switching preset (CONTEXT.md: the last result stays until ⌘↩)

    func testSwitchPresetKeepsResultAndCost() throws {
        let vm = makeViewModel()
        vm.state = .done(result: "Bonjour")
        vm.costEstimate = "96 tokens · $0.0004"

        vm.switchPreset(try XCTUnwrap(presetStore.presets.last?.id))

        XCTAssertEqual(vm.state, .done(result: "Bonjour"))
        XCTAssertEqual(vm.costEstimate, "96 tokens · $0.0004")
    }

    func testSwitchPresetMidStreamKeepsReceivedText() async throws {
        let vm = try await streamingViewModel(received: "Bonj")

        vm.switchPreset(try XCTUnwrap(presetStore.presets.last?.id))

        XCTAssertEqual(vm.state, .done(result: "Bonj", stopped: true))
    }

    func testSwitchPresetClearsMissingKeyCard() throws {
        let vm = makeViewModel()
        vm.state = .missingKey(providerID: "openai")

        vm.switchPreset(try XCTUnwrap(presetStore.presets.last?.id))

        XCTAssertEqual(vm.state, .idle, "a card about the old preset no longer applies")
    }

    // MARK: Key cards

    func testAuthErrorBecomesKeyRejected() async throws {
        provider.scriptedError = LLMError.auth
        let vm = makeViewModel()
        let preset = try XCTUnwrap(vm.selectedPreset)
        vm.inputText = "Hello"

        vm.translate()
        try await waitUntil({ !(vm.state == .idle || vm.state == .streaming(accumulated: "")) })

        XCTAssertEqual(vm.state, .keyRejected(providerID: preset.providerID))
        XCTAssertEqual(vm.inputText, "Hello")
    }

    func testReplaceOpenPopupWithRejectedKeyShowsKeyCard() throws {
        let vm = makeViewModel()
        let preset = try XCTUnwrap(presetStore.presets.last)

        vm.presentQuickFailure(LLMError.auth, presetID: preset.id)

        XCTAssertEqual(vm.state, .keyRejected(providerID: preset.providerID))
    }

    func testSettingsTabIsProvidersForKeyCards() {
        XCTAssertEqual(PopupViewModel.settingsTab(for: .missingKey(providerID: "openai")), .providers)
        XCTAssertEqual(PopupViewModel.settingsTab(for: .keyRejected(providerID: "openai")), .providers)
    }

    func testSettingsTabIsGeneralOtherwise() {
        XCTAssertEqual(PopupViewModel.settingsTab(for: .idle), .general)
        XCTAssertEqual(PopupViewModel.settingsTab(for: .error(message: "x", partial: nil)), .general)
    }

    func testMissingKeyClearsWhenKeyAppears() throws {
        var hasKey = false
        let vm = makeViewModel(hasAPIKey: { _ in hasKey })
        vm.inputText = "Hello"
        vm.translate()
        XCTAssertEqual(vm.state, .missingKey(providerID: try XCTUnwrap(vm.selectedPreset).providerID))

        vm.recheckProviderKey()
        XCTAssertNotEqual(vm.state, .idle, "no key yet: the card stays")
        hasKey = true
        vm.recheckProviderKey()

        XCTAssertEqual(vm.state, .idle)
        XCTAssertEqual(vm.inputText, "Hello")
    }

    func testMissingKeyFromSelectionClearsIntoTheEditor() throws {
        var hasKey = false
        let vm = makeViewModel(hasAPIKey: { _ in hasKey })
        vm.startQuickTranslation(text: "Hello", presetID: try XCTUnwrap(presetStore.presets.last?.id))
        XCTAssertTrue(vm.isOutputOnly)

        hasKey = true
        vm.recheckProviderKey()

        XCTAssertFalse(vm.isOutputOnly, "the editor is back, so ⌘↩ translates")
        XCTAssertEqual(vm.state, .idle)
        XCTAssertEqual(vm.inputText, "Hello")
    }

    func testRejectedKeyStaysOnRecheck() {
        let vm = makeViewModel()
        vm.state = .keyRejected(providerID: "openai")

        vm.recheckProviderKey()

        XCTAssertEqual(vm.state, .keyRejected(providerID: "openai"))
    }

    // MARK: Copy result automatically

    private func translateToDone(
        autoCopy: Bool?, replying reply: String = "Bonjour", endingAs end: PopupState = .done(result: "Bonjour")
    ) async throws -> NSPasteboard {
        provider.scriptedEvents = (reply.isEmpty ? [] : [.textDelta(reply)]) + [.stop(reason: .complete)]
        let board = NSPasteboard(name: .init("PopupVMAutoCopy-\(UUID().uuidString)"))
        board.clearContents()
        board.setString("user clipboard", forType: .string)
        // A fixed name: a fresh one per run leaves an empty plist behind each time.
        let suite = "io.aiaz.transflex.tests.PopupVMAutoCopy"
        UserDefaults().removePersistentDomain(forName: suite)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        if let autoCopy { defaults.set(autoCopy, forKey: PopupViewModel.copyResultAutomaticallyKey) }
        let service = TranslationService(provider: { [provider] _ in provider! }, apiKey: { _ in "" })
        let vm = PopupViewModel(
            translationService: service, presetStore: presetStore,
            pasteboard: PasteboardHelper(pasteboard: board), defaults: defaults
        )
        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ vm.state == end })
        XCTAssertEqual(vm.state, end)
        return board
    }

    /// A provider can end a stream without a word; that is a failure to
    /// retry, and it must not wipe the clipboard.
    func testATranslationWithNoTextIsAnErrorAndLeavesTheClipboard() async throws {
        let empty = PopupState.error(message: "The provider returned an empty translation.", partial: nil)
        for reply in ["", " \n"] {
            let board = try await translateToDone(autoCopy: true, replying: reply, endingAs: empty)
            XCTAssertEqual(board.string(forType: .string), "user clipboard", "reply \(reply.debugDescription)")
        }
    }

    func testFinishedTranslationLeavesClipboardWhenAutoCopyOff() async throws {
        let board = try await translateToDone(autoCopy: nil)
        XCTAssertEqual(board.string(forType: .string), "user clipboard", "off by default: the clipboard is the user's")
    }

    func testFinishedTranslationCopiesWhenAutoCopyOn() async throws {
        let board = try await translateToDone(autoCopy: true)
        XCTAssertEqual(board.string(forType: .string), "Bonjour")
    }

    func testCopyResultCopiesOnlyWhenATranslationIsShown() async throws {
        provider.scriptedEvents = [.textDelta("Bonjour"), .stop(reason: .complete)]
        let board = NSPasteboard(name: .init("PopupVMCopy-\(UUID().uuidString)"))
        let service = TranslationService(provider: { [provider] _ in provider! }, apiKey: { _ in "" })
        let vm = PopupViewModel(translationService: service, presetStore: presetStore, pasteboard: PasteboardHelper(pasteboard: board))

        XCTAssertFalse(vm.copyResultIfShown(), "idle popup must leave ⌘C to the text editor")

        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ vm.state == .done(result: "Bonjour") })
        board.clearContents()

        XCTAssertTrue(vm.copyResultIfShown())
        XCTAssertEqual(board.string(forType: .string), "Bonjour")
    }

    // MARK: VoiceOver

    private func announcingViewModel(_ announcer: RecordingAnnouncer) -> PopupViewModel {
        let provider = provider!
        let service = TranslationService(provider: { _ in provider }, apiKey: { _ in "" })
        return PopupViewModel(
            translationService: service,
            presetStore: presetStore,
            pasteboard: PasteboardHelper(pasteboard: NSPasteboard(name: .init("PopupVMAnnounce-\(UUID().uuidString)"))),
            announcer: announcer
        )
    }

    func testAnnouncesDone() async throws {
        provider.scriptedEvents = [.textDelta("Bonjour"), .stop(reason: .complete)]
        let announcer = RecordingAnnouncer()
        let vm = announcingViewModel(announcer)

        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ vm.state == .done(result: "Bonjour") })

        XCTAssertEqual(announcer.messages, ["Translation ready"])
    }

    func testAnnouncesError() async throws {
        provider.scriptedError = LLMError.offline
        let announcer = RecordingAnnouncer()
        let vm = announcingViewModel(announcer)

        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ vm.state.isError })

        let spoken = try XCTUnwrap(announcer.messages.last)
        XCTAssertTrue(spoken.hasPrefix("Couldn’t translate."), spoken)
    }

    func testDismissingAPartialErrorSaysNothing() {
        let announcer = RecordingAnnouncer()
        let vm = announcingViewModel(announcer)
        vm.state = .error(message: "Offline", partial: "Bon")

        vm.dismissError()

        XCTAssertEqual(vm.state, .done(result: "Bon"))
        XCTAssertEqual(announcer.messages, [], "closing an error is not a new translation")
    }

    func testReplaceFailureShownInPopupIsLeftToReplace() throws {
        let announcer = RecordingAnnouncer()
        let vm = announcingViewModel(announcer)

        vm.presentQuickFailure(LLMError.offline, presetID: try XCTUnwrap(presetStore.presets.first?.id))

        XCTAssertEqual(announcer.messages, [], "Replace already said it could not replace")
    }

    func testStopSaysNothing() async throws {
        provider.scriptedEvents = [.textDelta("Bon")]
        provider.holdsOpen = true
        let announcer = RecordingAnnouncer()
        let vm = announcingViewModel(announcer)
        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ vm.state == .streaming(accumulated: "Bon") })

        vm.stop()

        XCTAssertEqual(vm.state, .done(result: "Bon", stopped: true))
        XCTAssertEqual(announcer.messages, [])
    }

    func testAnnouncesCopied() {
        let announcer = RecordingAnnouncer()
        let vm = announcingViewModel(announcer)

        vm.copyToClipboard("Bonjour")

        XCTAssertEqual(announcer.messages, ["Copied"])
    }

    func testTranslateAgainCommandActsOnlyOnAShownResult() async throws {
        provider.scriptedEvents = [.textDelta("Bonjour"), .stop(reason: .complete)]
        let vm = makeViewModel()

        XCTAssertFalse(vm.translateAgainIfShown(), "idle leaves ⌘↩ to the Translate button")

        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ vm.state == .done(result: "Bonjour") })
        vm.inputText = "Hello there"
        provider.scriptedEvents = [.textDelta("Salut"), .stop(reason: .complete)]

        XCTAssertTrue(vm.translateAgainIfShown())
        try await waitUntil({ vm.state == .done(result: "Salut") })
        XCTAssertEqual(vm.state, .done(result: "Salut"), "⌘↩ after a result translates the edited source")
    }

    func testTranslateAgainCommandIgnoresTheOutputOnlyPopup() async throws {
        provider.scriptedEvents = [.textDelta("Bonjour"), .stop(reason: .complete)]
        let vm = makeViewModel()
        vm.startQuickTranslation(text: "Hello", presetID: try XCTUnwrap(presetStore.presets.first?.id))
        try await waitUntil({ vm.state == .done(result: "Bonjour") })
        XCTAssertEqual(vm.state, .done(result: "Bonjour"))

        XCTAssertFalse(vm.translateAgainIfShown(), "the Output-only popup has no source to translate again")
        XCTAssertEqual(vm.state, .done(result: "Bonjour"))
    }

    func testResetLeavesOutputOnlyWithoutResizeCallback() throws {
        let vm = makeViewModel()
        var notified = false
        vm.onShowInput = { notified = true }
        vm.presentQuickError("x", presetID: try XCTUnwrap(presetStore.presets.first?.id))

        vm.reset()

        XCTAssertFalse(vm.isOutputOnly)
        XCTAssertFalse(notified)
    }

    // MARK: Translate Selection banner

    func testStreamErrorBeforeTextCallsOutputOnlyFailure() async throws {
        provider.scriptedError = LLMError.offline
        let vm = makeViewModel()
        var reported: Error?
        vm.onOutputOnlyFailure = { reported = $0 }
        vm.startQuickTranslation(text: "Hello", presetID: try XCTUnwrap(presetStore.presets.first?.id))
        try await waitUntil({ reported != nil })
        XCTAssertEqual(reported as? LLMError, .offline)
    }

    func testStreamErrorAfterTextKeepsPopup() async throws {
        provider.scriptedEvents = [.textDelta("Bon")]
        provider.scriptedError = LLMError.offline
        let vm = makeViewModel()
        var reported: Error?
        vm.onOutputOnlyFailure = { reported = $0 }
        vm.startQuickTranslation(text: "Hello", presetID: try XCTUnwrap(presetStore.presets.first?.id))
        try await waitUntil({ vm.state.isError })
        XCTAssertNil(reported, "text already shown stays in the popup with Retry")
        if case .error(_, let partial) = vm.state { XCTAssertEqual(partial, "Bon") } else { XCTFail("\(vm.state)") }
    }

    func testRejectedKeyInStreamKeepsPopupCard() async throws {
        provider.scriptedError = LLMError.auth
        let vm = makeViewModel()
        var reported: Error?
        vm.onOutputOnlyFailure = { reported = $0 }
        vm.startQuickTranslation(text: "Hello", presetID: try XCTUnwrap(presetStore.presets.first?.id))
        try await waitUntil({ vm.state.isKeyRejected })
        XCTAssertNil(reported)
        XCTAssertTrue(vm.state.isKeyRejected)
    }

    // MARK: Switching preset after a failure

    func testSwitchPresetClearsTheAttachNote() throws {
        let vm = makeViewModel()
        vm.reportAttachRejected("This preset can't read images.")
        vm.switchPreset(try XCTUnwrap(presetStore.presets.last?.id))
        XCTAssertNil(vm.attachError, "the note was about the old preset")
    }

    func testSwitchPresetKeepsAPartialResult() async throws {
        provider.scriptedEvents = [.textDelta("Bon")]
        provider.scriptedError = LLMError.server(status: 503, body: "")
        let vm = makeViewModel()
        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ vm.state.isError })
        vm.switchPreset(try XCTUnwrap(presetStore.presets.last?.id))
        guard case .error(_, let partial) = vm.state else { return XCTFail("\(vm.state)") }
        XCTAssertEqual(partial, "Bon", "text already received stays until ⌘↩ translates again")
    }

    func testQuickFailureNamesTheProvider() throws {
        let vm = makeViewModel()
        let preset = try XCTUnwrap(presetStore.presets.first)
        vm.presentQuickFailure(LLMError.server(status: 503, body: ""), presetID: preset.id)
        let name = ProviderRegistry.shared.displayName(for: preset.providerID)
        XCTAssertEqual(vm.state, .error(message: "\(name) is having trouble. Try again in a moment.", partial: nil))
    }

    func testTranslateClearsTheAttachNote() async throws {
        provider.scriptedEvents = [.textDelta("Bonjour"), .stop(reason: .complete)]
        let vm = makeViewModel()
        vm.inputText = "Hello"
        vm.reportAttachRejected("Clipboard does not contain an image.")
        vm.translate()
        XCTAssertNil(vm.attachError, "a new translation is not about the failed attach")
    }
}

@MainActor
final class PopupViewModelAccessibilityTests: XCTestCase {
    private var presetStore: PresetStore!
    private var tempDir: URL!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PopupViewModelAccessibilityTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        presetStore = PresetStore(fileURL: tempDir.appendingPathComponent("presets.json"))
        try DefaultPresets.seedIfNeeded(into: presetStore)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: tempDir)
        try await super.tearDown()
    }

    private func makeViewModel(
        granted: @escaping () -> Bool,
        opened: @escaping () -> Void = {},
        openedScreenRecording: @escaping () -> Void = {}
    ) -> PopupViewModel {
        PopupViewModel(
            translationService: TranslationService(provider: { _ in fatalError("unused") }, apiKey: { _ in "" }),
            presetStore: presetStore,
            isAccessibilityGranted: granted,
            openAccessibilitySettings: opened,
            openScreenRecordingSettings: openedScreenRecording
        )
    }

    private func waitForState(_ vm: PopupViewModel, _ expected: PopupState) async throws {
        try await waitUntil({ vm.state == expected })
    }

    func testCardFlipsToGrantedWhenPermissionTurnsOn() async throws {
        var granted = false
        let vm = makeViewModel(granted: { granted })
        vm.presentAccessibilityRequired(presetID: try XCTUnwrap(presetStore.presets.first?.id), pollInterval: 1_000_000)

        XCTAssertTrue(vm.isOutputOnly)
        XCTAssertEqual(vm.state, .accessibilityRequired(granted: false))

        granted = true
        try await waitForState(vm, .accessibilityRequired(granted: true))
        XCTAssertEqual(vm.state, .accessibilityRequired(granted: true))
    }

    func testCardHeightsSurviveALateColumnMeasurement() throws {
        let vm = makeViewModel(granted: { false })
        vm.presentAccessibilityRequired(presetID: try XCTUnwrap(presetStore.presets.first?.id), pollInterval: 1_000_000)
        vm.reportOutputHeight(content: 165, visible: 54, from: .permissionCard)

        vm.reportOutputHeight(content: 1, visible: 83.7, from: .translationColumn)

        XCTAssertEqual(vm.outputContentHeight, 165)
        XCTAssertEqual(vm.outputVisibleHeight, 54)
    }

    func testColumnHeightsSurviveALateCardMeasurement() throws {
        let vm = makeViewModel(granted: { false })
        vm.startQuickTranslation(text: "hello", presetID: try XCTUnwrap(presetStore.presets.first?.id))
        vm.reportOutputHeight(content: 300, visible: 100, from: .translationColumn)

        vm.reportOutputHeight(content: 165, visible: 54, from: .permissionCard)

        XCTAssertEqual(vm.outputContentHeight, 300)
        XCTAssertEqual(vm.outputVisibleHeight, 100)
    }

    func testResetStopsWatchingForPermission() async throws {
        var granted = false
        let vm = makeViewModel(granted: { granted })
        vm.presentAccessibilityRequired(presetID: try XCTUnwrap(presetStore.presets.first?.id), pollInterval: 1_000_000)

        vm.reset()
        granted = true
        try await Task.sleep(nanoseconds: 20_000_000)

        XCTAssertEqual(vm.state, .idle)
    }

    func testAccessibilityCardKeepsDraftForNextPopupOpen() throws {
        let vm = makeViewModel(granted: { false })
        vm.inputText = "draft"

        vm.presentAccessibilityRequired(presetID: try XCTUnwrap(presetStore.presets.last?.id), pollInterval: 1_000_000)
        vm.openPopup(keepingDraft: true)

        XCTAssertEqual(vm.inputText, "draft")
        XCTAssertEqual(vm.state, .idle)
        XCTAssertFalse(vm.isOutputOnly)
    }

    func testOpenSettingsButtonCallsSystemOpener() throws {
        var opened = 0
        var openedScreenRecording = 0
        let vm = makeViewModel(
            granted: { false }, opened: { opened += 1 }, openedScreenRecording: { openedScreenRecording += 1 }
        )
        vm.presentAccessibilityRequired(presetID: try XCTUnwrap(presetStore.presets.first?.id), pollInterval: 1_000_000)
        vm.openSystemSettings()
        XCTAssertEqual(opened, 1)
        XCTAssertEqual(openedScreenRecording, 0)
    }

    /// No watching for the grant: macOS applies it only after Quit & Reopen.
    func testScreenRecordingCardOpensItsOwnPane() throws {
        var opened = 0
        var openedScreenRecording = 0
        let vm = makeViewModel(
            granted: { false }, opened: { opened += 1 }, openedScreenRecording: { openedScreenRecording += 1 }
        )
        vm.presentScreenRecordingRequired(presetID: try XCTUnwrap(presetStore.presets.first?.id))
        XCTAssertEqual(vm.state, .screenRecordingRequired)
        XCTAssertTrue(vm.isOutputOnly)

        vm.openSystemSettings()

        XCTAssertEqual(openedScreenRecording, 1)
        XCTAssertEqual(opened, 0)
    }

    func testScreenRecordingCardIsMeasuredLikeTheAccessibilityCard() throws {
        let vm = makeViewModel(granted: { false })
        vm.presentScreenRecordingRequired(presetID: try XCTUnwrap(presetStore.presets.first?.id))

        vm.reportOutputHeight(content: 180, visible: 60, from: .permissionCard)
        vm.reportOutputHeight(content: 1, visible: 83.7, from: .translationColumn)

        XCTAssertEqual(vm.outputContentHeight, 180)
        XCTAssertEqual(vm.outputVisibleHeight, 60)
    }
}

final class PopupHideClockTests: XCTestCase {
    private let twoMinutes = PopupResetPolicy.afterMinutes(2)
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testDraftKeptWithinThePolicyWindow() {
        var clock = PopupHideClock()
        clock.recordHide(outputOnly: false, at: t0)
        XCTAssertTrue(clock.keepsDraft(policy: twoMinutes, now: t0.addingTimeInterval(60)))
        XCTAssertFalse(clock.keepsDraft(policy: twoMinutes, now: t0.addingTimeInterval(130)))
    }

    func testOutputOnlyHideDoesNotExtendTheWindow() {
        var clock = PopupHideClock()
        clock.recordHide(outputOnly: false, at: t0)
        clock.recordHide(outputOnly: true, at: t0.addingTimeInterval(90))
        XCTAssertFalse(clock.keepsDraft(policy: twoMinutes, now: t0.addingTimeInterval(130)))
    }

    func testFirstOpenStartsEmptyUnlessNever() {
        let clock = PopupHideClock()
        XCTAssertFalse(clock.keepsDraft(policy: twoMinutes, now: t0))
        XCTAssertTrue(clock.keepsDraft(policy: .never, now: t0))
    }
}

final class PopupEscapeTests: XCTestCase {
    func testRejectedKeyCardBehavesLikeMissingKey() {
        XCTAssertEqual(PopupEscape.action(for: .keyRejected(providerID: "openai"), isOutputOnly: false), .backToText)
        XCTAssertEqual(PopupEscape.action(for: .keyRejected(providerID: "openai"), isOutputOnly: true), .close)
    }

    func testStoppedResultClosesLikeDone() {
        XCTAssertEqual(PopupEscape.action(for: .done(result: "x", stopped: true), isOutputOnly: false), .close)
    }

    func testScreenRecordingCardCloses() {
        XCTAssertEqual(PopupEscape.action(for: .screenRecordingRequired, isOutputOnly: true), .close)
    }

    func testReadingTextCloses() {
        XCTAssertEqual(PopupEscape.action(for: .readingText, isOutputOnly: true), .close)
    }

    func testStreamingStops() {
        XCTAssertEqual(PopupEscape.action(for: .streaming(accumulated: "x"), isOutputOnly: false), .stop)
        XCTAssertEqual(PopupEscape.action(for: .streaming(accumulated: ""), isOutputOnly: true), .stop)
    }

    func testNoticeCardGoesBackToTheText() {
        XCTAssertEqual(PopupEscape.action(for: .error(message: "x", partial: nil), isOutputOnly: false), .backToText)
        XCTAssertEqual(PopupEscape.action(for: .missingKey(providerID: "openai"), isOutputOnly: false), .backToText)
    }

    func testSecretCardGoesBackToTheTextAndClosesTheOutputOnlyPopup() {
        let state = PopupState.secretFound(SecretMatch(kind: "GitHub token", masked: "ghp_…9xQ2"), providerID: "openai")
        XCTAssertEqual(PopupEscape.action(for: state, isOutputOnly: false), .backToText)
        XCTAssertEqual(PopupEscape.action(for: state, isOutputOnly: true), .close)
    }

    func testEverythingElseCloses() {
        XCTAssertEqual(PopupEscape.action(for: .idle, isOutputOnly: false), .close)
        XCTAssertEqual(PopupEscape.action(for: .done(result: "x"), isOutputOnly: false), .close)
        XCTAssertEqual(PopupEscape.action(for: .error(message: "x", partial: "p"), isOutputOnly: false), .close)
        // The Output-only popup has no text to go back to.
        XCTAssertEqual(PopupEscape.action(for: .error(message: "x", partial: nil), isOutputOnly: true), .close)
        XCTAssertEqual(PopupEscape.action(for: .missingKey(providerID: "openai"), isOutputOnly: true), .close)
        XCTAssertEqual(PopupEscape.action(for: .accessibilityRequired(granted: false), isOutputOnly: true), .close)
    }
}

private extension PopupState {
    var isError: Bool { if case .error = self { return true }; return false }
    var isKeyRejected: Bool { if case .keyRejected = self { return true }; return false }
}

/// Keeps what would have been spoken, in order.
@MainActor
final class RecordingAnnouncer: Announcing {
    private(set) var messages: [String] = []
    func announce(_ message: String) { messages.append(message) }
}
