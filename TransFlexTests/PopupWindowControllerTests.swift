import Carbon.HIToolbox
import XCTest
@testable import TransFlex

/// Opening a TransFlex window hides the Replace failure banner and gives Esc
/// back first; a Translate Selection failure shows a banner, not the popup.
@MainActor
final class PopupWindowControllerTests: XCTestCase {
    private var tempDir: URL!
    private var hold: RecordingEscapeHold!
    private var provider: MockLLMProvider!
    private var preset: Preset!
    private var copied: Result<String, Error> = .success("hello")
    private var copyCount = 0
    private var controller: PopupWindowController!
    private var pasteboard: NSPasteboard!
    private var defaults: UserDefaults!
    /// What the fake Replace selection reports: whether Accessibility is
    /// granted, and every text a ⌘V would have pasted.
    private var trusted = true
    private var replaceCopies = 0
    private var pasted: [String] = []

    private var replaceSelection = "hello"
    /// Translate Area's capture and text reading, set up by `useTranslateArea`.
    private var area: AreaFakes!
    /// The presets `useTranslateArea` gives the controller.
    private var areaStore: PresetStore!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        hold = RecordingEscapeHold()
        provider = MockLLMProvider()
        let provider = provider!
        let store = PresetStore(fileURL: tempDir.appendingPathComponent("presets.json"))
        preset = Preset(name: "Mock", providerID: "mock", modelID: "m1", systemPrompt: "Translate.")
        try store.add(preset)
        pasteboard = NSPasteboard(name: .init("PopupWindowControllerTests-\(UUID().uuidString)"))
        // A fixed name: a fresh one per run leaves an empty plist behind each time.
        let suite = "io.aiaz.transflex.tests.PopupWindowController"
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: PopupViewModel.copyResultAutomaticallyKey)
        controller = PopupWindowController(
            presetStore: store,
            escapeHold: hold,
            copySelection: { [unowned self] in
                copyCount += 1
                return try copied.get()
            },
            selection: makeSelection(),
            translationService: TranslationService(provider: { _ in provider }, apiKey: { _ in "" }),
            pasteboard: PasteboardHelper(pasteboard: pasteboard),
            defaults: defaults
        )
    }

    /// Replace Selection without real keystrokes: the tests run inside the
    /// app, and the real capture would send ⌘C and ⌘V to whatever is in front.
    private func makeSelection() -> SelectionCapture {
        let board = NSPasteboard(name: .init("PopupWindowControllerTests-replace-\(UUID().uuidString)"))
        addTeardownBlock { board.releaseGlobally() }
        return SelectionCapture(
            pasteboard: board,
            isTrusted: { [unowned self] in trusted },
            modifiersHeld: { false },
            postCommandKey: { [unowned self] key in
                if key == CGKeyCode(kVK_ANSI_C) {
                    replaceCopies += 1
                    board.clearContents()
                    board.setString(replaceSelection, forType: .string)
                } else if key == CGKeyCode(kVK_ANSI_V) {
                    pasted.append(board.string(forType: .string) ?? "")
                }
            },
            focus: .none,
            pollInterval: 1_000_000,
            copyTimeout: 30_000_000,
            restoreDelay: 1_000_000,
            pasteConfirmTimeout: 50_000_000
        )
    }

    /// A full Popup with a draft, pinned and moved off its default place.
    private func showPinnedPopup() -> NSRect {
        controller.show()
        controller.viewModelForTesting?.inputText = "draft"
        controller.togglePin()
        let opened = controller.panelFrame
        controller.movePanel(toTopLeft: NSPoint(x: opened.minX + 40, y: opened.maxY - 40))
        return controller.panelFrame
    }

    override func tearDown() async throws {
        controller.hide()
        hud.hide()
        try? FileManager.default.removeItem(at: tempDir)
    }

    private var hud: ReplaceHUD { controller.replaceHUD }

    private func showFailureBanner() {
        hud.showFailed(message: "Boom.", onOpenPopup: {}, onRetry: {})
    }

    private var selectionBanner: SelectionBanner? {
        if case .selectionFailed(let banner) = hud.model.phase, hud.isShowing { return banner }
        return nil
    }

    // MARK: Replace banner and Esc

    func testShowingPopupHidesBannerAndReleases() {
        showFailureBanner()
        XCTAssertTrue(hold.isHeld, "the controller's banner uses the shared hold")
        controller.show()
        XCTAssertFalse(hud.isShowing)
        XCTAssertFalse(hold.isHeld)
    }

    func testHideReplaceBannerReleases() {
        showFailureBanner()
        XCTAssertTrue(hold.isHeld)
        controller.hideReplaceBanner()
        XCTAssertFalse(hud.isShowing)
        XCTAssertFalse(hold.isHeld)
    }

    func testShowingPopupDuringARunKeepsItsCapsule() {
        hud.showTranslating(presetName: "EN") {}
        controller.show()
        XCTAssertTrue(hud.isShowing)
    }

    func testFailureWhilePopupIsOpenGoesToThePopup() {
        controller.show()
        controller.reportReplaceFailure(LLMError.server(status: 503, body: ""), presetID: UUID())
        XCTAssertFalse(hud.isShowing)
        XCTAssertFalse(hold.isHeld)
    }

    // MARK: Pin

    func testPinnedPopupStaysWhenAnotherAppComesForward() {
        controller.show()
        controller.togglePin()

        controller.otherAppCameForward(bundleID: "com.apple.TextEdit")
        XCTAssertTrue(controller.isVisible)
        XCTAssertTrue(controller.isPinned)

        controller.togglePin()
        controller.otherAppCameForward(bundleID: "com.apple.TextEdit")
        XCTAssertFalse(controller.isVisible, "unpinned, it hides as before")
    }

    func testHidingUnpins() {
        controller.show()
        controller.togglePin()
        XCTAssertTrue(controller.isPinned)

        controller.hide()

        XCTAssertFalse(controller.isPinned, "a pin lasts one open")
    }

    func testHidingThePopupEndsHideText() async throws {
        provider.scriptedEvents = [.textDelta("xin chào"), .stop(reason: .complete)]
        controller.show()
        let viewModel = try XCTUnwrap(controller.viewModelForTesting)
        viewModel.inputText = "hello"
        viewModel.translate()
        try await waitUntil({ viewModel.state == .done(result: "xin chào") }, "translation done")
        viewModel.hideOriginal()
        XCTAssertTrue(viewModel.isOriginalHidden)

        controller.hide()
        controller.show()

        XCTAssertEqual(viewModel.inputText, "hello", "the Draft is kept")
        XCTAssertEqual(viewModel.state, .done(result: "xin chào"))
        XCTAssertFalse(viewModel.isOriginalHidden, "hiding the Original lasts one open")
    }

    func testToggleWhilePinnedClosesAndUnpins() {
        controller.show()
        controller.togglePin()

        controller.toggle()

        XCTAssertFalse(controller.isVisible)
        XCTAssertFalse(controller.isPinned)
    }

    func testNextOpenAfterAPinIsUnpinnedAtTheDefaultFrame() {
        controller.show(at: NSPoint(x: 200, y: 200))
        let defaultFrame = controller.panelFrame
        controller.togglePin()
        controller.movePanel(toTopLeft: NSPoint(x: defaultFrame.minX + 40, y: defaultFrame.maxY - 40))
        XCTAssertNotEqual(controller.panelFrame, defaultFrame)

        controller.hide()
        controller.show(at: NSPoint(x: 200, y: 200))

        XCTAssertFalse(controller.isPinned)
        XCTAssertEqual(controller.panelFrame, defaultFrame)
    }

    func testPinSurvivesSettingsClose() async throws {
        controller.show()
        controller.togglePin()
        controller.movePanel(toTopLeft: NSPoint(x: controller.panelFrame.minX + 40, y: controller.panelFrame.maxY - 40))
        let moved = controller.panelFrame

        controller.keepThroughOtherWindowClose()
        try await Task.sleep(nanoseconds: 500_000_000)
        // The app that was behind Settings comes forward as it closes.
        controller.otherAppCameForward(bundleID: "com.apple.TextEdit")

        XCTAssertTrue(controller.isVisible)
        XCTAssertTrue(controller.isPinned)
        XCTAssertEqual(controller.panelFrame, moved)
    }

    /// SwiftUI's hosting view takes the mouse-down itself, so the panel's
    /// `isMovableByWindowBackground` never moves the popup.
    func testEmptyHeaderSpaceDragsThePopup() async throws {
        controller.show()
        let width = controller.panelFrame.width

        try await waitUntil({
            self.controller.hitView(atTopLeftOffset: NSPoint(x: width * 0.5, y: 22)) is WindowDragView
        }, "the empty part of the header is a drag area")
    }

    /// The popup rarely holds the keyboard while another app is in front;
    /// without this the first press only focuses the panel and nothing moves.
    func testDragAreaTakesTheFirstClick() {
        XCTAssertTrue(WindowDragView().acceptsFirstMouse(for: nil))
    }

    /// A pinned popup rarely holds the keyboard, and with the Original
    /// hidden it has no text field whose click would bring it.
    func testAPressOnThePinnedPopupAsksForTheKeyboard() async throws {
        let frame = showPinnedPopup()
        let asked = controller.panelKeyRequests

        controller.pressPanel(atTopLeftOffset: NSPoint(x: frame.width * 0.5, y: frame.height - 12))

        XCTAssertEqual(controller.panelKeyRequests, asked + 1)
    }

    /// Dragging the popup aside must not take the keyboard from the app
    /// the user is typing in.
    func testAPressOnTheDragAreaLeavesTheKeyboardAlone() async throws {
        let frame = showPinnedPopup()
        let header = NSPoint(x: frame.width * 0.5, y: 22)
        try await waitUntil({ self.controller.hitView(atTopLeftOffset: header) is WindowDragView }, "drag area")
        let asked = controller.panelKeyRequests

        controller.pressPanel(atTopLeftOffset: header)

        XCTAssertEqual(controller.panelKeyRequests, asked)
    }

    /// The user pinned the popup to work in another app: Settings closing
    /// must not hand the popup a keyboard it did not have.
    func testSettingsCloseDoesNotAskTheKeyboardForAPinnedPopup() async throws {
        _ = showPinnedPopup()
        let asked = controller.panelKeyRequests

        controller.keepThroughOtherWindowClose()
        try await Task.sleep(nanoseconds: 500_000_000)

        XCTAssertTrue(controller.isVisible)
        XCTAssertEqual(controller.panelKeyRequests, asked)
    }

    func testSettingsCloseGivesAnUnpinnedPopupTheKeyboardBack() async throws {
        controller.show()
        let asked = controller.panelKeyRequests

        controller.keepThroughOtherWindowClose()
        try await Task.sleep(nanoseconds: 500_000_000)

        XCTAssertEqual(controller.panelKeyRequests, asked + 1)
    }

    /// A pinned popup is not made key when Settings closes, so the key
    /// check that rides on becoming key has to run on its own.
    func testSettingsCloseClearsTheMissingKeyCardInAPinnedPopup() async throws {
        _ = showPinnedPopup()
        controller.viewModelForTesting?.state = .missingKey(providerID: "mock")

        controller.keepThroughOtherWindowClose()
        try await Task.sleep(nanoseconds: 500_000_000)

        XCTAssertEqual(controller.viewModelForTesting?.state, .idle)
    }

    /// Welcome's last button opens the Popup; one that is up and pinned
    /// would otherwise be emptied and recentred while still pinned.
    func testOpeningThePopupAgainEndsThePin() {
        _ = showPinnedPopup()

        controller.show()

        XCTAssertFalse(controller.isPinned)
    }

    // MARK: Secret check

    private static let flagged = "deploy with \(SecretScannerTests.githubToken) today"

    private func isSecretCard(_ state: PopupState?) -> Bool {
        if case .secretFound = state { return true }
        return false
    }

    func testFlaggedTextIsNotKeptAsDraftWhenThePopupHides() {
        controller.show()
        controller.viewModelForTesting?.inputText = Self.flagged
        controller.viewModelForTesting?.translate()
        XCTAssertTrue(isSecretCard(controller.viewModelForTesting?.state))

        controller.hide()
        controller.show()

        XCTAssertEqual(controller.viewModelForTesting?.inputText, "")
        XCTAssertEqual(controller.viewModelForTesting?.state, .idle)
    }

    func testFlaggedTextBeingEditedIsNotKeptEither() {
        controller.show()
        controller.viewModelForTesting?.inputText = Self.flagged
        controller.viewModelForTesting?.translate()
        controller.viewModelForTesting?.dismissError()

        controller.hide()
        controller.show()

        XCTAssertEqual(controller.viewModelForTesting?.inputText, "")
    }

    func testSendAnywayEndsWhenThePopupHides() async throws {
        provider.scriptedEvents = [.textDelta("xin chào")]
        controller.show()
        controller.viewModelForTesting?.inputText = Self.flagged
        controller.viewModelForTesting?.translate()
        controller.viewModelForTesting?.sendAnyway()
        try await waitUntil({ self.controller.viewModelForTesting?.state == .done(result: "xin chào") })

        controller.hide()
        controller.show()
        XCTAssertEqual(controller.viewModelForTesting?.inputText, Self.flagged, "a text sent anyway is kept like any Draft")

        controller.viewModelForTesting?.translate()
        XCTAssertTrue(isSecretCard(controller.viewModelForTesting?.state), "the next send asks again")
    }

    private func isSecretBanner() -> Bool {
        if case .secretFound = hud.model.phase, hud.isShowing { return true }
        return false
    }

    func testReplaceSelectionWithASecretShowsItsBannerAndSendsNothing() async throws {
        replaceSelection = Self.flagged

        controller.quickReplace(presetID: preset.id)

        try await waitUntil({ self.isSecretBanner() }, "the secret banner shows")
        XCTAssertTrue(provider.capturedMessages.isEmpty)
        XCTAssertEqual(pasted, [])
        XCTAssertFalse(controller.isVisible, "no popup")
        XCTAssertTrue(hold.isHeld)

        hold.press()
        XCTAssertFalse(hud.isShowing)
        XCTAssertFalse(hold.isHeld)
    }

    func testPinnedPopupKeepsItsContentWhenReplaceFindsASecret() async throws {
        _ = showPinnedPopup()
        replaceSelection = Self.flagged

        controller.quickReplace(presetID: preset.id)

        try await waitUntil({ self.isSecretBanner() }, "the secret banner shows")
        XCTAssertEqual(controller.viewModelForTesting?.inputText, "draft")
        XCTAssertTrue(controller.isPinned)
    }

    /// Two presses can both pass the running check before the first run
    /// starts; the second run then does nothing and must leave the capsule.
    func testAReplaceThatDidNotStartLeavesTheRunningCapsule() async throws {
        provider.holdsOpen = true

        controller.quickReplace(presetID: preset.id)
        controller.quickReplace(presetID: preset.id)
        try await waitUntil({ !self.provider.capturedMessages.isEmpty }, "the first run is translating")
        try await Task.sleep(nanoseconds: 100_000_000)

        XCTAssertTrue(hud.isRunning, "still the capsule of the run in flight, not Replaced")
        hold.press()
    }

    func testSendAnywayOnTheBannerSendsTheSelection() async throws {
        provider.scriptedEvents = [.textDelta("xin chào")]
        replaceSelection = Self.flagged
        controller.quickReplace(presetID: preset.id)
        try await waitUntil({ self.isSecretBanner() }, "the secret banner shows")

        hud.model.onSendAnyway()

        try await waitUntil({ !self.provider.capturedMessages.isEmpty }, "the selection is sent")
        XCTAssertTrue(provider.capturedMessages.last?.content.contains(SecretScannerTests.githubToken) ?? false)
        XCTAssertEqual(replaceCopies, 1, "an unknown source app gets no second ⌘C")
    }

    func testTranslateSelectionWithASecretOpensTheCardAndKeepsThePopupsDraft() async throws {
        controller.show()
        controller.viewModelForTesting?.inputText = "draft"
        controller.hide()
        copied = .success(Self.flagged)

        controller.quickTranslate(presetID: preset.id)

        try await waitUntil({ self.isSecretCard(self.controller.viewModelForTesting?.state) }, "the card shows")
        XCTAssertTrue(controller.isVisible)
        XCTAssertEqual(controller.viewModelForTesting?.isOutputOnly, true)
        XCTAssertNil(selectionBanner)
        XCTAssertTrue(provider.capturedMessages.isEmpty, "nothing was sent")

        controller.hide()
        controller.show()
        XCTAssertEqual(controller.viewModelForTesting?.inputText, "draft")
    }

    /// The card replaces a pinned Popup without hiding it; the Draft's clock
    /// still starts there, or the next open would drop the Draft at once.
    func testDraftSurvivesAPermissionCardShownInThePinnedPopup() {
        _ = showPinnedPopup()
        controller.reportReplaceFailure(SelectionCapture.Failure.accessibilityNotGranted, presetID: preset.id)
        controller.hide()

        controller.show()

        XCTAssertEqual(controller.viewModelForTesting?.inputText, "draft")
    }

    func testPresetShortcutGivesAVisiblePinnedPopupTheKeyboard() {
        let frame = showPinnedPopup()
        let asked = controller.panelKeyRequests

        controller.openForPreset(id: preset.id)

        XCTAssertEqual(controller.panelKeyRequests, asked + 1)
        XCTAssertTrue(controller.isPinned)
        XCTAssertEqual(controller.panelFrame, frame, "a visible popup is not opened again")
        XCTAssertEqual(controller.viewModelForTesting?.inputText, "draft")
    }

    /// The Open shortcut asks for the keyboard to type: with the Original
    /// hidden there would be nowhere to type.
    func testPresetShortcutShowsTheOriginalOfAPinnedPopup() throws {
        _ = showPinnedPopup()
        let vm = try XCTUnwrap(controller.viewModelForTesting)
        vm.state = .done(result: "Xin chào")
        vm.hideOriginal()
        XCTAssertTrue(vm.isOriginalHidden)

        controller.openForPreset(id: preset.id)

        XCTAssertFalse(vm.isOriginalHidden)
        XCTAssertEqual(vm.state, .done(result: "Xin chào"))
    }

    func testPresetShortcutOpensAHiddenPopup() {
        controller.openForPreset(id: preset.id)

        XCTAssertTrue(controller.isVisible)
        XCTAssertEqual(controller.viewModelForTesting?.selectedPresetID, preset.id)
    }

    /// The drag area sits behind the header: its controls keep their clicks.
    func testHeaderControlsAreNotTheDragArea() async throws {
        _ = showPinnedPopup()
        let width = controller.panelFrame.width
        try await waitUntil({
            self.controller.hitView(atTopLeftOffset: NSPoint(x: width * 0.5, y: 24)) is WindowDragView
        }, "the header is laid out")

        // Preset picker, then History, Settings, Pin and Close from the right edge.
        for x in [60, width - 123, width - 93, width - 63, width - 33] {
            let hit = controller.hitView(atTopLeftOffset: NSPoint(x: x, y: 24))
            XCTAssertNotNil(hit, "x=\(x)")
            XCTAssertFalse(hit is WindowDragView, "x=\(x) lands on the drag area")
        }
    }

    func testPinnedPopupGrowsFromWhereItWasMoved() async throws {
        provider.scriptedEvents = [.textDelta("xin chào"), .stop(reason: .complete)]
        controller.quickTranslate(presetID: preset.id)
        try await waitUntil({ self.controller.viewModelForTesting?.state == .done(result: "xin chào") }, "translation done")
        controller.togglePin()
        let opened = controller.panelFrame
        controller.movePanel(toTopLeft: NSPoint(x: opened.minX - 30, y: opened.maxY - 30))
        let moved = controller.panelFrame

        // Sent on every poll: the view's own late measurement may overwrite one report.
        try await waitUntil({
            self.controller.viewModelForTesting?.reportOutputHeight(content: 300, visible: 20, from: .translationColumn)
            return self.controller.panelFrame.height > moved.height + 1
        }, "the popup grows with its content")
        XCTAssertEqual(controller.panelFrame.minX, moved.minX)
        XCTAssertEqual(controller.panelFrame.maxY, moved.maxY)
        XCTAssertTrue(controller.isPinned)
    }

    func testShowInputWhilePinnedKeepsTopLeft() async throws {
        controller.quickTranslate(presetID: preset.id)
        try await waitUntil({ self.controller.isVisible }, "the Output-only popup is shown")
        controller.togglePin()
        // Near the screen's top-left corner, where the Popup fits at any screen size.
        let opened = controller.panelFrame
        let visible = try XCTUnwrap(NSScreen.screens.first { $0.frame.intersects(opened) }).visibleFrame
        controller.movePanel(toTopLeft: NSPoint(x: visible.minX + 20, y: visible.maxY - 20))
        let moved = controller.panelFrame

        controller.viewModelForTesting?.showInput()

        let frame = controller.panelFrame
        XCTAssertGreaterThan(frame.height, moved.height, "the Popup is taller than the Output-only popup")
        XCTAssertEqual(frame.minX, moved.minX)
        XCTAssertEqual(frame.maxY, moved.maxY)
        XCTAssertTrue(controller.isPinned)
    }

    func testTranslateAgainUnpinsAndRecentres() {
        controller.show()
        let defaultFrame = controller.panelFrame
        controller.togglePin()
        controller.movePanel(toTopLeft: NSPoint(x: defaultFrame.minX + 40, y: defaultFrame.maxY - 40))

        controller.translateAgain(text: "hello", presetID: preset.id)

        XCTAssertTrue(controller.isVisible)
        XCTAssertFalse(controller.isPinned)
        XCTAssertEqual(controller.panelFrame, defaultFrame)
    }

    // MARK: Shortcuts while pinned

    func testPinnedTranslateSelectionIsRefusedWithABanner() async throws {
        let frame = showPinnedPopup()

        controller.quickTranslate(presetID: preset.id)

        XCTAssertEqual(selectionBanner?.title, "The popup is pinned")
        XCTAssertEqual(selectionBanner?.message, "Unpin it to translate a new selection.")
        XCTAssertEqual(selectionBanner?.canRetry, false)
        XCTAssertTrue(controller.isVisible)
        XCTAssertTrue(controller.isPinned)
        XCTAssertEqual(controller.panelFrame, frame)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(copyCount, 0, "nothing is copied from the other app")
        XCTAssertEqual(controller.viewModelForTesting?.state, .idle)
        XCTAssertEqual(controller.viewModelForTesting?.inputText, "draft")
    }

    func testPinnedOutputOnlyPopupRefusesTranslateSelectionToo() async throws {
        provider.scriptedEvents = [.textDelta("xin chào"), .stop(reason: .complete)]
        controller.quickTranslate(presetID: preset.id)
        try await waitUntil({ self.controller.viewModelForTesting?.state == .done(result: "xin chào") }, "first translation done")
        controller.togglePin()

        controller.quickTranslate(presetID: preset.id)

        XCTAssertEqual(selectionBanner?.title, "The popup is pinned")
        XCTAssertTrue(controller.isVisible)
        XCTAssertTrue(controller.isPinned)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(copyCount, 1, "only the first press copied")
        XCTAssertEqual(controller.viewModelForTesting?.state, .done(result: "xin chào"))
    }

    func testTranslateSelectionStillRunsOverAnUnpinnedPopup() async throws {
        controller.show()

        controller.quickTranslate(presetID: preset.id)

        try await waitUntil({ self.copyCount == 1 }, "the selection is copied")
        XCTAssertNil(selectionBanner)
    }

    func testPinnedTranslateSelectionDuringAReplaceRunKeepsItsCapsule() async throws {
        _ = showPinnedPopup()
        hud.showTranslating(presetName: "EN") {}

        controller.quickTranslate(presetID: preset.id)

        XCTAssertTrue(hud.isRunning, "the banner would take the capsule's place")
        XCTAssertTrue(controller.isVisible)
        XCTAssertTrue(controller.isPinned)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(copyCount, 0)
    }

    func testPinnedReplaceKeepsThePopup() async throws {
        provider.scriptedEvents = [.textDelta("xin chào"), .stop(reason: .complete)]
        let frame = showPinnedPopup()

        controller.quickReplace(presetID: preset.id)

        XCTAssertTrue(controller.isVisible, "Replace does not hide a pinned popup")
        try await waitUntil({ self.pasted == ["xin chào"] }, "the translation is pasted")
        XCTAssertEqual(replaceCopies, 1)
        XCTAssertTrue(controller.isVisible)
        XCTAssertTrue(controller.isPinned)
        XCTAssertEqual(controller.panelFrame, frame)
        XCTAssertEqual(controller.viewModelForTesting?.state, .idle)
        XCTAssertEqual(controller.viewModelForTesting?.inputText, "draft")
    }

    /// While the pinned popup holds the keyboard, the ⌘C meant for the other
    /// app would land in it.
    func testPinnedReplaceTakesTheKeyboardFromThePopup() async throws {
        provider.scriptedEvents = [.textDelta("xin chào"), .stop(reason: .complete)]
        _ = showPinnedPopup()
        try XCTSkipUnless(controller.isPanelKey, "the test host did not make the popup key")

        controller.quickReplace(presetID: preset.id)

        XCTAssertFalse(controller.isPanelKey)
        XCTAssertTrue(controller.isVisible)
        XCTAssertTrue(controller.isPinned)
        try await waitUntil({ self.pasted == ["xin chào"] }, "the run finishes")
    }

    func testReplaceStillHidesAnUnpinnedPopup() async throws {
        provider.scriptedEvents = [.textDelta("xin chào"), .stop(reason: .complete)]
        controller.show()

        controller.quickReplace(presetID: preset.id)

        XCTAssertFalse(controller.isVisible)
        try await waitUntil({ self.pasted == ["xin chào"] }, "the run finishes")
    }

    func testPinnedReplaceFailureUsesTheBanner() {
        let frame = showPinnedPopup()

        controller.reportReplaceFailure(LLMError.server(status: 503, body: ""), presetID: preset.id)

        XCTAssertTrue(hud.isShowing, "the pinned translation is not replaced by the error")
        XCTAssertTrue(hold.isHeld)
        XCTAssertTrue(controller.isPinned)
        XCTAssertEqual(controller.panelFrame, frame)
        XCTAssertEqual(controller.viewModelForTesting?.state, .idle)
        XCTAssertEqual(controller.viewModelForTesting?.inputText, "draft")
    }

    func testPinnedPermissionCardKeepsThePinAndTopLeft() {
        let frame = showPinnedPopup()

        controller.reportReplaceFailure(SelectionCapture.Failure.accessibilityNotGranted, presetID: preset.id)

        XCTAssertEqual(controller.viewModelForTesting?.state, .accessibilityRequired(granted: false))
        XCTAssertTrue(controller.isVisible)
        XCTAssertTrue(controller.isPinned)
        XCTAssertEqual(controller.panelFrame.minX, frame.minX)
        XCTAssertEqual(controller.panelFrame.maxY, frame.maxY)
    }

    func testOpenPopupFromTheReplaceBannerShowsTheErrorInThePinnedPopup() throws {
        let frame = showPinnedPopup()
        controller.reportReplaceFailure(LLMError.server(status: 503, body: ""), presetID: preset.id)

        hud.model.onOpenPopup()

        guard case .error = try XCTUnwrap(controller.viewModelForTesting?.state) else {
            return XCTFail("the error shows in the popup: \(String(describing: controller.viewModelForTesting?.state))")
        }
        XCTAssertFalse(hud.isShowing)
        XCTAssertTrue(controller.isPinned)
        XCTAssertEqual(controller.panelFrame.minX, frame.minX)
        XCTAssertEqual(controller.panelFrame.maxY, frame.maxY)
    }

    func testPinnedStreamFailureStaysInThePopup() async throws {
        provider.scriptedEvents = [.textDelta("xin chào"), .stop(reason: .complete)]
        controller.quickTranslate(presetID: preset.id)
        try await waitUntil({ self.controller.viewModelForTesting?.state == .done(result: "xin chào") }, "first translation done")
        controller.togglePin()
        provider.scriptedEvents = []
        provider.scriptedError = LLMError.server(status: 503, body: "")

        controller.viewModelForTesting?.translate()

        try await waitUntil({
            if case .error(_, nil) = self.controller.viewModelForTesting?.state { return true }
            return false
        }, "the error card with Retry is in the popup")
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(controller.isVisible)
        XCTAssertTrue(controller.isPinned)
        XCTAssertEqual(controller.viewModelForTesting?.inputText, "hello")
        XCTAssertNil(selectionBanner)
    }

    // MARK: Translate Selection banner

    func testNothingSelectedShowsBannerWithoutPopup() async throws {
        copied = .failure(SelectionCapture.Failure.noSelection)
        controller.quickTranslate(presetID: preset.id)
        try await waitUntil({ self.selectionBanner != nil }, "banner shown")
        XCTAssertEqual(selectionBanner?.title, "Nothing selected")
        XCTAssertFalse(controller.isVisible)
    }

    func testPermissionCardGrowsThePopupToFit() async throws {
        copied = .failure(SelectionCapture.Failure.accessibilityNotGranted)
        controller.quickTranslate(presetID: preset.id)
        try await waitUntil({ self.controller.isVisible }, "the card uses the popup")
        try await waitUntil(
            { self.controller.panelFrame.height > PopupFrame.outputOnlyMinHeight + 1 },
            "the popup grows to show the whole card, not a scroll view"
        )
    }

    func testAResultThatFitsTheGrownPopupShowsFromItsFirstLine() async throws {
        copied = .success("""
            Nhờ anh xem giúp hai thay đổi này trước buổi họp chiều nay, nhất là phần sửa màn hình cài đặt và cách lưu lịch sử:
            https://github.com/example/app/pull/123
            https://github.com/example/site/pull/456
            """)
        // The padding wraps the last line, so the popup grows a line near the end of
        // the stream. Whether a scroll to the newest line is caught by that growth
        // depends on timing, so the run repeats.
        for padding in [44, 46, 48, 50, 44, 48] {
            let translation = """
                Could you look at these two changes before this afternoon's meeting, especially the settings screen fix and how history is saved:
                https://github.com/example/app/pull/123
                https://github.com/example/\(String(repeating: "x", count: padding))/pull/456
                """
            let characters = Array(translation)
            provider.scriptedEvents = stride(from: 0, to: characters.count, by: 8).map {
                .textDelta(String(characters[$0..<min($0 + 8, characters.count)]))
            } + [.stop(reason: .complete)]
            provider.eventDelay = 12_000_000
            controller.quickTranslate(presetID: preset.id)
            try await waitUntil({
                if case .done(let result, _) = self.controller.viewModelForTesting?.state { return result == translation }
                return false
            }, "the translation finished")
            let scrollView = try XCTUnwrap(translationScrollView(), "the Translation column's scroll view")
            let document = try XCTUnwrap(scrollView.documentView)
            try await waitUntil(timeout: 2, {
                document.frame.height <= scrollView.contentView.bounds.height + 1 && self.hiddenAboveTop(scrollView) < 0.5
            }, "the popup grows to fit the whole result, shown from its first line (padding \(padding))")
            // A scroll still running when the popup grew lands after this first look.
            try await Task.sleep(nanoseconds: 300_000_000)
            XCTAssertEqual(
                hiddenAboveTop(scrollView), 0, accuracy: 0.5,
                "the first line stays in view; nothing is scrolled past it (padding \(padding))"
            )
            controller.hide()
            try await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    func testATextTallerThanThePopupKeepsTheNewestLineInViewWhileItStreams() async throws {
        let translation = (1...60).map { "Line \($0) of a long reply that streams in." }.joined(separator: "\n")
        let characters = Array(translation)
        provider.scriptedEvents = stride(from: 0, to: characters.count, by: 40).map {
            .textDelta(String(characters[$0..<min($0 + 40, characters.count)]))
        }
        provider.eventDelay = 5_000_000
        provider.holdsOpen = true
        controller.quickTranslate(presetID: preset.id)
        try await waitUntil({
            if case .streaming(let text) = self.controller.viewModelForTesting?.state { return text == translation }
            return false
        }, "the whole text arrived and the stream is still open")

        try await waitUntil({
            guard let scrollView = self.translationScrollView(), let document = scrollView.documentView else { return false }
            let overflow = document.frame.height - scrollView.contentView.bounds.height
            return overflow > 100 && abs(self.hiddenAboveTop(scrollView) - overflow) < 2
        }, "the popup stops growing at its largest size and shows the newest line")
    }

    func testAMarkdownViewKeepsTheNewestLineInViewWhileItStreams() async throws {
        let lines = (1...60).map { "- Item \($0) of a long reply that streams in." }
        let translation = lines.joined(separator: "\n")
        provider.scriptedEvents = [.textDelta(lines[0] + "\n")]
        provider.holdsOpen = true
        controller.quickTranslate(presetID: preset.id)
        try await waitUntil({
            if case .streaming(let text) = self.controller.viewModelForTesting?.state { return !text.isEmpty }
            return false
        }, "the first line")
        controller.viewModelForTesting?.toggleMarkdownView()
        XCTAssertEqual(controller.viewModelForTesting?.isMarkdownViewOn, true)

        // Right after the first reading: the text is read again only up to
        // 100 ms after it arrived, once nothing else scrolls the column.
        provider.send(.textDelta(lines.dropFirst().joined(separator: "\n")))
        try await waitUntil({
            if case .streaming(let text) = self.controller.viewModelForTesting?.state { return text == translation }
            return false
        }, "the whole text arrived and the stream is still open")

        try await waitUntil({
            guard let scrollView = self.translationScrollView(), let document = scrollView.documentView else { return false }
            let overflow = document.frame.height - scrollView.contentView.bounds.height
            return overflow > 100 && abs(self.hiddenAboveTop(scrollView) - overflow) < 2
        }, "the formatted text shows its newest line, read after the last words came")
    }

    func testAnOutputOnlyMarkdownViewGrowsDownwardWhileItStreams() async throws {
        let headings = (1...6).map { "# Heading \($0)" }
        provider.scriptedEvents = [.textDelta(headings[0])]
        provider.holdsOpen = true
        controller.quickTranslate(presetID: preset.id)
        try await waitUntil({
            if case .streaming(let text) = self.controller.viewModelForTesting?.state { return !text.isEmpty }
            return false
        }, "the first heading")
        controller.viewModelForTesting?.toggleMarkdownView()
        try await Task.sleep(nanoseconds: 300_000_000)
        let first = controller.panelFrame

        provider.send(.textDelta("\n" + headings.dropFirst().joined(separator: "\n")))
        try await waitUntil({ self.controller.panelFrame.height > first.height + 100 }, "the popup grows with the formatted headings")
        XCTAssertEqual(controller.panelFrame.maxY, first.maxY, accuracy: 1, "it grows downward: the top stays")

        provider.finish()
        try await waitUntil({
            if case .done = self.controller.viewModelForTesting?.state { return true }
            return false
        }, "the translation finished")
        try await Task.sleep(nanoseconds: 300_000_000)
        let finished = controller.panelFrame
        controller.viewModelForTesting?.toggleMarkdownView()
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(controller.panelFrame, finished, "plain text again does not shrink it")
    }

    func testAnOutputOnlyMarkdownViewGrowsAndNeverShrinks() async throws {
        let translation = (1...6).map { "# Heading \($0)" }.joined(separator: "\n")
        provider.scriptedEvents = [.textDelta(translation), .stop(reason: .complete)]
        controller.quickTranslate(presetID: preset.id)
        try await waitUntil({
            if case .done(let result, _) = self.controller.viewModelForTesting?.state { return result == translation }
            return false
        }, "the translation finished")
        try await Task.sleep(nanoseconds: 300_000_000)
        let plain = controller.panelFrame

        controller.viewModelForTesting?.toggleMarkdownView()
        try await waitUntil({ self.controller.panelFrame.height > plain.height + 50 }, "the popup grows to show the larger headings")
        try await Task.sleep(nanoseconds: 300_000_000)
        let formatted = controller.panelFrame
        XCTAssertEqual(formatted.maxY, plain.maxY, accuracy: 1, "it grows downward: the top stays")

        controller.viewModelForTesting?.toggleMarkdownView()
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(controller.panelFrame, formatted, "plain text again does not shrink it")
    }

    /// The scroll view that holds the Translation column in the popup on screen.
    private func translationScrollView() -> NSScrollView? {
        guard let content = NSApp.windows.first(where: { $0.isVisible && $0.frame == controller.panelFrame })?.contentView
        else { return nil }
        func scrollViews(in view: NSView) -> [NSScrollView] {
            let own = (view as? NSScrollView).map { [$0] } ?? []
            return own + view.subviews.flatMap(scrollViews)
        }
        return scrollViews(in: content).first { !($0.documentView is NSTextView) && !$0.isHiddenOrHasHiddenAncestor }
    }

    /// How much of the document sits above the visible part of the scroll view.
    private func hiddenAboveTop(_ scrollView: NSScrollView) -> CGFloat {
        guard let document = scrollView.documentView else { return 0 }
        let visible = scrollView.documentVisibleRect
        return document.isFlipped ? visible.minY - document.bounds.minY : document.bounds.maxY - visible.maxY
    }

    func testStreamErrorBeforeTextHidesPopupAndShowsBanner() async throws {
        provider.scriptedError = LLMError.server(status: 503, body: "")
        controller.quickTranslate(presetID: preset.id)
        try await waitUntil({ self.selectionBanner != nil }, "banner shown")
        XCTAssertEqual(selectionBanner?.title, "mock is having trouble")
        XCTAssertFalse(controller.isVisible)
    }

    func testSelectionRetryReusesCopiedText() async throws {
        provider.scriptedError = LLMError.offline
        controller.quickTranslate(presetID: preset.id)
        try await waitUntil({ self.selectionBanner != nil }, "banner shown")
        provider.capturedMessages = []
        provider.scriptedError = nil
        provider.scriptedEvents = [.textDelta("xin chào"), .stop(reason: .complete)]

        hud.model.onRetry()

        try await waitUntil({ !self.provider.capturedMessages.isEmpty }, "retry translated again")
        XCTAssertEqual(copyCount, 1, "retry must not copy again: the user is elsewhere by now")
        XCTAssertTrue(provider.capturedMessages.contains { "\($0)".contains("hello") }, "\(provider.capturedMessages)")
        XCTAssertTrue(controller.isVisible)
        try await waitUntil({ self.pasteboard.string(forType: .string) == "xin chào" }, "auto-copy reaches the test's own pasteboard")
    }

    func testTranslateSelectionReleasesReplaceBannerHold() {
        showFailureBanner()
        controller.quickTranslate(presetID: preset.id)
        XCTAssertFalse(hold.isHeld)
        XCTAssertFalse(hud.isShowing)
    }

    func testSelectionFailureDuringAReplaceRunKeepsItsCapsule() async throws {
        hud.showTranslating(presetName: "EN") {}
        copied = .failure(SelectionCapture.Failure.noSelection)
        controller.quickTranslate(presetID: preset.id)
        try await waitUntil({ self.controller.isVisible }, "the failure goes to the popup")
        XCTAssertEqual(hud.model.phase, .translating(presetName: "EN"))
        XCTAssertTrue(hud.isShowing)
    }
}

// MARK: - Translate Area

/// Stands in for the overlay and for Vision: the tests run inside the app, and
/// the real capture needs Screen Recording and a person dragging.
@MainActor
private final class AreaFakes {
    let image: CGImage = AreaFakes.makeImage()
    var capture: Result<CGImage?, Error>
    var captures = 0
    /// Whether the popup was on screen at each capture.
    var popupVisibleAtCapture: [Bool] = []
    var holdsCapture = false
    var pendingCapture: CheckedContinuation<CGImage?, Error>?
    var text: Result<String, Error> = .success("Unable to connect to the server.")
    var reads = 0
    var holdsRead = false
    var pendingRead: CheckedContinuation<String, Error>?

    init() { capture = .success(image) }

    func captureArea(popupVisible: Bool) async throws -> CGImage? {
        captures += 1
        popupVisibleAtCapture.append(popupVisible)
        if holdsCapture { return try await withCheckedThrowingContinuation { pendingCapture = $0 } }
        return try capture.get()
    }

    func recognize(_ image: CGImage) async throws -> String {
        reads += 1
        if holdsRead { return try await withCheckedThrowingContinuation { pendingRead = $0 } }
        return try text.get()
    }

    /// 40×20, red on the left and blue on the right.
    static func makeImage() -> CGImage {
        let context = CGContext(
            data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 20, y: 0, width: 20, height: 20))
        return context.makeImage()!
    }
}

