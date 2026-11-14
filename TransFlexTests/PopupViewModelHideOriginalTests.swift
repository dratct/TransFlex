import XCTest
@testable import TransFlex

/// CONTEXT.md › Hide text: the Popup can hide its Original column while a
/// result is on screen.
@MainActor
final class PopupViewModelHideOriginalTests: XCTestCase {
    private var presetStore: PresetStore!
    private var tempDir: URL!
    private var provider: MockLLMProvider!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PopupViewModelHideOriginalTests-\(UUID().uuidString)")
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
        return PopupViewModel(
            translationService: TranslationService(provider: { _ in provider }, apiKey: { _ in "" }),
            presetStore: presetStore,
            pasteboard: PasteboardHelper(pasteboard: NSPasteboard(name: .init("PopupVMHide-\(UUID().uuidString)"))),
            hasAPIKey: hasAPIKey,
            secretCheck: SecretCheck(isOn: { true }, isOnThisMac: { _ in false })
        )
    }

    /// A Popup showing a finished translation of "Hello".
    private func doneViewModel() async throws -> PopupViewModel {
        provider.scriptedEvents = [.textDelta("Xin chào"), .stop(reason: .complete)]
        let vm = makeViewModel()
        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ vm.state == .done(result: "Xin chào") }, "translation done")
        return vm
    }

    private func streamingViewModel(received: String) async throws -> PopupViewModel {
        provider.scriptedEvents = received.isEmpty ? [] : [.textDelta(received)]
        provider.holdsOpen = true
        let vm = makeViewModel()
        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ vm.state == .streaming(accumulated: received) }, "streaming")
        return vm
    }

    // MARK: Hide and show

    func testHideThenShowKeepsTheTextAndAsksForFocus() async throws {
        let vm = try await doneViewModel()
        XCTAssertTrue(vm.canHideOriginal)

        vm.hideOriginal()

        XCTAssertTrue(vm.isOriginalHidden)
        XCTAssertFalse(vm.canHideOriginal)
        XCTAssertFalse(vm.isOutputOnly, "hiding is a view of the Popup, not the Output-only popup")
        let focusBefore = vm.inputFocusRequest

        vm.showInput()

        XCTAssertFalse(vm.isOriginalHidden)
        XCTAssertEqual(vm.inputText, "Hello")
        XCTAssertEqual(vm.state, .done(result: "Xin chào"))
        XCTAssertEqual(vm.inputFocusRequest, focusBefore &+ 1)
    }

    func testNothingToHideWithoutAResultOnScreen() {
        let vm = makeViewModel(hasAPIKey: { _ in false })

        vm.hideOriginal()
        XCTAssertFalse(vm.isOriginalHidden, "idle")

        vm.inputText = "Hello"
        vm.translate()
        XCTAssertEqual(vm.state, .missingKey(providerID: vm.selectedPreset?.providerID ?? ""))
        vm.hideOriginal()
        XCTAssertFalse(vm.isOriginalHidden, "a card")

        vm.state = .error(message: "x", partial: nil)
        vm.hideOriginal()
        XCTAssertFalse(vm.isOriginalHidden, "an error with nothing translated")
    }

    func testATranslationHiddenThenRunAgainShowsTheOriginalWhenItEndsEmpty() async throws {
        let vm = try await doneViewModel()
        vm.hideOriginal()
        provider.scriptedEvents = [.stop(reason: .complete)]

        vm.translate()
        try await waitUntil({ if case .error = vm.state { return true } else { return false } }, "empty translation")
        XCTAssertFalse(vm.isOriginalHidden, "nothing to read: the Original is all there is")

        provider.scriptedEvents = [.textDelta("Xin chào"), .stop(reason: .complete)]
        vm.translate()
        try await waitUntil({ vm.state == .done(result: "Xin chào") }, "translation done")
        XCTAssertFalse(vm.isOriginalHidden, "the failure ended the hiding")
    }

    func testOpeningThePopupAfreshShowsTheOriginal() async throws {
        let vm = try await doneViewModel()
        vm.hideOriginal()

        vm.openPopup(keepingDraft: true)

        XCTAssertEqual(vm.state, .done(result: "Xin chào"))
        XCTAssertFalse(vm.isOriginalHidden)
    }

    func testAttachingAnImageShowsTheOriginal() async throws {
        let vm = try await doneViewModel()
        vm.hideOriginal()

        vm.pasteImageAndTranslate()

        XCTAssertFalse(vm.isOriginalHidden, "the attach message and the image show in the Original")
        XCTAssertEqual(vm.attachError, "Clipboard does not contain an image.")
        XCTAssertEqual(vm.state, .done(result: "Xin chào"))
    }

    func testChoosingAnImageFileShowsTheOriginal() async throws {
        let vm = try await doneViewModel()
        vm.hideOriginal()
        vm.imageFilePicker = { ImageFilePicker.Picked(image: nil, fileSizeBytes: 0, errorMessage: "Not an image.") }

        vm.chooseImageFile()

        XCTAssertFalse(vm.isOriginalHidden, "before the panel answers")
        try await waitUntil({ vm.attachError == "Not an image." }, "the picker's message")
        XCTAssertEqual(vm.state, .done(result: "Xin chào"))
    }

    func testHidesWithAPartialResult() {
        let vm = makeViewModel()
        vm.state = .error(message: "x", partial: "Xin")

        vm.hideOriginal()

        XCTAssertTrue(vm.isOriginalHidden)
    }

    func testHidingWhileStreamingKeepsTheStream() async throws {
        let vm = try await streamingViewModel(received: "Xin")

        vm.hideOriginal()

        XCTAssertTrue(vm.isOriginalHidden)
        XCTAssertEqual(vm.state, .streaming(accumulated: "Xin"))

        vm.stop()
        XCTAssertEqual(vm.state, .done(result: "Xin", stopped: true))
        XCTAssertTrue(vm.isOriginalHidden, "what arrived is still on screen")
    }

    // MARK: Staying hidden

    func testTranslateAgainStaysHidden() async throws {
        let vm = try await doneViewModel()
        vm.hideOriginal()
        provider.scriptedEvents = [.textDelta("Chào"), .stop(reason: .complete)]

        vm.translate()

        XCTAssertTrue(vm.isOriginalHidden, "before the new stream starts")
        try await waitUntil({ vm.state == .done(result: "Chào") }, "second translation done")
        XCTAssertTrue(vm.isOriginalHidden)
        XCTAssertEqual(vm.inputText, "Hello")
    }

    func testSwitchingPresetKeepsTheResultAndStaysHidden() async throws {
        let vm = try await doneViewModel()
        vm.hideOriginal()
        let other = try XCTUnwrap(presetStore.presets.first { $0.id != vm.selectedPresetID })

        vm.switchPreset(other.id)

        XCTAssertEqual(vm.state, .done(result: "Xin chào"))
        XCTAssertTrue(vm.isOriginalHidden)
    }

    // MARK: The wish ends when the result leaves the screen

    func testStopWithNothingReceivedEndsHidingForTheNextTranslation() async throws {
        let vm = try await streamingViewModel(received: "")
        vm.hideOriginal()

        vm.stop()

        XCTAssertEqual(vm.state, .idle)
        XCTAssertFalse(vm.isOriginalHidden)

        provider.holdsOpen = false
        provider.scriptedEvents = [.textDelta("Xin chào"), .stop(reason: .complete)]
        vm.translate()
        try await waitUntil({ vm.state == .done(result: "Xin chào") }, "translation done")
        XCTAssertFalse(vm.isOriginalHidden, "hiding does not come back by itself")
    }

    func testACardEndsHidingForTheNextTranslation() async throws {
        let vm = try await doneViewModel()
        vm.hideOriginal()
        vm.showInput()
        vm.hideOriginal()

        vm.inputText = "token \(SecretScannerTests.githubToken)"
        vm.translate()
        guard case .secretFound = vm.state else { return XCTFail("expected the Secret check card") }
        XCTAssertFalse(vm.isOriginalHidden)

        vm.dismissError()
        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ vm.state == .done(result: "Xin chào") }, "translation done")
        XCTAssertFalse(vm.isOriginalHidden)
    }

    func testNewShowsBothColumns() async throws {
        let vm = try await doneViewModel()
        vm.hideOriginal()

        vm.startNewTranslation()

        XCTAssertFalse(vm.isOriginalHidden)
        XCTAssertEqual(vm.state, .idle)
        vm.state = .done(result: "a")
        XCTAssertFalse(vm.isOriginalHidden, "New ends the wish, not only the result")
    }

    func testHidingThePopupShowsBothColumnsOnTheNextOpen() async throws {
        let vm = try await doneViewModel()
        vm.hideOriginal()

        vm.popupDidHide()

        XCTAssertEqual(vm.state, .done(result: "Xin chào"), "the Draft is kept")
        XCTAssertFalse(vm.isOriginalHidden)
    }

    // MARK: Output-only popup

    func testOutputOnlyPopupKeepsItsShowTextThenHides() async throws {
        provider.scriptedEvents = [.textDelta("Xin chào"), .stop(reason: .complete)]
        let vm = makeViewModel()
        let presetID = try XCTUnwrap(vm.selectedPresetID)
        vm.startQuickTranslation(text: "Hello", presetID: presetID)
        try await waitUntil({ vm.state == .done(result: "Xin chào") }, "translation done")

        XCTAssertFalse(vm.canHideOriginal)
        vm.hideOriginal()
        XCTAssertFalse(vm.isOriginalHidden)
        XCTAssertTrue(vm.isOutputOnly)

        vm.showInput()
        XCTAssertFalse(vm.isOutputOnly)
        XCTAssertFalse(vm.isOriginalHidden, "⌘I gives the Popup with both columns")

        vm.hideOriginal()
        XCTAssertTrue(vm.isOriginalHidden)
    }

    func testASelectionShortcutOverAHiddenPopupOpensWithBothColumns() async throws {
        let vm = try await doneViewModel()
        vm.hideOriginal()
        let presetID = try XCTUnwrap(vm.selectedPresetID)

        vm.startQuickTranslation(text: "Bye", presetID: presetID)
        try await waitUntil({ vm.state == .done(result: "Xin chào") }, "translation done")
        vm.showInput()

        XCTAssertFalse(vm.isOutputOnly)
        XCTAssertFalse(vm.isOriginalHidden)
    }
}
