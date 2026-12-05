import AppKit
import Carbon.HIToolbox
import SwiftUI
import XCTest
@testable import TransFlex

// CONTEXT.md › Markdown view, checked rule by rule: when it turns on and off,
// what it draws, what never leaves the app, and what stays plain text.

// MARK: - Turning it on and off, in the view model

@MainActor
final class MarkdownViewSwitchContractTests: XCTestCase {
    private var presetStore: PresetStore!
    private var tempDir: URL!
    private var provider: MockLLMProvider!
    private var board: NSPasteboard!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarkdownViewSwitchContractTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        presetStore = PresetStore(fileURL: tempDir.appendingPathComponent("presets.json"))
        try DefaultPresets.seedIfNeeded(into: presetStore)
        provider = MockLLMProvider()
        board = NSPasteboard(name: .init("MarkdownViewSwitchContract-\(UUID().uuidString)"))
    }

    override func tearDown() async throws {
        provider.finish()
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
            secretCheck: SecretCheck(isOn: { false }, isOnThisMac: { _ in false })
        )
    }

    private let markdown = "# Tiêu đề\n\n- **một**\n- [x] hai"

    private func translate(_ vm: PopupViewModel, to result: String) async throws {
        provider.holdsOpen = false
        provider.scriptedError = nil
        provider.scriptedEvents = [.textDelta(result), .stop(reason: .complete)]
        vm.translate()
        try await waitUntil({ vm.state == .done(result: result) }, "translated to \(result)")
    }

    private func translateAgain(_ vm: PopupViewModel, to result: String) async throws {
        provider.scriptedEvents = [.textDelta(result), .stop(reason: .complete)]
        XCTAssertTrue(vm.translateAgainIfShown())
        try await waitUntil({ vm.state == .done(result: result) }, "translated again to \(result)")
    }

    /// A Popup that shows a finished translation.
    private func popupWithResult() async throws -> PopupViewModel {
        let vm = makeViewModel()
        vm.inputText = "Hello"
        try await translate(vm, to: markdown)
        return vm
    }

    func testCommandMShowsAFinishedTranslationAsMarkdownThenAsPlainTextAgain() async throws {
        let vm = try await popupWithResult()
        XCTAssertFalse(vm.isOutputOnly)
        XCTAssertFalse(vm.isMarkdownViewOn, "plain text until the user asks")

        vm.toggleMarkdownView()
        XCTAssertTrue(vm.isMarkdownViewOn, "the first ⌘M shows Markdown")

        vm.toggleMarkdownView()
        XCTAssertFalse(vm.isMarkdownViewOn, "the second ⌘M goes back to plain text")
        XCTAssertFalse(vm.wantsMarkdownView, "and nothing waits to turn it back on")
    }

    func testCommandMShowsMarkdownInTheOutputOnlyPopup() async throws {
        let vm = makeViewModel()
        provider.scriptedEvents = [.textDelta(markdown), .stop(reason: .complete)]
        vm.startQuickTranslation(text: "Hello", presetID: try XCTUnwrap(vm.selectedPresetID))
        try await waitUntil({ vm.state == .done(result: self.markdown) }, "Output-only result")
        XCTAssertTrue(vm.isOutputOnly)
        XCTAssertFalse(vm.isMarkdownViewOn)

        vm.toggleMarkdownView()

        XCTAssertTrue(vm.isMarkdownViewOn)
    }

    func testAStoppedResultAndThePartOfAFailedOneCanBeShownAsMarkdown() async throws {
        let stopped = makeViewModel()
        provider.scriptedEvents = [.textDelta("**Dừng**")]
        provider.holdsOpen = true
        stopped.inputText = "Hello"
        stopped.translate()
        try await waitUntil({ stopped.state == .streaming(accumulated: "**Dừng**") }, "streaming")
        stopped.stop()
        XCTAssertEqual(stopped.state, .done(result: "**Dừng**", stopped: true))
        stopped.toggleMarkdownView()
        XCTAssertTrue(stopped.isMarkdownViewOn, "a stopped result is on screen")

        provider.finish()
        provider.holdsOpen = false
        let failed = makeViewModel()
        provider.scriptedEvents = [.textDelta("**Một phần**")]
        provider.scriptedError = LLMError.server(status: 503, body: "")
        failed.inputText = "Hello"
        failed.translate()
        try await waitUntil({
            if case .error(_, "**Một phần**"?) = failed.state { return true }
            return false
        }, "an error that keeps the part that arrived")
        failed.toggleMarkdownView()
        XCTAssertTrue(failed.isMarkdownViewOn, "the part that arrived is on screen")
    }

    func testWithNoTranslationOnScreenCommandMDoesNothing() async throws {
        let empty = makeViewModel()
        XCTAssertFalse(empty.canToggleMarkdownView, "the button is dimmed")
        empty.toggleMarkdownView()
        XCTAssertFalse(empty.isMarkdownViewOn)
        XCTAssertFalse(empty.wantsMarkdownView, "nothing is kept for later either")

        let failed = makeViewModel()
        provider.scriptedEvents = []
        provider.scriptedError = LLMError.server(status: 503, body: "")
        failed.inputText = "Hello"
        failed.translate()
        try await waitUntil({
            if case .error(_, nil) = failed.state { return true }
            return false
        }, "an error with no text")
        XCTAssertFalse(failed.canToggleMarkdownView, "an error card is not a translation")
        failed.toggleMarkdownView()
        XCTAssertFalse(failed.wantsMarkdownView)
    }

    func testAChoiceMadeEarlierWaitsThroughTheTypingIndicatorAndAnIgnoredCommandM() async throws {
        let vm = try await popupWithResult()
        vm.toggleMarkdownView()
        provider.scriptedEvents = []
        provider.holdsOpen = true
        XCTAssertTrue(vm.translateAgainIfShown())
        try await waitUntil({ vm.state == .streaming(accumulated: "") }, "only the typing indicator")

        XCTAssertFalse(vm.isMarkdownViewOn, "the button looks off")
        XCTAssertFalse(vm.canToggleMarkdownView, "the button is dimmed")
        vm.toggleMarkdownView()

        provider.send(.textDelta("**Từ** đầu"))
        try await waitUntil({ vm.state == .streaming(accumulated: "**Từ** đầu") }, "the first words")
        XCTAssertTrue(vm.isMarkdownViewOn, "the ignored ⌘M did not undo the earlier choice")
    }

    func testAChoiceMadeBeforeNewStillHoldsForTheNextTranslation() async throws {
        let vm = try await popupWithResult()
        vm.toggleMarkdownView()
        vm.startNewTranslation()
        XCTAssertFalse(vm.canToggleMarkdownView)

        vm.toggleMarkdownView()
        vm.inputText = "Again"
        try await translate(vm, to: "## Lần hai")

        XCTAssertTrue(vm.isMarkdownViewOn, "⌘M with nothing on screen changed nothing")
    }

    func testMarkdownViewStaysOnForEveryNewTranslationInTheSameOpen() async throws {
        let vm = try await popupWithResult()
        vm.toggleMarkdownView()

        try await translateAgain(vm, to: "# Lần hai")
        XCTAssertTrue(vm.isMarkdownViewOn, "⌘↩ Translate again")

        let other = try XCTUnwrap(presetStore.presets.first { $0.id != vm.selectedPresetID })
        vm.switchPreset(other.id)
        try await translateAgain(vm, to: "# Lần ba")
        XCTAssertEqual(vm.selectedPresetID, other.id)
        XCTAssertTrue(vm.isMarkdownViewOn, "a translation with another preset")

        vm.startNewTranslation()
        vm.inputText = "Something else"
        try await translate(vm, to: "# Lần bốn")
        XCTAssertTrue(vm.isMarkdownViewOn, "New, then Translate")
    }

    func testShowingTheTextFromTheOutputOnlyPopupKeepsMarkdownView() async throws {
        let vm = makeViewModel()
        provider.scriptedEvents = [.textDelta(markdown), .stop(reason: .complete)]
        vm.startQuickTranslation(text: "Hello", presetID: try XCTUnwrap(vm.selectedPresetID))
        try await waitUntil({ vm.state == .done(result: self.markdown) }, "Output-only result")
        vm.toggleMarkdownView()

        vm.showInput()

        XCTAssertFalse(vm.isOutputOnly, "⌘I turned it into the Popup")
        XCTAssertTrue(vm.isMarkdownViewOn)
    }

    func testEveryOpenStartsWithPlainText() async throws {
        let opens: [(String, (PopupViewModel) -> Void)] = [
            ("Open Popup with the last translation kept", { $0.openPopup(keepingDraft: true) }),
            ("Open Popup afresh", { $0.openPopup(keepingDraft: false) }),
            ("Translate Selection", { vm in vm.startQuickTranslation(text: "Hi", presetID: vm.selectedPresetID!) }),
            ("Translate Area, read on this Mac", { vm in vm.presentReadingText(presetID: vm.selectedPresetID!) }),
            ("Translate Area, sent as an image", { vm in
                vm.startQuickImageTranslation(image: NSImage(size: NSSize(width: 8, height: 8)), presetID: vm.selectedPresetID!)
            }),
        ]
        for (name, open) in opens {
            let vm = try await popupWithResult()
            vm.toggleMarkdownView()
            XCTAssertTrue(vm.isMarkdownViewOn, name)
            provider.scriptedEvents = [.textDelta("**Mới**"), .stop(reason: .complete)]

            open(vm)
            // Some opens bring a result; let any translation they start finish.
            try await Task.sleep(nanoseconds: 50_000_000)

            XCTAssertFalse(vm.isMarkdownViewOn, name)
            XCTAssertFalse(vm.wantsMarkdownView, "\(name): the next result is plain text too")
        }
    }

    func testAPopupKeptFromTheLastOpenShowsItsTranslationAsPlainText() async throws {
        let vm = try await popupWithResult()
        vm.toggleMarkdownView()

        vm.popupDidHide()
        vm.openPopup(keepingDraft: true)

        XCTAssertEqual(vm.state, .done(result: markdown), "Keep last translation brought it back")
        XCTAssertTrue(vm.canToggleMarkdownView)
        XCTAssertFalse(vm.isMarkdownViewOn)
    }

    func testCopyTakesThePlainTextTheProviderSent() async throws {
        let vm = try await popupWithResult()
        vm.toggleMarkdownView()
        board.clearContents()

        XCTAssertTrue(vm.copyResultIfShown())

        XCTAssertEqual(board.string(forType: .string), "# Tiêu đề\n\n- **một**\n- [x] hai")
        XCTAssertNil(board.data(forType: .rtf), "no formatted copy beside the text")
        XCTAssertNil(board.data(forType: .html))
    }

    func testHistoryKeepsThePlainTextTheProviderSent() async throws {
        let history = try HistoryStore(inMemory: true)
        let vm = makeViewModel()
        vm.historyStore = history
        provider.scriptedEvents = [.textDelta("# Tiêu đề\n")]
        provider.holdsOpen = true
        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ vm.state == .streaming(accumulated: "# Tiêu đề\n") }, "the first line")
        vm.toggleMarkdownView()
        XCTAssertTrue(vm.isMarkdownViewOn)

        provider.send(.textDelta("- **một**"))
        provider.finish()
        try await waitUntil({ vm.state == .done(result: "# Tiêu đề\n- **một**") }, "finished with Markdown view on")
        try await waitUntil({ ((try? history.allEntries()) ?? []).count == 1 }, "saved to History")

        XCTAssertEqual(try history.allEntries().first?.outputText, "# Tiêu đề\n- **một**")
    }
}