extension PopupWindowControllerTests {
    /// A controller whose preset goes to an OpenAI-compatible endpoint, so the
    /// image route can size the image the way a real provider would; the
    /// translation itself still comes from the mock provider.
    @discardableResult
    private func useTranslateArea(readsImages: Bool, history: HistoryStore? = nil) throws -> Preset {
        let instanceID = "area-test-\(UUID().uuidString)"
        try ProviderRegistry.shared.registerCompatInstance(OpenAICompatInstance(
            // Not on this Mac: the Secret check skips local endpoints.
            instanceId: instanceID, displayName: "Area Test", baseURL: URL(string: "https://area-test.invalid/v1")!
        ))
        addTeardownBlock { @MainActor in ProviderRegistry.shared.unregisterCompatInstance(instanceID) }
        let store = PresetStore(fileURL: tempDir.appendingPathComponent("area-presets.json"))
        let preset = Preset(
            name: "Area", providerID: "openai-compatible:\(instanceID)", modelID: "m1",
            systemPrompt: "Translate.", supportsVision: readsImages
        )
        try store.add(preset)
        areaStore = store
        let provider = provider!
        let fakes = AreaFakes()
        area = fakes
        controller = PopupWindowController(
            presetStore: store,
            historyStore: history,
            escapeHold: hold,
            copySelection: { [unowned self] in
                copyCount += 1
                return try copied.get()
            },
            selection: makeSelection(),
            translationService: TranslationService(provider: { _ in provider }, apiKey: { _ in "" }),
            pasteboard: PasteboardHelper(pasteboard: pasteboard),
            defaults: defaults,
            captureArea: { [unowned self] in try await fakes.captureArea(popupVisible: self.controller.isVisible) },
            recognizeText: { try await fakes.recognize($0) }
        )
        provider.scriptedEvents = [.textDelta("Không thể kết nối"), .stop(reason: .complete)]
        return preset
    }

