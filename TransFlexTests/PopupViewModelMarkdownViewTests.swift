import AppKit
import XCTest
@testable import TransFlex

/// CONTEXT.md › Markdown view: ⌘M shows the Translation as Markdown for one
/// open of the popup.
@MainActor
final class PopupViewModelMarkdownViewTests: XCTestCase {
    private var presetStore: PresetStore!
    private var tempDir: URL!
    private var provider: MockLLMProvider!
    private var board: NSPasteboard!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PopupViewModelMarkdownViewTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        presetStore = PresetStore(fileURL: tempDir.appendingPathComponent("presets.json"))
        try DefaultPresets.seedIfNeeded(into: presetStore)
        provider = MockLLMProvider()
        board = NSPasteboard(name: .init("PopupVMMarkdown-\(UUID().uuidString)"))
    }

    override func tearDown() async throws {
        board.releaseGlobally()
        try? FileManager.default.removeItem(at: tempDir)
        try await super.tearDown()
    }

    private func makeViewModel() -> PopupViewModel {
        let provider = provider!
        return PopupViewModel(
            translationService: TranslationService(provider: { _ in provider }, apiKey: { _ in "" }),
            presetStore: presetStore,
            pasteboard: PasteboardHelper(pasteboard: board),
            hasAPIKey: { _ in true },
            secretCheck: SecretCheck(isOn: { true }, isOnThisMac: { _ in false })
        )
    }

    private let translation = "**Xin** chào"

    private func translate(_ vm: PopupViewModel) async throws {
        provider.scriptedEvents = [.textDelta(translation), .stop(reason: .complete)]
        vm.translate()
        try await waitUntil({ vm.state == .done(result: self.translation) }, "translation done")
    }

    /// A Popup showing a finished translation with Markdown view on.
    private func markdownViewModel() async throws -> PopupViewModel {
        let vm = makeViewModel()
        vm.inputText = "**Hello** there"
        try await translate(vm)
        vm.toggleMarkdownView()
        XCTAssertTrue(vm.isMarkdownViewOn)
        return vm
    }

    func testCommandMShowsMarkdownWhileAResultIsOnScreen() async throws {
        let vm = makeViewModel()
        vm.inputText = "**Hello** there"
        try await translate(vm)
        XCTAssertTrue(vm.canToggleMarkdownView)
        XCTAssertFalse(vm.isMarkdownViewOn, "plain text until asked")

        vm.toggleMarkdownView()
        XCTAssertTrue(vm.isMarkdownViewOn)

        vm.toggleMarkdownView()
        XCTAssertFalse(vm.isMarkdownViewOn)
    }

    func testCommandMShowsMarkdownWhileTheTranslationStreams() async throws {
        provider.scriptedEvents = [.textDelta("**Xin**")]
        provider.holdsOpen = true
        let vm = makeViewModel()
        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ vm.state == .streaming(accumulated: "**Xin**") }, "streaming")

        vm.toggleMarkdownView()

        XCTAssertTrue(vm.isMarkdownViewOn)
    }

    func testCommandMWaitsForTheFirstWords() async throws {
        let vm = try await markdownViewModel()
        provider.scriptedEvents = []
        provider.holdsOpen = true

        XCTAssertTrue(vm.translateAgainIfShown())
        try await waitUntil({ vm.state == .streaming(accumulated: "") }, "only the typing indicator")

        XCTAssertFalse(vm.isMarkdownViewOn, "the button looks off")
        XCTAssertFalse(vm.canToggleMarkdownView)
        vm.toggleMarkdownView()
        XCTAssertTrue(vm.wantsMarkdownView, "kept for the words on their way")
    }

    func testCommandMDoesNothingWithNoResult() {
        let vm = makeViewModel()
        XCTAssertFalse(vm.canToggleMarkdownView)

        vm.toggleMarkdownView()

        XCTAssertFalse(vm.isMarkdownViewOn)
        XCTAssertFalse(vm.wantsMarkdownView, "nothing waits for the next result either")
    }

    func testEveryOpenStartsWithPlainText() async throws {
        let opens: [(String, (PopupViewModel) -> Void)] = [
            ("Open Popup, keeping the Draft", { $0.openPopup(keepingDraft: true) }),
            ("Open Popup, afresh", { $0.openPopup(keepingDraft: false) }),
            ("the popup hides", { $0.popupDidHide() }),
            ("Translate Selection", { vm in vm.startQuickTranslation(text: "Hi", presetID: vm.selectedPresetID!) }),
            ("Translate Area, read on this Mac", { vm in vm.presentReadingText(presetID: vm.selectedPresetID!) }),
            ("Translate Area, sent as an image", { vm in
                vm.startQuickImageTranslation(image: NSImage(size: NSSize(width: 8, height: 8)), presetID: vm.selectedPresetID!)
            }),
        ]
        for (name, open) in opens {
            let vm = try await markdownViewModel()
            provider.scriptedEvents = [.textDelta(translation), .stop(reason: .complete)]

            open(vm)

            XCTAssertFalse(vm.wantsMarkdownView, name)
            XCTAssertFalse(vm.isMarkdownViewOn, name)
        }
    }

    func testMarkdownViewStaysOnThroughNewTranslateAgainAndShowText() async throws {
        let vm = try await markdownViewModel()

        provider.scriptedEvents = [.textDelta(translation), .stop(reason: .complete)]
        XCTAssertTrue(vm.translateAgainIfShown())
        try await waitUntil({ vm.state == .done(result: self.translation) }, "translated again")
        XCTAssertTrue(vm.isMarkdownViewOn, "⌘↩ Translate again")

        let other = try XCTUnwrap(presetStore.presets.first { $0.id != vm.selectedPresetID })
        vm.switchPreset(other.id)
        XCTAssertTrue(vm.isMarkdownViewOn, "another preset")

        vm.startNewTranslation()
        XCTAssertFalse(vm.isMarkdownViewOn, "no result on screen")
        XCTAssertFalse(vm.canToggleMarkdownView)
        XCTAssertTrue(vm.wantsMarkdownView, "kept for the next result in this open")
        vm.inputText = "Again"
        try await translate(vm)
        XCTAssertTrue(vm.isMarkdownViewOn, "New, then Translate")

        vm.startQuickTranslation(text: "Hi", presetID: vm.selectedPresetID!)
        try await waitUntil({ vm.state == .done(result: self.translation) }, "Output-only result")
        vm.toggleMarkdownView()
        vm.showInput()
        XCTAssertFalse(vm.isOutputOnly)
        XCTAssertTrue(vm.isMarkdownViewOn, "⌘I from the Output-only popup to the Popup")
    }

    func testCopyCopiesThePlainText() async throws {
        let vm = try await markdownViewModel()

        XCTAssertTrue(vm.copyResultIfShown())

        XCTAssertEqual(board.string(forType: .string), translation)
    }
}