// MARK: - The header button

final class MarkdownViewHeaderContractTests: XCTestCase {
    private func markdownButton(pinned: Bool, on: Bool) throws -> (index: Int, item: PopupHeader.Item, pinIndex: Int) {
        let items = PopupHeader.items(isPinned: pinned, isMarkdownViewOn: on)
        let index = try XCTUnwrap(items.firstIndex { $0.action == .markdown })
        let pinIndex = try XCTUnwrap(items.firstIndex { $0.action == .pin })
        return (index, items[index], pinIndex)
    }

    func testTheMarkdownButtonSitsJustBeforePinWhetherPinnedOrNot() throws {
        for pinned in [false, true] {
            for on in [false, true] {
                let button = try markdownButton(pinned: pinned, on: on)
                XCTAssertEqual(button.index + 1, button.pinIndex, "pinned \(pinned), on \(on)")
            }
        }
    }

    func testTheButtonNamesWhatItWillDoAndItsKey() throws {
        let off = try markdownButton(pinned: false, on: false).item
        XCTAssertEqual(off.title, "Show Markdown")
        XCTAssertEqual(off.keys, ["⌘", "M"])

        let on = try markdownButton(pinned: false, on: true).item
        XCTAssertEqual(on.title, "Show plain text")
        XCTAssertEqual(on.keys, ["⌘", "M"])
    }