    private var sentText: String { provider.capturedMessages.map { "\($0)" }.joined(separator: "\n") }

    func testAreaOnAPresetThatCannotReadImagesSendsOnlyTheTextItRead() async throws {
        let preset = try useTranslateArea(readsImages: false)
        area.holdsRead = true

        controller.translateArea(presetID: preset.id)

        try await waitUntil({ self.area.reads == 1 }, "the text is read")
        XCTAssertEqual(controller.viewModelForTesting?.state, .readingText)
        XCTAssertTrue(controller.isVisible)
        XCTAssertEqual(controller.viewModelForTesting?.isOutputOnly, true)
        area.pendingRead?.resume(returning: "Unable to connect to the server.")
        try await waitUntil({ self.controller.viewModelForTesting?.state == .done(result: "Không thể kết nối") }, "translated")
        XCTAssertNil(provider.capturedImage, "no image leaves the Mac")
        XCTAssertTrue(sentText.contains("Unable to connect to the server."), sentText)
    }

    func testAreaOnAPresetThatReadsImagesSendsTheImage() async throws {
        let preset = try useTranslateArea(readsImages: true)

        controller.translateArea(presetID: preset.id)

        try await waitUntil({ self.controller.viewModelForTesting?.state == .done(result: "Không thể kết nối") }, "translated")
        XCTAssertNotNil(provider.capturedImage)
        XCTAssertEqual(area.reads, 0, "the model reads the image itself")
        XCTAssertTrue(controller.isVisible)
        XCTAssertEqual(controller.viewModelForTesting?.isOutputOnly, true)
    }

