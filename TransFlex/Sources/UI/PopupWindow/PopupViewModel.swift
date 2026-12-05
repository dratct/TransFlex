import AppKit
import Foundation
import OSLog

@MainActor
final class PopupViewModel: ObservableObject {
    private static let logger = Logger(subsystem: "io.aiaz.transflex", category: "PopupViewModel")

    @Published var state: PopupState = .idle {
        didSet {
            // Hide text ends with the result it was hiding the Original for.
            if !hasResultOnScreen { wantsOriginalHidden = false }
        }
    }
    @Published var inputText: String = "" {
        didSet {
            guard inputText != oldValue else { return }
            if !inputText.isEmpty { attachError = nil }
            approvedSecretText = nil
            sentAnywayDraft = nil
        }
    }
    @Published var selectedPresetID: UUID?
    @Published var costEstimate: String?
    @Published var showToast: Bool = false
    @Published var attachedImage: ImageInput?
    /// Why the last attach failed, shown under the Original column.
    @Published var attachError: String?
    @Published var showCostConfirmation: Bool = false
    /// Counter the view observes via `.onChange` to drive `@FocusState`. The
    /// value itself is meaningless — only the change matters, so a monotonic
    /// counter (rather than Bool) avoids the "already true → no event" trap
    /// when the view should re-focus on a subsequent reopen.
    @Published var inputFocusRequest: Int = 0
    /// Selection-translate mode: the popup shows only the result. Cleared by
    /// `reset()`, `showInput()` and `openPopup(keepingDraft:)`.
    @Published private(set) var isOutputOnly: Bool = false
    /// Pinned: the popup stays up when another app comes forward and keeps
    /// the place it was dragged to. The window controller ends the pin when
    /// the popup hides; nothing in the view model does.
    @Published private(set) var isPinned: Bool = false
    /// Hide text was chosen for the result now on screen.
    @Published private(set) var wantsOriginalHidden = false
    /// Markdown view was chosen during this open (CONTEXT.md › Markdown view).
    @Published private(set) var wantsMarkdownView = false
    /// Natural height of the output content and the height it is given,
    /// reported by the view so the controller can grow the panel to fit.
    @Published private(set) var outputContentHeight: CGFloat = 0
    @Published private(set) var outputVisibleHeight: CGFloat = 0

    private var pendingImageTranslation: ImageInput?
    /// What the user had typed before an image replaced it; removing the
    /// image brings it back.
    private var textBeforeImage: String?
    /// The Popup's Draft and result, set aside while a selection shortcut
    /// uses the panel; `openPopup(keepingDraft:)` hands it back.
    private var popupSession: PopupSession?

    private struct PopupSession {
        let text: String
        let image: ImageInput?
        let presetID: UUID?
        let state: PopupState
        let costEstimate: String?
        var sentAnywayDraft: String?
    }

    /// The text the user chose to Send anyway. It lasts until that text or
    /// the preset changes, or the popup hides.
    private var approvedSecretText: String?
    /// The text sent with Send anyway, for as long as it is the Draft: it
    /// is kept like any Draft, though the next send asks again.
    private var sentAnywayDraft: String?
    private let secretCheck: SecretCheck

    private let translationService: TranslationService
    private let presetStore: PresetStore
    private let pasteboard: PasteboardHelper
    private let keychain: KeychainStore
    private let defaults: UserDefaults
    weak var historyStore: HistoryStore? {
        didSet { historyRecorder.historyStore = historyStore }
    }
    var onDismissRequest: (() -> Void)?
    var onShowInput: (() -> Void)?
    private let historyRecorder = HistoryRecorder()

    private let isAccessibilityGranted: () -> Bool
    private let announcer: Announcing
    private let hasAPIKey: (Preset) -> Bool
    private let openAccessibilitySettingsAction: () -> Void
    private let openScreenRecordingSettingsAction: () -> Void
    private var accessibilityPoll: Task<Void, Never>?