    func testTheButtonIsFilledWhileMarkdownViewIsOn() throws {
        let off = try markdownButton(pinned: true, on: false).item
        let on = try markdownButton(pinned: true, on: true).item

        XCTAssertFalse(off.symbol.hasSuffix(".fill"), "an outline while off")
        XCTAssertEqual(on.symbol, off.symbol + ".fill", "the same symbol, filled, while on")
    }
}

// MARK: - Keys the panel catches

/// Calls the panel's own key methods with built events; nothing is posted to
/// the system, so no key can reach another app.
@MainActor
final class MarkdownViewKeyContractTests: XCTestCase {
    private var panel: PopupPanel!
    private var fired: [String] = []

    override func setUp() async throws {
        try await super.setUp()
        fired = []
        panel = PopupPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300))
        panel.onMarkdownCommand = { [unowned self] in fired.append("markdown") }
        panel.onPinCommand = { [unowned self] in fired.append("pin") }
        panel.onCopyCommand = { [unowned self] in fired.append("copy"); return true }
        panel.onOpenSettings = { [unowned self] in fired.append("settings") }
        panel.onTranslateAgainCommand = { [unowned self] in fired.append("translateAgain"); return true }
        panel.onEscape = { [unowned self] in fired.append("escape") }
    }

    override func tearDown() async throws {
        panel.close()
        panel = nil
        try await super.tearDown()
    }

    private func press(_ event: NSEvent) -> [String] {
        fired = []
        _ = panel.performKeyEquivalent(with: event)
        return fired
    }

    func testCommandMReachesOnlyTheMarkdownView() {
        fired = []
        XCTAssertTrue(panel.performKeyEquivalent(with: KeyPress.command("m", kVK_ANSI_M)), "the panel takes ⌘M")
        XCTAssertEqual(fired, ["markdown"])
    }

    func testOtherCommandsStillReachTheirOwnActions() {
        XCTAssertEqual(press(KeyPress.command("p", kVK_ANSI_P)), ["pin"], "⌘P")
        XCTAssertEqual(press(KeyPress.command("c", kVK_ANSI_C)), ["copy"], "⌘C copies the whole result")
        XCTAssertEqual(press(KeyPress.command(",", kVK_ANSI_Comma)), ["settings"], "⌘,")
        XCTAssertEqual(press(KeyPress.command("\r", kVK_Return)), ["translateAgain"], "⌘↩")
    }

    func testKeysNearCommandMDoNotTurnItOn() {
        XCTAssertEqual(press(KeyPress.command("v", kVK_ANSI_V)), [], "⌘V pastes in the editor")
        XCTAssertEqual(press(KeyPress.command("V", kVK_ANSI_V, shift: true)), [], "⌘⇧V")
        XCTAssertEqual(press(KeyPress.command("i", kVK_ANSI_I)), [], "⌘I")
        XCTAssertEqual(press(KeyPress.command("M", kVK_ANSI_M, shift: true)), [], "⌘⇧M")
        XCTAssertEqual(press(KeyPress.make("m", kVK_ANSI_M, modifiers: [.command, .option])), [], "⌥⌘M")
        XCTAssertEqual(press(KeyPress.make("m", kVK_ANSI_M, modifiers: [])), [], "m alone is typing")
    }

    func testEscapeStillReachesThePopup() {
        fired = []
        panel.sendEvent(KeyPress.escape)
        XCTAssertEqual(fired, ["escape"])
    }
}

/// Key events built in memory, for a panel's own key methods.
@MainActor
enum KeyPress {
    static func make(_ characters: String, _ keyCode: Int, modifiers: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0,
            context: nil, characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: UInt16(keyCode)
        )!
    }

    static func command(_ characters: String, _ keyCode: Int, shift: Bool = false) -> NSEvent {
        make(characters, keyCode, modifiers: shift ? [.command, .shift] : .command)
    }

    static var escape: NSEvent { make("\u{1b}", kVK_Escape, modifiers: []) }
}

// MARK: - The popup on screen