    func testAreaWithNoTextShowsABannerAndSendsNothing() async throws {
        let preset = try useTranslateArea(readsImages: false)
        area.text = .success("  \n")

        controller.translateArea(presetID: preset.id)

        try await waitUntil({ self.selectionBanner != nil }, "banner shown")
        XCTAssertEqual(selectionBanner, SelectionBanner(
            title: "No text found", message: "Select an area with text in it.", canRetry: false
        ))
        XCTAssertFalse(controller.isVisible)
        XCTAssertTrue(provider.capturedMessages.isEmpty)
    }

    func testCancelledAreaDoesNothing() async throws {
        let preset = try useTranslateArea(readsImages: false)
        area.capture = .success(nil)

        controller.translateArea(presetID: preset.id)

        try await waitUntil({ self.area.captures == 1 }, "the overlay ran")
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(area.reads, 0)
        XCTAssertNil(selectionBanner)
        XCTAssertFalse(controller.isVisible)
        XCTAssertTrue(provider.capturedMessages.isEmpty)
    }

    func testPinnedPopupRefusesTranslateArea() async throws {
        let preset = try useTranslateArea(readsImages: false)
        let frame = showPinnedPopup()

        controller.translateArea(presetID: preset.id)

        XCTAssertEqual(selectionBanner, SelectionBanner(
            title: "The popup is pinned", message: "Unpin it to translate an area.", canRetry: false
        ))
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(area.captures, 0, "the overlay does not open")
        XCTAssertTrue(controller.isPinned)
        XCTAssertEqual(controller.panelFrame, frame)
        XCTAssertEqual(controller.viewModelForTesting?.inputText, "draft")
    }

