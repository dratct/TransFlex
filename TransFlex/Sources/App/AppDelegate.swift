import AppKit
import Combine
import KeyboardShortcuts
import OSLog

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let logger = Logger(subsystem: "io.aiaz.transflex", category: "AppDelegate")
    /// Direct access path for code that can't reach AppDelegate via injection
    /// (e.g. NSPanel subclasses, bare AppKit helpers). SwiftUI may wrap
    /// `NSApp.delegate` so casting that is unreliable; this is the canonical
    /// way to reach the live AppDelegate instance from anywhere.
    static private(set) weak var shared: AppDelegate?
    private let launchStart = ProcessInfo.processInfo.systemUptime

    override init() {
        super.init()
        Self.shared = self
        // The popup header is icons named only in their tooltips, and macOS
        // waits 1.5 s before showing one. AppKit reads this once, when the
        // first tooltip is set up (the menu bar item's, at launch), so it is
        // registered here, before any window. A value the user set wins.
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 500])
    }

    private var statusBarController: StatusBarController?
    private(set) var popupWindowController: PopupWindowController?
    private var hotkeyManager: GlobalHotkeyManager?
    let presetStore = PresetStore()
    let providersStore = ProvidersStore()
    private(set) lazy var settingsWindowController = SettingsWindowController(presetStore: presetStore, updater: updater)
    private var historyStore: HistoryStore?
    private(set) var historyWindowController: HistoryWindowController?
    private var presetCancellable: AnyCancellable?
    private var registeredPresetIDs: Set<UUID> = []
    private(set) var updater: AppUpdater?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if let directory = ScreenshotMode.outputDirectory(from: CommandLine.arguments) {
            ScreenshotMode.run(to: directory)
            return
        }
        if let directory = ClipMode.outputDirectory(from: CommandLine.arguments) {
            ClipMode.run(to: directory)
            return
        }

        // Register persisted OpenAI-compat endpoints into the shared registry
        // before any popup/translation path can run. Without this, compat
        // presets fail with `unknownProvider` until Settings is opened once.
        providersStore.registerAllWithRegistry()

        do {
            try DefaultPresets.seedIfNeeded(into: presetStore)
        } catch {
            Self.logger.error("preset seed failed: \(error.localizedDescription, privacy: .private)")
        }

        let historyStore: HistoryStore
        do {
            historyStore = try HistoryStore()
        } catch {
            Self.logger.error("History init failed, using in-memory fallback: \(error.localizedDescription, privacy: .private)")
            do {
                historyStore = try HistoryStore(inMemory: true)
            } catch {
                fatalError("Cannot create migrated in-memory history database")
            }
        }
        self.historyStore = historyStore
        self.updater = AppUpdater.makeForMainBundle()

        let popup = PopupWindowController(
            presetStore: presetStore,
            historyStore: historyStore
        )
        let hotkey = GlobalHotkeyManager()
        hotkey.register(.openPopup) { [weak popup] in
            popup?.toggle()
        }

        // Observe preset changes to dynamically register/unregister hotkeys
        self.presetCancellable = presetStore.$presets
            .receive(on: RunLoop.main)
            .sink { [weak self, weak popup] presets in
                guard let self else { return }
                self.updatePresetHotkeys(presets, hotkey: hotkey, popup: popup)
            }

        self.popupWindowController = popup
        self.hotkeyManager = hotkey
        let history = HistoryWindowController(store: historyStore, presetStore: presetStore)
        self.historyWindowController = history
        self.statusBarController = StatusBarController(
            popupWindowController: popup,
            updater: updater
        )

        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "hasShownWelcome") {
            if defaults.bool(forKey: "hasCompletedFirstRun") {
                defaults.set(true, forKey: "hasShownWelcome")
            } else {
                WelcomeWindowController.shared.show(onFinish: { [weak self] in
                    self?.popupWindowController?.show()
                })
            }
        }

        // Vision's first request after an install or update loads its models,
        // which takes tens of seconds: take that wait now, not at the user's
        // first Translate Area. Nothing here touches the screen or its grant.
        if TextRecognizer.isNeeded(by: presetStore.presets, hasAreaShortcut: {
            KeyboardShortcuts.getShortcut(for: .presetQuickArea($0)) != nil
        }) {
            Task.detached(priority: .utility) { await TextRecognizer.warmUp() }
        }

        let elapsedMs = (ProcessInfo.processInfo.systemUptime - launchStart) * 1000
        Self.logger.info("Launch finished in \(elapsedMs, privacy: .public) ms")
    }

    private func updatePresetHotkeys(_ presets: [Preset], hotkey: GlobalHotkeyManager, popup: PopupWindowController?) {
        let newIDs = Set(presets.map { $0.id })
        
        let toRemove = registeredPresetIDs.subtracting(newIDs)
        for id in toRemove {
            for name in KeyboardShortcuts.Name.allPresetNames(id) {
                KeyboardShortcuts.setShortcut(nil, for: name)
            }
            hotkey.unregister(.preset(id))
            hotkey.unregister(.presetQuickPopup(id))
            hotkey.unregister(.presetQuickReplace(id))
            hotkey.unregister(.presetQuickArea(id))
        }

        let toAdd = newIDs.subtracting(registeredPresetIDs)
        let presetsToAdd = presets.filter { toAdd.contains($0.id) }
        for preset in presetsToAdd {
            let action = HotkeyAction.preset(preset.id)
            hotkey.register(action) { [weak popup] in
                popup?.openForPreset(id: preset.id)
            }
            hotkey.register(.presetQuickPopup(preset.id)) { [weak popup] in
                popup?.quickTranslate(presetID: preset.id)
            }
            hotkey.register(.presetQuickReplace(preset.id)) { [weak popup] in
                popup?.quickReplace(presetID: preset.id)
            }
            hotkey.register(.presetQuickArea(preset.id)) { [weak popup] in
                popup?.translateArea(presetID: preset.id)
            }
        }
        registeredPresetIDs = newIDs
    }

    func applicationWillTerminate(_ notification: Notification) {
        Self.logger.info("App terminating")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