    private var activeTask: Task<Void, Never>?
    private var translationStart: Date?
    private var translationSequence = 0

    init(
        translationService: TranslationService,
        presetStore: PresetStore,
        pasteboard: PasteboardHelper = PasteboardHelper(),
        keychain: KeychainStore = KeychainStore(),
        defaults: UserDefaults = .standard,
        isAccessibilityGranted: @escaping () -> Bool = AccessibilityPermission.isGranted,
        openAccessibilitySettings: @escaping () -> Void = AccessibilityPermission.openSettings,
        openScreenRecordingSettings: @escaping () -> Void = ScreenRecordingPermission.openSettings,
        hasAPIKey: @escaping (Preset) -> Bool = { _ in true },
        announcer: Announcing = VoiceOverAnnouncer(),
        secretCheck: SecretCheck? = nil
    ) {
        self.secretCheck = secretCheck ?? .live(defaults: defaults)
        self.announcer = announcer
        self.isAccessibilityGranted = isAccessibilityGranted
        self.hasAPIKey = hasAPIKey
        self.openAccessibilitySettingsAction = openAccessibilitySettings
        self.openScreenRecordingSettingsAction = openScreenRecordingSettings
        self.translationService = translationService
        self.presetStore = presetStore
        self.pasteboard = pasteboard
        self.keychain = keychain
        self.defaults = defaults
        self.selectedPresetID = presetStore.presets.first?.id
    }

    /// A stream failed before any text in output-only mode with an error that
    /// has a banner; the controller hides the popup and shows the banner.
    var onOutputOnlyFailure: ((Error) -> Void)?

    /// General setting "Copy result automatically"; off unless set.
    static let copyResultAutomaticallyKey = "copyResultAutomatically"

    var presets: [Preset] { presetStore.presets }
    var selectedPreset: Preset? {
        presets.first { $0.id == selectedPresetID }
    }

    func attachImage(_ image: NSImage, source: ImageSource) {
        handleAttach(image: image, source: source, fileSizeBytes: nil)
    }

    func attachImage(_ image: NSImage, source: ImageSource, fileSizeBytes: Int?) {
        handleAttach(image: image, source: source, fileSizeBytes: fileSizeBytes)
    }

    func removeAttachedImage() {
        attachedImage = nil
        if inputText.isEmpty, let typed = textBeforeImage { inputText = typed }
        textBeforeImage = nil
    }

    /// The open panel of ⌘⇧O; tests replace it.
    var imageFilePicker: @MainActor () async -> ImageFilePicker.Picked? = { await ImageFilePicker.choose() }

    /// Opens NSOpenPanel asynchronously and attaches the picked image. The
    /// file-size byte count returned by the picker feeds into the 20 MB
    /// guard before any encode work happens.
    func chooseImageFile() {
        showOriginalToAttach()
        Task { @MainActor in
            guard let picked = await imageFilePicker() else { return }
            if let errorMessage = picked.errorMessage {
                attachError = errorMessage
                return
            }
            guard let image = picked.image else { return }
            handleAttach(image: image, source: .file, fileSizeBytes: picked.fileSizeBytes)
        }
    }

    /// ⌘⇧V: attach the clipboard image and translate it at once.
    func pasteImageAndTranslate() {
        showOriginalToAttach()
        guard pasteImageFromClipboard() else { return }
        translate()
    }

    /// Reads the injected pasteboard, not the TextEditor's paste, so the
    /// shortcut works whatever holds focus. A Finder copy carries only the
    /// file URL, which is read as a fallback.
    @discardableResult
    func pasteImageFromClipboard() -> Bool {
        guard let image = pasteboard.readImage() ?? pasteboard.readFileURLImage() else {
            attachError = "Clipboard does not contain an image."
            return false
        }
        return handleAttach(image: image, source: .paste, fileSizeBytes: nil)
    }