    func testTranslateAreaDuringAReplaceRunOnlyBeeps() async throws {
        let preset = try useTranslateArea(readsImages: false)
        hud.showTranslating(presetName: "EN") {}

        controller.translateArea(presetID: preset.id)

        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(area.captures, 0)
        XCTAssertTrue(hud.isRunning)
    }

    func testASecondPressWhileSelectingOrReadingOnlyBeeps() async throws {
        let preset = try useTranslateArea(readsImages: false)
        area.holdsCapture = true
        controller.translateArea(presetID: preset.id)
        try await waitUntil({ self.area.captures == 1 }, "the overlay is up")

        controller.translateArea(presetID: preset.id)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(area.captures, 1, "selecting")

        area.holdsRead = true
        area.pendingCapture?.resume(returning: area.image)
        try await waitUntil({ self.area.reads == 1 }, "reading")
        controller.translateArea(presetID: preset.id)
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(area.captures, 1, "reading")
        area.pendingRead?.resume(returning: "Hello")
    }

    func testAPressAfterStoppingAReadStartsANewOneAndDropsTheOldText() async throws {
        let preset = try useTranslateArea(readsImages: false)
        area.holdsRead = true
        controller.translateArea(presetID: preset.id)
        try await waitUntil({ self.area.reads == 1 }, "reading")
        let firstRead = area.pendingRead
        controller.viewModelForTesting?.stop()

        controller.translateArea(presetID: preset.id)

        try await waitUntil({ self.area.reads == 2 }, "the second press captures and reads again")
        firstRead?.resume(returning: "Old text")
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(controller.viewModelForTesting?.state, .readingText, "the first read is not the second's")
        XCTAssertTrue(provider.capturedMessages.isEmpty)
        area.pendingRead?.resume(returning: "New text")
        try await waitUntil({ self.controller.viewModelForTesting?.state == .done(result: "Không thể kết nối") }, "translated")
        XCTAssertTrue(sentText.contains("New text"))
        XCTAssertFalse(sentText.contains("Old text"))
    }