@MainActor
final class MarkdownViewPopupContractTests: XCTestCase {
    private var tempDir: URL!
    private var provider: MockLLMProvider!
    private var preset: Preset!
    private var controller: PopupWindowController!
    private var pasteboard: NSPasteboard!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        provider = MockLLMProvider()
        let provider = provider!
        let store = PresetStore(fileURL: tempDir.appendingPathComponent("presets.json"))
        preset = Preset(name: "Mock", providerID: "mock", modelID: "m1", systemPrompt: "Translate.")
        try store.add(preset)
        pasteboard = NSPasteboard(name: .init("MarkdownViewPopupContract-\(UUID().uuidString)"))
        let suite = "io.aiaz.transflex.tests.MarkdownViewPopupContract"
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: PopupViewModel.copyResultAutomaticallyKey)
        controller = PopupWindowController(
            presetStore: store,
            escapeHold: RecordingEscapeHold(),
            copySelection: { "hello" },
            selection: makeSelection(),
            translationService: TranslationService(provider: { _ in provider }, apiKey: { _ in "" }),
            pasteboard: PasteboardHelper(pasteboard: pasteboard),
            defaults: defaults,
            secretCheck: SecretCheck(isOn: { false }, isOnThisMac: { _ in false })
        )
    }

    override func tearDown() async throws {
        provider.finish()
        controller.hide()
        pasteboard.releaseGlobally()
        try? FileManager.default.removeItem(at: tempDir)
    }

    /// Replace Selection with no real keystrokes: the tests run inside the app.
    private func makeSelection() -> SelectionCapture {
        let board = NSPasteboard(name: .init("MarkdownViewPopupContract-replace-\(UUID().uuidString)"))
        addTeardownBlock { board.releaseGlobally() }
        return SelectionCapture(
            pasteboard: board,
            isTrusted: { true },
            modifiersHeld: { false },
            postCommandKey: { _ in },
            focus: .none,
            pollInterval: 1_000_000,
            copyTimeout: 30_000_000,
            restoreDelay: 1_000_000,
            pasteConfirmTimeout: 50_000_000
        )
    }

    private var vm: PopupViewModel { controller.viewModelForTesting! }

    /// The popup's panel on screen.
    private var panel: PopupPanel? {
        NSApp.windows.compactMap { $0 as? PopupPanel }.first { $0.isVisible && $0.frame == controller.panelFrame }
    }

    private func showPopup(translatedTo result: String) async throws {
        controller.show()
        provider.scriptedEvents = [.textDelta(result), .stop(reason: .complete)]
        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ self.vm.state == .done(result: result) }, "translated")
    }

    private func isStreaming(_ check: (String) -> Bool) -> Bool {
        if case .streaming(let text) = vm.state { return check(text) }
        return false
    }

    func testCommandMOnThePopupPanelTurnsMarkdownViewOnAndOff() async throws {
        try await showPopup(translatedTo: "# Tiêu đề")
        let panel = try XCTUnwrap(panel)
        XCTAssertFalse(vm.isMarkdownViewOn)

        XCTAssertTrue(panel.performKeyEquivalent(with: KeyPress.command("m", kVK_ANSI_M)))
        XCTAssertTrue(vm.isMarkdownViewOn)

        XCTAssertTrue(panel.performKeyEquivalent(with: KeyPress.command("m", kVK_ANSI_M)))
        XCTAssertFalse(vm.isMarkdownViewOn)
    }

    func testCommandPStillPinsAndLeavesMarkdownViewAsItWas() async throws {
        try await showPopup(translatedTo: "# Tiêu đề")
        let panel = try XCTUnwrap(panel)
        vm.toggleMarkdownView()

        XCTAssertTrue(panel.performKeyEquivalent(with: KeyPress.command("p", kVK_ANSI_P)))

        XCTAssertTrue(controller.isPinned)
        XCTAssertTrue(vm.isMarkdownViewOn)
        controller.togglePin()
    }

    func testCommandCOnThePanelCopiesThePlainText() async throws {
        try await showPopup(translatedTo: "**Đậm** và [link](https://example.org)")
        let panel = try XCTUnwrap(panel)
        vm.toggleMarkdownView()
        pasteboard.clearContents()

        XCTAssertTrue(panel.performKeyEquivalent(with: KeyPress.command("c", kVK_ANSI_C)))

        XCTAssertEqual(pasteboard.string(forType: .string), "**Đậm** và [link](https://example.org)")
    }

    func testTheAutomaticCopyOfATranslationFinishedInMarkdownViewIsPlainText() async throws {
        provider.scriptedEvents = [.textDelta("# Một\n")]
        provider.holdsOpen = true
        controller.show()
        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ self.isStreaming { !$0.isEmpty } }, "the first line")
        vm.toggleMarkdownView()
        pasteboard.clearContents()

        provider.send(.textDelta("- *hai*"))
        provider.finish()
        try await waitUntil({ self.vm.state == .done(result: "# Một\n- *hai*") }, "finished")
        try await waitUntil({ self.pasteboard.string(forType: .string) != nil }, "copied automatically")

        XCTAssertEqual(pasteboard.string(forType: .string), "# Một\n- *hai*")
    }

    func testEscapeStopsAMarkdownStreamAtOnce() async throws {
        provider.scriptedEvents = [.textDelta("- một\n  - hai\n")]
        provider.holdsOpen = true
        controller.show()
        vm.inputText = "Hello"
        vm.translate()
        try await waitUntil({ self.isStreaming { !$0.isEmpty } }, "streaming")
        vm.toggleMarkdownView()
        let panel = try XCTUnwrap(panel)

        panel.sendEvent(KeyPress.escape)

        XCTAssertEqual(vm.state, .done(result: "- một\n  - hai\n", stopped: true), "stopped by the time Esc returns")
        XCTAssertTrue(vm.isMarkdownViewOn, "what arrived stays in Markdown view")
    }

    func testReopeningWithTheLastTranslationKeptShowsPlainText() async throws {
        defaults.set(PopupResetPolicy.never.rawMinutes, forKey: PopupResetPolicy.storageKey)
        try await showPopup(translatedTo: "# Giữ lại")
        vm.toggleMarkdownView()

        controller.hide()
        controller.show()

        XCTAssertEqual(vm.state, .done(result: "# Giữ lại"), "Keep last translation brought it back")
        XCTAssertFalse(vm.isMarkdownViewOn)
    }

    func testTranslateAgainFromHistoryShowsPlainText() async throws {
        try await showPopup(translatedTo: "# Trước")
        vm.toggleMarkdownView()
        provider.scriptedEvents = [.textDelta("# Từ History"), .stop(reason: .complete)]

        controller.translateAgain(text: "From History", presetID: preset.id)
        try await waitUntil({ self.vm.state == .done(result: "# Từ History") }, "translated again from History")

        XCTAssertTrue(vm.canToggleMarkdownView)
        XCTAssertFalse(vm.isMarkdownViewOn)
    }

    func testTranslateSelectionOverAMarkdownPopupShowsPlainText() async throws {
        try await showPopup(translatedTo: "# Trước")
        vm.toggleMarkdownView()
        provider.scriptedEvents = [.textDelta("# Vùng chọn"), .stop(reason: .complete)]

        controller.quickTranslate(presetID: preset.id)
        try await waitUntil({ self.vm.state == .done(result: "# Vùng chọn") }, "Translate Selection result")

        XCTAssertTrue(vm.isOutputOnly)
        XCTAssertFalse(vm.isMarkdownViewOn)
    }

    /// The whole list arrives in one piece while the stream stays open, so
    /// only the Markdown view's own readings can move the column to its end.
    func testWhileANestedListStreamsItsNewestLineStaysInView() async throws {
        let lines = (1...30).flatMap { n in
            ["- Item \(n) of a long reply", "  - detail \(n)", "    1. step \(n)"]
        }
        let translation = lines.joined(separator: "\n")
        provider.scriptedEvents = [.textDelta(lines[0] + "\n")]
        provider.holdsOpen = true
        controller.quickTranslate(presetID: preset.id)
        try await waitUntil({ self.isStreaming { !$0.isEmpty } }, "the first line")
        vm.toggleMarkdownView()
        XCTAssertTrue(vm.isMarkdownViewOn)

        provider.send(.textDelta(lines.dropFirst().joined(separator: "\n")))
        try await waitUntil({ self.isStreaming { $0 == translation } }, "the whole list arrived and the stream is still open")

        try await waitUntil({
            guard self.isStreaming({ _ in true }), let scrollView = self.translationScrollView(),
                  let document = scrollView.documentView else { return false }
            let overflow = document.frame.height - scrollView.contentView.bounds.height
            return overflow > 100 && abs(self.hiddenAboveTop(scrollView) - overflow) < 2
        }, "while it still streams, the newest line of the formatted list is in view")
    }

    /// A smoke check against a layout that never settles: the main thread
    /// keeps running a 10 ms timer while a nested list streams in small pieces.
    func testANestedListStreamingInSmallPiecesNeverHoldsUpThePopup() async throws {
        let lines = (1...40).flatMap { n in
            ["- Item \(n) of a long reply\n", "  - detail \(n)\n", "    1. step \(n)\n"]
        }
        provider.scriptedEvents = lines.map { .textDelta($0) } + [.stop(reason: .complete)]
        provider.eventDelay = 8_000_000
        controller.quickTranslate(presetID: preset.id)
        try await waitUntil({ self.isStreaming { !$0.isEmpty } }, "the first line")
        vm.toggleMarkdownView()
        XCTAssertTrue(vm.isMarkdownViewOn)
        let probe = MainThreadProbe()

        try await waitUntil(timeout: 10, {
            if case .done = self.vm.state { return true }
            return false
        }, "the whole list arrived")
        probe.stop()

        XCTAssertGreaterThan(probe.ticks, 20, "the timer ran all along")
        XCTAssertLessThan(probe.longestGap, 1.0, "the main thread never stalled for a second")
        XCTAssertTrue(vm.isMarkdownViewOn)
    }

    func testAnOutputOnlyPopupGrowsDownForMarkdownAndKeepsItsSizeAfter() async throws {
        let translation = "# One\n# Two\n# Three\n## Four\n## Five\n- a\n  - b\n    - c"
        provider.scriptedEvents = [.textDelta(translation), .stop(reason: .complete)]
        controller.quickTranslate(presetID: preset.id)
        try await waitUntil({ self.vm.state == .done(result: translation) }, "finished")
        try await Task.sleep(nanoseconds: 300_000_000)
        let plain = controller.panelFrame

        vm.toggleMarkdownView()
        try await waitUntil({ self.controller.panelFrame.height > plain.height + 20 }, "taller for the formatted text")
        try await Task.sleep(nanoseconds: 300_000_000)
        let formatted = controller.panelFrame
        XCTAssertEqual(formatted.maxY, plain.maxY, accuracy: 1, "the top stays where it was")

        vm.toggleMarkdownView()
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(controller.panelFrame, formatted, "plain text again does not shrink it")
    }

    /// The scroll view that holds the Translation column in the popup on screen.
    private func translationScrollView() -> NSScrollView? {
        guard let content = panel?.contentView else { return nil }
        func scrollViews(in view: NSView) -> [NSScrollView] {
            let own = (view as? NSScrollView).map { [$0] } ?? []
            return own + view.subviews.flatMap(scrollViews)
        }
        // The column scrolls up and down; a table or code block inside it scrolls sideways.
        return scrollViews(in: content).first {
            !($0.documentView is NSTextView) && !$0.isHiddenOrHasHiddenAncestor && $0.hasVerticalScroller
        }
    }

    /// How much of the document sits above the visible part of the scroll view.
    private func hiddenAboveTop(_ scrollView: NSScrollView) -> CGFloat {
        guard let document = scrollView.documentView else { return 0 }
        let visible = scrollView.documentVisibleRect
        return document.isFlipped ? visible.minY - document.bounds.minY : document.bounds.maxY - visible.maxY
    }
}