    /// A failure leaves the text, the result and the state as they were and
    /// says why under the Original column.
    @discardableResult
    private func handleAttach(image: NSImage, source: ImageSource, fileSizeBytes: Int?) -> Bool {
        if let preset = selectedPreset, !preset.supportsVision {
            attachError = Self.visionOffMessage
            return false
        }
        switch ImageTranslationCoordinator.validateAndWrap(image, source: source, fileSizeBytes: fileSizeBytes) {
        case .ok(let input):
            attachError = nil
            attachedImage = input
            // Image-only mode: the preview hides the editor, so the typed
            // text is set aside rather than sent unseen.
            if !inputText.isEmpty { textBeforeImage = inputText }
            inputText = ""
            return true
        case .tooLarge(let reason):
            attachError = reason
        case .unsupportedFormat:
            attachError = "Unsupported image format."
        }
        return false
    }

    /// Shown when a file drop is refused before it is read.
    func reportAttachRejected(_ reason: String) {
        attachError = reason
    }

    /// Providers that cannot work without an API key. OpenAI-compatible
    /// endpoints (local servers) may run without one.
    static let keyedProviderIDs = ["openai", "anthropic", "gemini"]

    static let visionOffMessage =
        "This preset can't read images. Turn on Reads images in Settings → Presets, or switch to a preset that has it on."

    var canAttachImages: Bool { selectedPreset?.supportsVision ?? false }

    func translate() {
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasImage = attachedImage != nil
        guard !text.isEmpty || hasImage, let preset = selectedPreset else { return }
        attachError = nil
        guard hasAPIKey(preset) else {
            cancelStream()
            state = .missingKey(providerID: preset.providerID)
            return
        }
        if text != approvedSecretText, let match = secretCheck.match(in: text, providerID: preset.providerID) {
            cancelStream()
            state = .secretFound(match, providerID: preset.providerID)
            let provider = ProviderRegistry.shared.displayName(for: preset.providerID)
            announcer.announce("\(match.kind) found. Not sent to \(provider).")
            return
        }

        if let imageInput = attachedImage {
            let estimate = ImageTranslationCoordinator.preflightCost(
                imageInput: imageInput, model: preset.modelID
            )
            if let estimate, estimate > ImageTranslationCoordinator.costConfirmationThreshold {
                pendingImageTranslation = imageInput
                showCostConfirmation = true
                return
            }
        }

        executeTranslation(text: text, imageInput: attachedImage, preset: preset)
    }

    /// Secret check card: sends the text as it is. A later ⌘↩ on the same
    /// text does not ask again while the approval lasts.
    func sendAnyway() {
        guard case .secretFound = state else { return }
        approvedSecretText = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        sentAnywayDraft = approvedSecretText
        translate()
    }

    /// Every way of hiding the popup ends here. A Draft the Secret check
    /// would stop is not kept, wherever it waits: in the editor, behind an
    /// attached image, or set aside behind a selection shortcut's result.
    /// The Output-only popup's own text never becomes a Draft.
    func popupDidHide() {
        // A read that ends now finds nothing to continue.
        if state == .readingText { state = .idle }
        approvedSecretText = nil
        wantsOriginalHidden = false
        wantsMarkdownView = false
        if isStopped(textBeforeImage, presetID: selectedPresetID, sentAnyway: sentAnywayDraft) {
            textBeforeImage = nil
        }
        if let session = popupSession,
           isStopped(session.text, presetID: session.presetID, sentAnyway: session.sentAnywayDraft) {
            popupSession = PopupSession(
                text: "", image: session.image, presetID: session.presetID, state: .idle, costEstimate: nil
            )
        }
        if !isOutputOnly, isStopped(inputText, presetID: selectedPresetID, sentAnyway: sentAnywayDraft) {
            reset()
        }
    }