    func testChoosingAnotherPresetWhileReadingTranslatesWithIt() async throws {
        let preset = try useTranslateArea(readsImages: false)
        let formal = Preset(
            name: "Formal", providerID: preset.providerID, modelID: "m2",
            systemPrompt: "Translate formally.", supportsVision: false
        )
        try areaStore.add(formal)
        area.holdsRead = true
        controller.translateArea(presetID: preset.id)
        try await waitUntil({ self.controller.viewModelForTesting?.state == .readingText }, "reading")

        controller.openForPreset(id: formal.id)

        XCTAssertTrue(controller.isVisible, "the popup keeps reading")
        XCTAssertEqual(controller.viewModelForTesting?.state, .readingText)
        area.pendingRead?.resume(returning: "Unable to connect to the server.")
        try await waitUntil({ self.controller.viewModelForTesting?.state == .done(result: "Không thể kết nối") }, "translated")
        XCTAssertTrue(sentText.contains("Translate formally."), "sent with the preset chosen while reading")
        XCTAssertEqual(controller.viewModelForTesting?.selectedPresetID, formal.id)
    }

    /// While the overlay is up TransFlex is the active app, so ⌘C would copy
    /// from the overlay instead of the app the user selected in.
    func testSelectionShortcutsOnlyBeepWhileSelectingAnArea() async throws {
        let preset = try useTranslateArea(readsImages: false)
        area.holdsCapture = true
        controller.translateArea(presetID: preset.id)
        try await waitUntil({ self.area.captures == 1 }, "the overlay is up")

        controller.quickTranslate(presetID: preset.id)
        controller.quickReplace(presetID: preset.id)

        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(copyCount, 0, "Translate Selection copies nothing")
        XCTAssertEqual(replaceCopies, 0, "Replace Selection copies nothing")
        area.pendingCapture?.resume(returning: nil)
    }