/// How often, and with what longest pause, the main thread ran a 10 ms timer.
@MainActor
private final class MainThreadProbe {
    private(set) var longestGap: TimeInterval = 0
    private(set) var ticks = 0
    private var last = Date()
    private var timer: Timer?

    init() {
        let timer = Timer(timeInterval: 0.01, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        let now = Date()
        longestGap = max(longestGap, now.timeIntervalSince(last))
        last = now
        ticks += 1
    }

    /// Counts the pause up to now too, in case the timer never ran again.
    func stop() {
        timer?.invalidate()
        longestGap = max(longestGap, Date().timeIntervalSince(last))
    }
}

// MARK: - Keeping up while it streams

@MainActor
final class MarkdownViewThrottleContractTests: XCTestCase {
    func testTextThatNeverStopsChangingIsStillReadEveryTenthOfASecond() async throws {
        let clock = SteppedClock()
        let reads = ReadLog()
        let throttle = MarkdownThrottle(
            text: "w0",
            interval: .milliseconds(100),
            parse: { reads.parse($0) },
            now: { clock.now },
            sleep: { await clock.sleep(until: $0) }
        )
        var text = "w0"
        var expected = ["w0"]
        // Ten tenths of a second, a new word every 20 ms.
        for tenth in 1...10 {
            for step in 1...5 {
                clock.advance(by: .milliseconds(20))
                text += " w\(tenth)-\(step)"
                throttle.update(text: text, isStreaming: true)
            }
            let shown = text
            try await waitUntil({ MarkdownBlock.visibleText(of: throttle.blocks) == shown }, "tenth \(tenth) is drawn")
            expected.append(shown)
        }

        XCTAssertEqual(reads.texts, expected, "one reading per tenth of a second, of the newest text, though it never paused")

        text += " end"
        throttle.update(text: text, isStreaming: false)
        XCTAssertEqual(MarkdownBlock.visibleText(of: throttle.blocks), text, "the finished text shows at once")
    }
}

/// Time that moves only when the test says so.
@MainActor
private final class SteppedClock {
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

/// Every text read, in order.
private final class ReadLog: @unchecked Sendable {
    private let lock = NSLock()
    private var read: [String] = []