    private func isStopped(_ text: String?, presetID: UUID?, sentAnyway: String?) -> Bool {
        guard let text, let preset = presets.first(where: { $0.id == presetID }) else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed != sentAnyway && secretCheck.match(in: trimmed, providerID: preset.providerID) != nil
    }

    func confirmCostAndTranslate() {
        guard let imageInput = pendingImageTranslation,
              let preset = selectedPreset
        else { return }
        showCostConfirmation = false
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        executeTranslation(text: text, imageInput: imageInput, preset: preset)
        pendingImageTranslation = nil
    }

    func cancelCostConfirmation() {
        showCostConfirmation = false
        pendingImageTranslation = nil
    }

    private func executeTranslation(text: String, imageInput: ImageInput?, preset: Preset) {
        cancelStream()
        translationSequence &+= 1
        let sequence = translationSequence
        let startedAt = Date()
        translationStart = startedAt
        // Decided now: the approval ends if the popup hides mid-stream.
        let skipHistory = approvedSecretText != nil && text == approvedSecretText

        let task = Task { [weak self] in
            guard let self else { return }
            var accumulated = ""
            var inputTokens = 0
            var outputTokens = 0

            self.state = .streaming(accumulated: "")

            let input: TranslationInput
            do {
                if let imageInput {
                    input = try ImageTranslationCoordinator.buildInput(
                        imageInput: imageInput,
                        providerID: preset.providerID,
                        accompanyingText: text
                    )
                } else {
                    input = .text(text)
                }
            } catch {
                self.state = .error(message: ErrorMessageHelper.friendly(error), partial: nil)
                self.announcer.announce("Couldn’t translate. \(ErrorMessageHelper.friendly(error))")
                return
            }

            let stream = self.translationService.translate(input: input, preset: preset)

            do {
                for try await event in stream {
                    guard !Task.isCancelled, self.translationSequence == sequence else { return }
                    switch event {
                    case .textDelta(let chunk):
                        accumulated.append(chunk)
                        self.state = .streaming(accumulated: accumulated)
                    case .usage(let input, let output):
                        inputTokens = input
                        outputTokens = output
                    case .stop:
                        break
                    case .error(let llmError):
                        throw llmError
                    }
                }
                guard self.translationSequence == sequence else { return }
                if accumulated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    // Nothing to read, copy or keep in History: a failure to retry.
                    accumulated = ""
                    throw EmptyTranslation()
                }
                self.state = .done(result: accumulated)
                self.announcer.announce("Translation ready")
                self.updateCost(model: preset.modelID, input: inputTokens, output: outputTokens, hadImage: imageInput != nil)
                self.autoCopyIfEnabled(accumulated)
                if !skipHistory {
                    self.historyRecorder.record(
                        preset: preset, inputText: text, outputText: accumulated,
                        inputTokens: inputTokens, outputTokens: outputTokens,
                        hadImage: imageInput != nil, startTime: startedAt
                    )
                }
            } catch is CancellationError {
                guard self.translationSequence == sequence else { return }
                self.state = .idle
            } catch {
                guard self.translationSequence == sequence else { return }
                Self.logger.error("Stream error: \(error.localizedDescription.redactingSecrets(), privacy: .private)")
                let message = ErrorMessageHelper.friendly(
                    error, providerName: ProviderRegistry.shared.displayName(for: preset.providerID)
                )
                if accumulated.isEmpty, case LLMError.auth = error {
                    self.state = .keyRejected(providerID: preset.providerID)
                } else {
                    self.state = .error(message: message, partial: accumulated.isEmpty ? nil : accumulated)
                    self.announcer.announce("Couldn’t translate. \(message)")
                }
                if self.isOutputOnly, accumulated.isEmpty, case .banner = SelectionFailure.route(
                    for: error, providerName: ProviderRegistry.shared.displayName(for: preset.providerID)
                ) {
                    self.onOutputOnlyFailure?(error)
                }
            }
        }
        activeTask = task
    }

    /// Ask the view to move keyboard focus into the input editor. Safe to
    /// call repeatedly; each call bumps `inputFocusRequest` so SwiftUI fires
    /// `.onChange` even when the editor was already focused.
    func requestInputFocus() {
        inputFocusRequest &+= 1
    }

    /// Stop button and Esc while streaming. While Translate Area reads text
    /// there is nothing to keep, so Stop closes the popup; `switchPreset`
    /// never reaches it then.
    func stop() {
        if state == .readingText {
            onDismissRequest?()
            return
        }
        guard case .streaming(let received) = state, !received.isEmpty else { return cancelStream() }
        // Set before cancelling: the result never leaves the screen, so Hide text holds.
        state = .done(result: received, stopped: true)
        cancelStream()
        // Usage arrives with the last event, so a stopped run has no cost to show.
        costEstimate = nil
    }

    func cancelStream() {
        activeTask?.cancel()
        activeTask = nil
        translationSequence &+= 1
        if case .streaming = state {
            state = .idle
        }
    }

    /// User-initiated "start over" — clears input, drops any prior result, and
    /// re-focuses the editor. Distinct from `reset()` only in that it always
    /// requests focus (the auto-reset path runs before the popup is key, where
    /// requesting focus would no-op).
    func startNewTranslation() {
        showInput()
        reset()
        requestInputFocus()
    }

    func togglePin() {
        isPinned.toggle()
    }

    func unpin() {
        isPinned = false
    }

    /// Clears the popup back to a fresh idle session. Called when the popup is
    /// re-opened after enough idle time that the previous translation is no
    /// longer relevant. Cancels in-flight work so a stale stream cannot bleed
    /// results into the next session.
    func reset() {
        cancelStream()
        accessibilityPoll?.cancel()
        accessibilityPoll = nil
        inputText = ""
        attachedImage = nil
        attachError = nil
        textBeforeImage = nil
        pendingImageTranslation = nil
        showCostConfirmation = false
        showToast = false
        costEstimate = nil
        translationStart = nil
        isOutputOnly = false
        outputContentHeight = 0
        // outputVisibleHeight is kept: the scroll view reports it only when it
        // changes, so a zero would stick when the next open has the same frame.
        popupSession = nil
        approvedSecretText = nil
        sentAnywayDraft = nil
        state = .idle
    }

    /// The permission card and the Translation column are measured into the
    /// same two heights, one at a time. SwiftUI can deliver the first
    /// measurement of the view that just left after the one that replaced it,
    /// and neither measures again until its size changes, so a height counts
    /// only from the view now shown.
    func reportOutputHeight(content: CGFloat? = nil, visible: CGFloat? = nil, from source: OutputMeasureSource) {
        let shown: OutputMeasureSource
        switch state {
        case .accessibilityRequired, .screenRecordingRequired: shown = .permissionCard
        default: shown = .translationColumn
        }
        guard source == shown else { return }
        if let content { outputContentHeight = content }
        if let visible { outputVisibleHeight = visible }
    }

    /// Resets for a selection shortcut. The Popup's own session is set aside
    /// first; a second shortcut in a row keeps the one already set aside.
    private func resetForSelection() {
        let session: PopupSession?
        if isOutputOnly {
            session = popupSession
        } else {
            let kept: PopupState
            switch state {
            case .done, .error(_, .some): kept = state
            default: kept = .idle
            }
            session = PopupSession(
                text: inputText, image: attachedImage, presetID: selectedPresetID,
                state: kept, costEstimate: kept == .idle ? nil : costEstimate,
                sentAnywayDraft: sentAnywayDraft
            )
        }
        reset()
        popupSession = session
        // Each open starts with plain text; `reset()` alone keeps the choice, for New.
        wantsMarkdownView = false
    }

    /// Translates text captured from another app and shows only the result.
    func startQuickTranslation(text: String, presetID: UUID) {
        resetForSelection()
        selectedPresetID = presetID
        inputText = text
        isOutputOnly = true
        translate()
    }

    /// Translate Area on a preset that does not read images: the popup waits
    /// while the text in the area is read on this Mac.
    func presentReadingText(presetID: UUID) {
        resetForSelection()
        selectedPresetID = presetID
        isOutputOnly = true
        state = .readingText
    }

    /// Translate Area on a preset that reads images: the area goes to the
    /// model as an attached image, and only the result shows.
    func startQuickImageTranslation(image: NSImage, presetID: UUID) {
        resetForSelection()
        selectedPresetID = presetID
        // Set first: a refused image goes to `presentQuickError`, whose reset
        // must keep the Popup's session set aside above.
        isOutputOnly = true
        switch ImageTranslationCoordinator.validateAndWrap(image, source: .area, fileSizeBytes: nil) {
        case .ok(let input):
            attachedImage = input
            translate()
        case .tooLarge(let reason):
            presentQuickError(reason, presetID: presetID)
        case .unsupportedFormat:
            presentQuickError("Unsupported image format.", presetID: presetID)
        }
    }

    /// Translates a History entry again in the full popup, with the preset it
    /// was made with. Starts a fresh session, so the draft that was open is
    /// replaced the same way a reopen after the idle time replaces it.
    func translateAgain(text: String, presetID: UUID) {
        reset()
        selectedPresetID = presetID
        inputText = text
        translate()
    }

    /// Replace's Open Popup and selection failures with no banner: a rejected
    /// key gets its own card, anything else the error card.
    func presentQuickFailure(_ error: Error, presetID: UUID) {
        let providerName = presetStore.presets.first { $0.id == presetID }
            .map { ProviderRegistry.shared.displayName(for: $0.providerID) }
        presentQuickError(ErrorMessageHelper.friendly(error, providerName: providerName), presetID: presetID)
        if case LLMError.auth = error, let preset = selectedPreset {
            state = .keyRejected(providerID: preset.providerID)
        }
    }

    /// Which Settings tab ⌘, opens from this state.
    static func settingsTab(for state: PopupState) -> SettingsTab {
        switch state {
        case .missingKey, .keyRejected: return .providers
        default: return .general
        }
    }

    /// Called when the popup becomes key: a key saved meanwhile clears the
    /// missing-key card.
    func recheckProviderKey() {
        guard case .missingKey = state, let preset = selectedPreset, hasAPIKey(preset) else { return }
        // Idle needs the input editor, which output-only mode hides.
        showInput()
        state = .idle
    }

    /// Surfaces a selection-translate failure in the output-only popup.
    func presentQuickError(_ message: String, presetID: UUID) {
        resetForSelection()
        selectedPresetID = presetID
        isOutputOnly = true
        state = .error(message: message, partial: nil)
    }

    /// User asked to see the source text: back to the normal two-pane popup.
    /// Shows the permission card and watches for the grant, so the card can
    /// confirm without the user pressing anything. Keeps watching while the
    /// popup is hidden behind System Settings; gives up after `maxPolls`.
    func presentAccessibilityRequired(
        presetID: UUID,
        pollInterval: UInt64 = 1_000_000_000,
        maxPolls: Int = 300
    ) {
        resetForSelection()
        selectedPresetID = presetID
        isOutputOnly = true
        state = .accessibilityRequired(granted: false)
        accessibilityPoll = Task { [weak self] in
            for _ in 0..<maxPolls {
                try? await Task.sleep(nanoseconds: pollInterval)
                guard let self, !Task.isCancelled else { return }
                if self.isAccessibilityGranted() {
                    self.state = .accessibilityRequired(granted: true)
                    return
                }
            }
        }
    }

    /// Translate Area without the Screen Recording grant: nothing was captured.
    func presentScreenRecordingRequired(presetID: UUID) {
        resetForSelection()
        selectedPresetID = presetID
        isOutputOnly = true
        state = .screenRecordingRequired
    }

    /// The permission card's button opens the pane its card names.
    func openSystemSettings() {
        switch state {
        case .screenRecordingRequired: openScreenRecordingSettingsAction()
        default: openAccessibilitySettingsAction()
        }
    }

    private var hasResultOnScreen: Bool {
        switch state {
        case .streaming, .done, .error(_, partial: .some): return true
        default: return false
        }
    }

    /// The Popup draws only its Translation column. A way of looking at the
    /// Popup: the Draft, History and Copy are what they would be otherwise.
    var isOriginalHidden: Bool { wantsOriginalHidden && !isOutputOnly && hasResultOnScreen }

    /// The Translation shows as Markdown. Off while no words of a result
    /// are on screen; the choice waits there for the next result in this open.
    var isMarkdownViewOn: Bool { wantsMarkdownView && canToggleMarkdownView }

    /// Words of a result are on screen, not only the typing indicator.
    var canToggleMarkdownView: Bool {
        if case .streaming(let accumulated) = state { return !accumulated.isEmpty }
        return hasResultOnScreen
    }

    /// ⌘M and the header's Markdown button.
    func toggleMarkdownView() {
        guard canToggleMarkdownView else { return }
        wantsMarkdownView.toggle()
    }

    var canHideOriginal: Bool { !isOutputOnly && hasResultOnScreen && !wantsOriginalHidden }

    /// ⌘⇧V and ⌘⇧O: the image, and a message when there is none, show in
    /// the Original column.
    func showOriginalToAttach() {
        wantsOriginalHidden = false
    }

    func hideOriginal() {
        guard canHideOriginal else { return }
        wantsOriginalHidden = true
    }

    /// ⌘I: brings back the Original column, hidden by Hide text or absent in
    /// the Output-only popup.
    func showInput() {
        if isOriginalHidden {
            wantsOriginalHidden = false
            requestInputFocus()
            return
        }
        guard isOutputOnly else { return }
        isOutputOnly = false
        popupSession = nil
        // The card would cover the editor the user asked to see.
        if case .secretFound = state { state = .idle }
        onShowInput?()
    }

    /// Opening the Popup. After a selection shortcut the Popup gets back its
    /// own Draft and result when `keepingDraft`, otherwise it starts empty;
    /// it never shows what the shortcut produced. `keepingDraft` comes from
    /// Keep last translation, timed from the Popup's own last hide.
    func openPopup(keepingDraft: Bool) {
        // The popup may still be on screen: Welcome's last button, Translate again in History.
        wantsOriginalHidden = false
        wantsMarkdownView = false
        if isOutputOnly {
            let session = popupSession
            reset()
            if let session {
                selectedPresetID = session.presetID ?? selectedPresetID
                if keepingDraft {
                    inputText = session.text
                    attachedImage = session.image
                    state = session.state
                    costEstimate = session.costEstimate
                    sentAnywayDraft = session.sentAnywayDraft
                }
            }
        } else if !keepingDraft {
            reset()
        }
    }

    /// The shown result and its cost stay until ⌘↩ translates with the new
    /// preset; a stream in flight stops and keeps what arrived. Cards about
    /// the old preset (missing key, errors) go away.
    func switchPreset(_ id: UUID) {
        // The text being read goes to the preset chosen now.
        if state == .readingText {
            selectedPresetID = id
            return
        }
        stop()
        selectedPresetID = id
        attachError = nil
        approvedSecretText = nil
        // Text already on screen stays until ⌘↩ translates again.
        switch state {
        case .done, .error(_, partial: .some): return
        default: break
        }
        state = .idle
        costEstimate = nil
    }

    func dismissError() {
        if case let .error(_, partial?) = state {
            state = .done(result: partial)
        } else {
            // Idle needs the input editor, which output-only mode hides.
            showInput()
            state = .idle
        }
    }

    /// ⌘C while a translation is shown copies the whole result. Returns false
    /// otherwise, so the key goes on to the editor's own copy.
    @discardableResult
    func copyResultIfShown() -> Bool {
        guard case .done(let result, _) = state else { return false }
        copyToClipboard(result)
        return true
    }

    /// ⌘↩ while the Popup shows a result translates the source again. Returns
    /// false otherwise, so the key goes on to the state's own button.
    @discardableResult
    func translateAgainIfShown() -> Bool {
        guard case .done = state, !isOutputOnly else { return false }
        translate()
        return true
    }

    func copyToClipboard(_ text: String) {
        pasteboard.writeText(text)
        triggerToast(autoDismiss: true)
        announcer.announce("Copied")
    }

    /// Used only by the first-run wizard gate. Probes existence via
    /// `KeychainStore.exists(_:)` so macOS does not surface an authentication
    /// prompt just to decide whether the wizard should appear.
    func hasProviderKeyConfigured() -> Bool {
        if UserDefaults.standard.bool(forKey: "hasCompletedFirstRun") { return true }

        if Self.keyedProviderIDs.contains(where: { keychain.exists("provider.\($0).apiKey") }) {
            UserDefaults.standard.set(true, forKey: "hasCompletedFirstRun")
            return true
        }
        let compatIDs = ProviderRegistry.shared.allProviderIDs.filter { $0.hasPrefix("openai-compatible:") }
        for id in compatIDs {
            let instanceId = String(id.dropFirst("openai-compatible:".count))
            if keychain.exists("provider.openai-compatible.\(instanceId).apiKey") {
                UserDefaults.standard.set(true, forKey: "hasCompletedFirstRun")
                return true
            }
        }
        return false
    }

    private func autoCopyIfEnabled(_ text: String) {
        guard defaults.bool(forKey: Self.copyResultAutomaticallyKey) else { return }
        pasteboard.writeText(text)
        triggerToast()
    }

    private func triggerToast(autoDismiss: Bool = false) {
        showToast = true
        Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            showToast = false
            if autoDismiss {
                try? await Task.sleep(nanoseconds: 200_000_000)
                onDismissRequest?()
            }
        }
    }

    private func updateCost(model: String, input: Int, output: Int, hadImage: Bool) {
        guard input + output > 0 else {
            costEstimate = nil
            return
        }
        let cost = CostTable.estimate(model: model, input: input, output: output, hadImage: hadImage)
        costEstimate = CostFormat.tokens(input + output) + " · " + CostFormat.usd(cost)
    }

}

/// The stream ended without a word of translation.
struct EmptyTranslation: LocalizedError {
    var errorDescription: String? { "The provider returned an empty translation." }
}

/// The scroll view a height measurement comes from.
enum OutputMeasureSource {
    case translationColumn
    case permissionCard
}

enum PopupState: Equatable {
    case idle
    /// Translate Area is reading the text in the selected area on this Mac;
    /// nothing has been sent yet.
    case readingText
    case streaming(accumulated: String)
    /// `stopped`: the user pressed Stop; the text is what arrived before it.
    case done(result: String, stopped: Bool = false)
    case error(message: String, partial: String?)
    /// A selection shortcut needs the Accessibility grant; `granted` flips
    /// once the user enables it in System Settings.
    case accessibilityRequired(granted: Bool)
    /// Translate Area needs the Screen Recording grant. Not watched: macOS
    /// applies it only after the app quits and reopens.
    case screenRecordingRequired
    /// The preset's provider needs a key and none is saved; nothing was sent.
    case missingKey(providerID: String)
    /// The provider refused the saved key (HTTP 401/403); nothing was translated.
    case keyRejected(providerID: String)
    /// The Secret check found a known key format; nothing was sent.
    case secretFound(SecretMatch, providerID: String)
}