    /// The popup would take the keyboard from the overlay, and Esc with it.
    func testPopupShortcutsOnlyBeepWhileSelectingAnArea() async throws {
        let preset = try useTranslateArea(readsImages: false)
        area.holdsCapture = true
        controller.translateArea(presetID: preset.id)
        try await waitUntil({ self.area.captures == 1 }, "the overlay is up")

        controller.toggle()
        XCTAssertFalse(controller.isVisible, "Open Popup")
        controller.openForPreset(id: preset.id)
        XCTAssertFalse(controller.isVisible, "a preset's Choose shortcut")

        area.pendingCapture?.resume(returning: nil)
    }

    func testOpenPopupHidesBeforeTheCapture() async throws {
        let preset = try useTranslateArea(readsImages: false)
        controller.show()

        controller.translateArea(presetID: preset.id)

        try await waitUntil({ self.area.captures == 1 }, "captured")
        XCTAssertEqual(area.popupVisibleAtCapture, [false])
    }

    func testWithoutScreenRecordingThePopupShowsThePermissionCard() async throws {
        let preset = try useTranslateArea(readsImages: true)
        area.capture = .failure(AreaCapture.Failure.screenRecordingNotGranted)

        controller.translateArea(presetID: preset.id)

        try await waitUntil({ self.controller.viewModelForTesting?.state == .screenRecordingRequired }, "the card shows")
        XCTAssertTrue(controller.isVisible)
        XCTAssertEqual(controller.viewModelForTesting?.isOutputOnly, true)
        XCTAssertNil(selectionBanner)
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(area.reads, 0)
        XCTAssertTrue(provider.capturedMessages.isEmpty)
        XCTAssertNil(provider.capturedImage)
    }

    func testShowTextShowsWhatWasReadOrTheArea() async throws {
        let preset = try useTranslateArea(readsImages: false)
        controller.translateArea(presetID: preset.id)
        try await waitUntil({ self.controller.viewModelForTesting?.state == .done(result: "Không thể kết nối") }, "translated")
        controller.viewModelForTesting?.showInput()
        XCTAssertEqual(controller.viewModelForTesting?.inputText, "Unable to connect to the server.")
        XCTAssertEqual(controller.viewModelForTesting?.isOutputOnly, false, "the text read is editable")
        controller.hide()

        let imagePreset = try useTranslateArea(readsImages: true)
        controller.translateArea(presetID: imagePreset.id)
        try await waitUntil({ self.controller.viewModelForTesting?.state == .done(result: "Không thể kết nối") }, "translated")
        controller.viewModelForTesting?.showInput()
        XCTAssertNotNil(controller.viewModelForTesting?.attachedImage)
    }

    func testSecretInTheTextReadOpensTheCardAndSendsNothing() async throws {
        let preset = try useTranslateArea(readsImages: false)
        area.text = .success("deploy with \(SecretScannerTests.githubToken) today")

        controller.translateArea(presetID: preset.id)

        try await waitUntil({ self.isSecretCard(self.controller.viewModelForTesting?.state) }, "the card shows")
        XCTAssertTrue(controller.isVisible)
        XCTAssertTrue(provider.capturedMessages.isEmpty)
    }

    func testHistoryKeepsTheTextReadOrMarksTheImage() async throws {
        let history = try HistoryStore(inMemory: true)
        let preset = try useTranslateArea(readsImages: false, history: history)
        controller.translateArea(presetID: preset.id)
        try await waitUntil({ (try? history.allEntries().count) == 1 }, "saved")
        let read = try XCTUnwrap(history.allEntries().first)
        XCTAssertEqual(read.inputText, "Unable to connect to the server.")
        XCTAssertFalse(read.hadImage)
        controller.hide()

        let imagePreset = try useTranslateArea(readsImages: true, history: history)
        controller.translateArea(presetID: imagePreset.id)
        try await waitUntil({ (try? history.allEntries().count) == 2 }, "saved")
        XCTAssertEqual(try history.allEntries().filter(\.hadImage).count, 1)
    }

    func testReadingThatEndsAfterThePopupHidSendsNothing() async throws {
        let preset = try useTranslateArea(readsImages: false)
        area.holdsRead = true
        controller.translateArea(presetID: preset.id)
        try await waitUntil({ self.area.reads == 1 }, "reading")

        controller.hide()
        area.pendingRead?.resume(returning: "Hello")

        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(controller.isVisible)
        XCTAssertTrue(provider.capturedMessages.isEmpty)
    }

    func testStopWhileReadingClosesThePopupAndSendsNothing() async throws {
        let preset = try useTranslateArea(readsImages: false)
        area.holdsRead = true
        controller.translateArea(presetID: preset.id)
        try await waitUntil({ self.controller.viewModelForTesting?.state == .readingText }, "reading")

        controller.viewModelForTesting?.stop()
        XCTAssertFalse(controller.isVisible)
        area.pendingRead?.resume(returning: "Hello")

        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(provider.capturedMessages.isEmpty)
    }