    var texts: [String] { lock.withLock { read } }

    func parse(_ text: String) -> [MarkdownBlock] {
        lock.withLock { read.append(text) }
        return MarkdownDocument(text).blocks
    }
}

// MARK: - Drawn in full

@MainActor
final class MarkdownViewLayoutContractTests: XCTestCase {
    /// Lays out the Markdown view `width` points wide, off screen, and returns
    /// the scroll views inside it that scroll sideways.
    private func sidewaysScrollViews(_ markdown: String, width: CGFloat) -> [NSScrollView] {
        let host = NSHostingView(rootView: MarkdownView(text: markdown, isStreaming: false).frame(width: width))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 800),
            styleMask: .borderless, backing: .buffered, defer: true
        )
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        func scrollViews(in view: NSView) -> [NSScrollView] {
            let own = (view as? NSScrollView).map { [$0] } ?? []
            return own + view.subviews.flatMap(scrollViews)
        }
        let found = scrollViews(in: host).filter { scrollView in
            guard let document = scrollView.documentView else { return false }
            return document.frame.width > scrollView.contentView.bounds.width + 1
        }
        window.contentView = nil
        return found
    }

    func testAWideTableScrollsSidewaysInsteadOfSqueezingItsColumns() {
        let table = """
        | First wide heading | Second wide heading | Third wide heading | Fourth wide heading |
        |---|---|---|---|
        | a | b | c | d |
        """
        let scrolling = sidewaysScrollViews(table, width: 300)

        XCTAssertEqual(scrolling.count, 1, "the table scrolls sideways")
        XCTAssertGreaterThan(scrolling.first?.documentView?.frame.width ?? 0, 600, "four headings side by side, not wrapped to fit")
    }

    func testALongCodeLineScrollsSidewaysInsteadOfWrapping() {
        let line = (1...40).map { "token\($0)" }.joined(separator: "_")
        let scrolling = sidewaysScrollViews("```\n\(line)\n```", width: 300)

        XCTAssertEqual(scrolling.count, 1, "the code block scrolls sideways")
        XCTAssertGreaterThan(scrolling.first?.documentView?.frame.width ?? 0, 1000, "the line stays on one line")
    }

    /// The Markdown view's height when laid out `width` points wide.
    private func height(_ markdown: String, width: CGFloat) -> CGFloat {
        NSHostingView(rootView: MarkdownView(text: markdown, isStreaming: false).frame(width: width)).fittingSize.height
    }

    func testATableCellThatWrapsMakesItsRowTaller() {
        func table(_ cell: String) -> String {
            "| Option | Meaning |\n|---|---|\n| port | \(cell) |\n| debug | Extra logging |"
        }
        let oneLine = height(table("Where it listens"), width: 660)
        let wrapped = height(table("Where the server listens for requests that come from the browser window on this Mac"), width: 660)

        XCTAssertGreaterThan(wrapped - oneLine, 10, "the cell's second line gets room in its own row, not over the next one")
    }

    func testANarrowTableAndShortCodeDoNotScroll() {
        let scrolling = sidewaysScrollViews("| a | b |\n|---|---|\n| 1 | 2 |\n\n```\nx = 1\n```", width: 300)

        XCTAssertEqual(scrolling.count, 0)
    }
}

// MARK: - What the document holds

final class MarkdownDocumentContractTests: XCTestCase {
    private func text(_ attributed: AttributedString) -> String {
        String(attributed.characters)
    }

    /// Every piece of styled text in the document, however deep.
    private func texts(in blocks: [MarkdownBlock]) -> [AttributedString] {
        blocks.flatMap { block -> [AttributedString] in
            switch block.kind {
            case .heading(_, let words), .paragraph(let words): [words]
            case .list(_, let items): items.flatMap { texts(in: $0.blocks) }
            case .quote(let inner): texts(in: inner)
            case .table(_, let header, let rows): header + rows.flatMap { $0 }
            case .code, .rule: []
            }
        }
    }

    private func run(_ word: String, in words: AttributedString) -> AttributedString.Runs.Run? {
        words.runs.first { text(AttributedString(words[$0.range])) == word }
    }

    /// The blocks as lines: `- ` or `3. ` opens a list item, `☐ `/`☑ ` a task
    /// box, `> ` a quote; a line inside an item is indented two spaces.
    private func outline(_ blocks: [MarkdownBlock]) -> [String] {
        blocks.flatMap { block -> [String] in
            switch block.kind {
            case .heading(let level, let words):
                return [String(repeating: "#", count: level) + " " + text(words)]
            case .paragraph(let words):
                return [text(words)]
            case .quote(let inner):
                return outline(inner).map { "> " + $0 }
            case .code(let language, let code):
                return ["```" + (language ?? "")] + code.components(separatedBy: "\n") + ["```"]
            case .table(let alignments, let header, let rows):
                let marks = alignments.map { alignment -> String in
                    switch alignment {
                    case .leading: ":--"
                    case .center: ":-:"
                    case .trailing: "--:"
                    }
                }
                return ([header.map(text), marks] + rows.map { $0.map(text) }).map { "|" + $0.joined(separator: "|") + "|" }
            case .rule:
                return ["---"]
            case .list(let ordered, let items):
                return items.flatMap { item -> [String] in
                    let box = item.checked.map { $0 ? "☑ " : "☐ " } ?? ""
                    let marker = (ordered ? "\(item.ordinal)." : "-") + " " + box
                    return outline(item.blocks).enumerated().map { $0.offset == 0 ? marker + $0.element : "  " + $0.element }
                }
            }
        }
    }

    // Headings

    func testHeadingSizesAndWeightAreTheOnesTheDesignGives() {
        XCTAssertEqual((1...6).map { MarkdownType.headingSize(level: $0) }, [28, 24, 21, 19, 17, 15])
        XCTAssertEqual(MarkdownType.headingWeight, .semibold)
    }