    func testCaptureFailureOffersRetry() async throws {
        let preset = try useTranslateArea(readsImages: false)
        area.capture = .failure(NSError(
            domain: "SCStreamErrorDomain", code: -3801,
            userInfo: [NSLocalizedDescriptionKey: "The display could not be captured."]
        ))

        controller.translateArea(presetID: preset.id)

        try await waitUntil({ self.selectionBanner != nil }, "banner shown")
        XCTAssertEqual(selectionBanner?.title, "Couldn't capture the screen")
        XCTAssertEqual(selectionBanner?.canRetry, true)
        area.capture = .success(nil)
        hud.model.onRetry()
        try await waitUntil({ self.area.captures == 2 }, "Retry runs Translate area again")
    }

    func testCaptureFailureGivesAReadableReason() async throws {
        let preset = try useTranslateArea(readsImages: false)
        area.capture = .failure(AreaCapture.Failure.noDisplays)

        controller.translateArea(presetID: preset.id)

        try await waitUntil({ self.selectionBanner != nil }, "banner shown")
        let message = try XCTUnwrap(selectionBanner?.message)
        XCTAssertFalse(message.isEmpty)
        XCTAssertFalse(message.contains("AreaCapture"), "not Swift's own description of the error: \(message)")
    }

    func testReadingFailureShowsABannerWithoutRetry() async throws {
        let preset = try useTranslateArea(readsImages: false)
        area.text = .failure(NSError(
            domain: "VNErrorDomain", code: 9, userInfo: [NSLocalizedDescriptionKey: "The request failed."]
        ))

        controller.translateArea(presetID: preset.id)

        try await waitUntil({ self.selectionBanner != nil }, "banner shown")
        XCTAssertEqual(selectionBanner?.title, "Couldn't read the text")
        XCTAssertEqual(selectionBanner?.canRetry, false)
        XCTAssertFalse(controller.isVisible)
        XCTAssertTrue(provider.capturedMessages.isEmpty)
    }

    func testRetryAfterAProviderFailureSendsTheSameImage() async throws {
        let preset = try useTranslateArea(readsImages: true)
        provider.scriptedEvents = []
        provider.scriptedError = LLMError.offline
        controller.translateArea(presetID: preset.id)
        try await waitUntil({ self.selectionBanner != nil }, "banner shown")
        let sent = try XCTUnwrap(provider.capturedImage)
        provider.capturedImage = nil
        provider.scriptedError = nil
        provider.scriptedEvents = [.textDelta("Không thể kết nối"), .stop(reason: .complete)]

        hud.model.onRetry()

        try await waitUntil({ self.provider.capturedImage != nil }, "sent again")
        XCTAssertEqual(provider.capturedImage, sent)
        XCTAssertEqual(area.captures, 1, "the screen is not captured again")
    }

    /// The fake area is 40×20 px, red on the left and blue on the right.
    func testTheImageSentIsTheDraggedAreaItself() async throws {
        let preset = try useTranslateArea(readsImages: true)

        controller.translateArea(presetID: preset.id)

        try await waitUntil({ self.provider.capturedImage != nil }, "sent")
        let sent = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(provider.capturedImage)))
        XCTAssertEqual(sent.pixelsWide, 40)
        XCTAssertEqual(sent.pixelsHigh, 20)
        let left = try XCTUnwrap(sent.colorAt(x: 5, y: 10)?.usingColorSpace(.deviceRGB))
        let right = try XCTUnwrap(sent.colorAt(x: 34, y: 10)?.usingColorSpace(.deviceRGB))
        XCTAssertGreaterThan(left.redComponent, 0.8)
        XCTAssertLessThan(left.blueComponent, 0.2)
        XCTAssertGreaterThan(right.blueComponent, 0.8)
        XCTAssertLessThan(right.redComponent, 0.2)
    }

    /// A banner left from an earlier shortcut must not end up in the capture.
    func testABannerOnScreenIsGoneBeforeTheCapture() async throws {
        let preset = try useTranslateArea(readsImages: false)
        hud.showSelectionFailed(SelectionBanner(
            title: "No text found", message: "Select an area with text in it.", canRetry: false
        )) {}
        XCTAssertTrue(hud.isShowing)
        area.holdsCapture = true

        controller.translateArea(presetID: preset.id)

        try await waitUntil({ self.area.captures == 1 }, "capturing")
        XCTAssertFalse(hud.isShowing)
        area.pendingCapture?.resume(returning: nil)
    }

    /// Esc on the overlay hands the shortcuts back: Open Popup opens again.
    func testOpenPopupWorksAgainOnceTheAreaIsCancelled() async throws {
        let preset = try useTranslateArea(readsImages: false)
        area.holdsCapture = true
        controller.translateArea(presetID: preset.id)
        try await waitUntil({ self.area.captures == 1 }, "the overlay is up")

        area.pendingCapture?.resume(returning: nil)
        try await Task.sleep(nanoseconds: 50_000_000)
        controller.toggle()

        XCTAssertTrue(controller.isVisible)
    }

    func testReadingFailureBannerSaysWhy() async throws {
        let preset = try useTranslateArea(readsImages: false)
        area.text = .failure(NSError(
            domain: "VNErrorDomain", code: 9, userInfo: [NSLocalizedDescriptionKey: "The request failed."]
        ))

        controller.translateArea(presetID: preset.id)

        try await waitUntil({ self.selectionBanner != nil }, "banner shown")
        XCTAssertEqual(selectionBanner, SelectionBanner(
            title: "Couldn't read the text", message: "The request failed.", canRetry: false
        ))
    }

    /// History offers Translate again for the text read on this Mac, and not
    /// for an area sent as an image, the same as a pasted image.
    func testHistoryOffersTranslateAgainOnlyForTheTextRead() async throws {
        let history = try HistoryStore(inMemory: true)
        let preset = try useTranslateArea(readsImages: false, history: history)
        controller.translateArea(presetID: preset.id)
        try await waitUntil({ (try? history.allEntries().count) == 1 }, "saved")
        controller.hide()
        let imagePreset = try useTranslateArea(readsImages: true, history: history)
        controller.translateArea(presetID: imagePreset.id)
        try await waitUntil({ (try? history.allEntries().count) == 2 }, "saved")

        let entries = try history.allEntries()
        let read = try XCTUnwrap(entries.first { !$0.hadImage })
        let image = try XCTUnwrap(entries.first { $0.hadImage })
        XCTAssertEqual(HistoryText.translateAgain(read, presetModelID: "m1"), .enabled)
        XCTAssertEqual(HistoryText.translateAgain(image, presetModelID: "m1"), .hidden)
    }

    /// Reading text on this Mac is Translate Area's alone: an image dropped,
    /// chosen or pasted into the Popup of a preset that cannot read images is
    /// still refused, and neither read nor sent.
    func testImagesAddedInThePopupOfAPresetThatCannotReadImagesAreRefusedNotRead() async throws {
        let preset = try useTranslateArea(readsImages: false)
        controller.openForPreset(id: preset.id)
        let vm = try XCTUnwrap(controller.viewModelForTesting)
        XCTAssertEqual(vm.selectedPresetID, preset.id)
        let image = NSImage(cgImage: area.image, size: NSSize(width: 40, height: 20))
        let refusal = "This preset can't read images. Turn on Reads images in Settings → Presets, or switch to a preset that has it on."

        vm.attachImage(image, source: .drag)
        XCTAssertEqual(vm.attachError, refusal, "drop")

        vm.attachError = nil
        vm.imageFilePicker = { ImageFilePicker.Picked(image: image, fileSizeBytes: 1_000, errorMessage: nil) }
        vm.chooseImageFile()
        try await waitUntil({ vm.attachError != nil }, "the chosen file is refused")
        XCTAssertEqual(vm.attachError, refusal, "choose file")

        vm.attachError = nil
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
        vm.pasteImageAndTranslate()
        XCTAssertEqual(vm.attachError, refusal, "paste")

        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertNil(vm.attachedImage)
        XCTAssertEqual(area.reads, 0, "no text is read from the image")
        XCTAssertNil(provider.capturedConfig, "nothing is sent")
    }
}