    func testEverySixHeadingLevelsAreReadAndASeventhHashIsText() {
        let document = MarkdownDocument("# h1\n## h2\n### h3\n#### h4\n##### h5\n###### h6\n####### seven")

        XCTAssertEqual(outline(document.blocks), [
            "# h1", "## h2", "### h3", "#### h4", "##### h5", "###### h6", "####### seven",
        ])
        guard case .paragraph = document.blocks.last?.kind else { return XCTFail("seven hashes make a paragraph") }
    }

    // Lists

    func testNestedListsKeepMarkersNumbersAndDepth() {
        let document = MarkdownDocument("""
        - fruit
          - apple
            1. red
            2. green
          - pear
        - veg

        7. seven
        8. eight
           - inner
        """)

        XCTAssertEqual(outline(document.blocks), [
            "- fruit", "  - apple", "    1. red", "    2. green", "  - pear", "- veg",
            "7. seven", "8. eight", "  - inner",
        ])
    }

    func testAListItemKeepsItsParagraphsAndCodeInsideIt() {
        let document = MarkdownDocument("""
        1. first para

           second para

           ```
           let x = 1
           ```

               indented code
        2. next
        """)

        XCTAssertEqual(outline(document.blocks), [
            "1. first para", "  second para", "  ```", "  let x = 1", "  ```", "  ```", "  indented code", "  ```", "2. next",
        ])
        XCTAssertEqual(document.blocks.count, 1, "one list; nothing fell out of it")
    }

    func testTaskItemsShowBoxesInsteadOfBrackets() {
        let document = MarkdownDocument("""
        1. [x] shipped
        2. [ ] waiting

        - [ ] outer
          - [x] inner
        - [x]no space
        """)

        XCTAssertEqual(outline(document.blocks), [
            "1. ☑ shipped", "2. ☐ waiting", "- ☐ outer", "  - ☑ inner", "- [x]no space",
        ])
    }

    // Quotes

    func testAQuoteKeepsEachOfItsParagraphs() {
        let document = MarkdownDocument("> one\n>\n> two **bold**\n>\n> three\n\noutside")

        XCTAssertEqual(outline(document.blocks), ["> one", "> two bold", "> three", "outside"])
        guard case .quote(let inner) = document.blocks.first?.kind else { return XCTFail("a quote first") }
        XCTAssertEqual(inner.count, 3, "three paragraphs in one quote")
    }

    // Code

    func testCodeKeepsItsLinesSpacesAndMarkupAsTyped() {
        let document = MarkdownDocument("~~~python\ndef f():\n\treturn \"*not* <b>bold</b> &amp;\"   \n\n  # not a heading\n~~~")

        XCTAssertEqual(document.blocks.map(\.kind), [
            .code(language: "python", text: "def f():\n\treturn \"*not* <b>bold</b> &amp;\"   \n\n  # not a heading"),
        ])
    }

    // Tables

    func testATableKeepsEachCellInItsRowAndColumnWithItsAlignment() {
        let document = MarkdownDocument("""
        | Left | Centre | Right | Plain |
        |:-----|:------:|------:|-------|
        | a1 | b1 | c1 | d1 |
        | a2 | b2 | c2 | x \\| y |
        """)

        XCTAssertEqual(document.blocks.map(\.kind), [
            .table(
                alignments: [.leading, .center, .trailing, .leading],
                header: ["Left", "Centre", "Right", "Plain"].map { AttributedString($0) },
                rows: [
                    ["a1", "b1", "c1", "d1"].map { AttributedString($0) },
                    ["a2", "b2", "c2", "x | y"].map { AttributedString($0) },
                ]
            ),
        ])
    }

    func testATableCellKeepsBoldItalicAndCode() throws {
        let document = MarkdownDocument("| h |\n|---|\n| **b** *i* `c` |")
        guard case .table(_, _, let rows)? = document.blocks.first?.kind else { return XCTFail("no table") }
        let cell = try XCTUnwrap(rows.first?.first)

        XCTAssertEqual(text(cell), "b i c")
        XCTAssertEqual(run("b", in: cell)?.inlinePresentationIntent, .stronglyEmphasized)
        XCTAssertEqual(run("i", in: cell)?.inlinePresentationIntent, .emphasized)
        XCTAssertEqual(run("c", in: cell)?.inlinePresentationIntent, .code)
    }

    // Inline styles and rules

    func testEachInlineStyleKeepsItsKindAndALinkShowsOnlyItsText() throws {
        let document = MarkdownDocument("***both*** **b** *i* `c` ~~s~~ [the docs](https://example.org/a/long/path)")
        let words = try XCTUnwrap(texts(in: document.blocks).first)

        XCTAssertEqual(text(words), "both b i c s the docs", "no marks and no address")
        XCTAssertEqual(run("both", in: words)?.inlinePresentationIntent, [.stronglyEmphasized, .emphasized])
        XCTAssertEqual(run("b", in: words)?.inlinePresentationIntent, .stronglyEmphasized)
        XCTAssertEqual(run("i", in: words)?.inlinePresentationIntent, .emphasized)
        XCTAssertEqual(run("c", in: words)?.inlinePresentationIntent, .code)
        XCTAssertEqual(run("s", in: words)?.inlinePresentationIntent, .strikethrough)
        XCTAssertEqual(run("the docs", in: words)?.link, URL(string: "https://example.org/a/long/path"))
    }

    func testThreeDashesStarsOrUnderscoresDrawARule() {
        let document = MarkdownDocument("a\n\n---\n\nb\n\n***\n\nc\n\n___\n\nd")

        XCTAssertEqual(outline(document.blocks), ["a", "---", "b", "---", "c", "---", "d"])
    }

    func testDashesRightUnderALineMakeItAHeadingAsCommonMarkReadsIt() {
        XCTAssertEqual(outline(MarkdownDocument("Title\n---").blocks), ["## Title"])
    }

    // The whole sample

    func testASampleWithEveryKindOfBlockReadsWordForWordInOrder() throws {
        let sample = """
        # Notes &amp; tips

        Intro with **bold**, *italic*, `code`, ~~old~~ and a [link](https://example.org/x "title").
        Escaped \\*stars\\* and 2*3*4.<!-- hidden -->

        - one
          - two
        1. three

        - [x] done

        > quoted
        >
        > again

        | H1 | H2 |
        |:--|--:|
        | c1 | **c2** |

        ```
        raw **text**
        ```

        ---

        ![alt text](https://example.org/i.png)

        <b>html</b> &lt;tag&gt;
        """
        let document = MarkdownDocument(sample)

        XCTAssertEqual(document.visibleText, """
        Notes & tips
        Intro with bold, italic, code, old and a link.
        Escaped *stars* and 234.
        one
        two
        three
        done
        quoted
        again
        H1 | H2
        c1 | c2
        raw **text**
        alt text
        <b>html</b> <tag>
        """)
        let intro = try XCTUnwrap(texts(in: document.blocks).first { text($0).hasPrefix("Intro") })
        XCTAssertEqual(run("3", in: intro)?.inlinePresentationIntent, .emphasized, "2*3*4 as CommonMark reads it")
        XCTAssertNil(run("*stars*", in: intro)?.inlinePresentationIntent, "escaped stars stay stars")
    }

    // Safety

    func testImagesShowTheirDescriptionAndNothingCanLoadThemAnywhere() {
        let document = MarkdownDocument("""
        # Logo ![heading image](https://example.org/h.png)

        - item ![list image](https://example.org/l.png)

        > ![quote image](https://example.org/q.png)

        | cell |
        |---|
        | ![cell image](https://example.org/c.png) |

        ![by reference][logo]

        [logo]: https://example.org/logo.png
        """)
        let all = texts(in: document.blocks)

        XCTAssertEqual(document.visibleText, """
        Logo heading image
        item list image
        quote image
        cell
        cell image
        by reference
        """)
        XCTAssertGreaterThan(all.count, 0)
        XCTAssertEqual(all.flatMap { $0.runs.compactMap(\.imageURL) }, [], "no image address is left to load")
        XCTAssertEqual(all.flatMap { $0.runs.compactMap(\.link) }, [], "nor a link to it")
    }

    func testHTMLShowsAsTextAndItsCommentsHide() {
        let document = MarkdownDocument("""
        <img src="https://example.org/track.png">

        Text <img src="https://example.org/pixel.gif"> and <script>alert(1)</script>.

        <!--
        a comment
        over lines
        -->

        <script>
        fetch("https://example.org")
        </script>

        <iframe src="https://example.org"></iframe>
        """)
        let all = texts(in: document.blocks)

        XCTAssertEqual(document.visibleText, """
        <img src="https://example.org/track.png">
        Text <img src="https://example.org/pixel.gif"> and <script>alert(1)</script>.
        <script>
        fetch("https://example.org")
        </script>
        <iframe src="https://example.org"></iframe>
        """)
        XCTAssertGreaterThan(all.count, 0)
        XCTAssertEqual(all.flatMap { $0.runs.compactMap(\.imageURL) }, [])
        XCTAssertEqual(all.flatMap { $0.runs.compactMap(\.link) }, [])
    }

    func testTwoHTMLBlocksInARowShowEachOnItsOwnLine() {
        // Foundation's parser hands two HTML blocks in a row back as one run,
        // without the blank line between them: their lines stay, the gap does not.
        let document = MarkdownDocument("<div>first</div>\n\n<div>second</div>")

        XCTAssertEqual(texts(in: document.blocks).map(text), ["<div>first</div>\n<div>second</div>"])
    }

    func testWhenTheParserFailsThePlainTextShows() {
        struct Failure: Error {}

        let document = MarkdownDocument("# Tiêu đề\n\n**đậm**", parse: { _ in throw Failure() })

        XCTAssertEqual(document.visibleText, "# Tiêu đề\n\n**đậm**", "every character, not an empty view")
    }

    func testOnlyHTTPAndHTTPSLinksStayClickable() {
        let document = MarkdownDocument("""
        [web](https://example.org/a) [plain](http://example.org/b) [loud](HTTPS://EXAMPLE.ORG/C) \
        [file](file:///etc/passwd) [js](javascript:alert(1)) [mail](mailto:a@example.org) \
        [data](data:text/html,hi) [relative](/Applications) [settings](x-apple.systempreferences:com.apple.preference) \
        [ref][r] <ftp://example.org/f>

        [r]: file:///System
        """)
        let all = texts(in: document.blocks)

        XCTAssertEqual(all.map(text), [
            "web plain loud file js mail data relative settings ref ftp://example.org/f",
        ], "every link still shows its words")
        XCTAssertEqual(all.flatMap { $0.runs.compactMap(\.link) }.map { $0.absoluteString.lowercased() }, [
            "https://example.org/a", "http://example.org/b", "https://example.org/c",
        ])
    }

    func testOnlyWebLinksStayClickableInHeadingsListsQuotesAndTables() {
        let document = MarkdownDocument("""
        # [h](https://example.org/h) [hf](file:///h)

        - [l](https://example.org/l) [lf](javascript:void(0))

        > [q](https://example.org/q) [qf](file:///q)

        | t |
        |---|
        | [c](https://example.org/c) [cf](mailto:c@example.org) |
        """)

        let links = texts(in: document.blocks).flatMap { $0.runs.compactMap(\.link) }
        XCTAssertEqual(links.map(\.absoluteString), [
            "https://example.org/h", "https://example.org/l", "https://example.org/q", "https://example.org/c",
        ])
    }

    func testTheWebCheckAcceptsOnlyHTTPAndHTTPS() throws {
        let web = ["https://example.org", "http://example.org", "HTTPS://example.org"]
        let other = ["file:///etc/passwd", "javascript:alert(1)", "mailto:a@example.org", "ftp://example.org", "/Applications", "data:text/plain,x"]

        for address in web {
            XCTAssertTrue(MarkdownDocument.isWeb(try XCTUnwrap(URL(string: address))), address)
        }
        for address in other {
            XCTAssertFalse(MarkdownDocument.isWeb(try XCTUnwrap(URL(string: address))), address)
        }
    }
}
