# Architecture

## Architecture

TransFlex is a native macOS menu-bar app. `AppDelegate` is the bootstrap point: it sets accessory activation, seeds presets, registers OpenAI-compatible providers, opens the welcome flow, and wires the status menu, popup, hotkeys, settings, and history.

The codebase is split by responsibility:

- `App`: application bootstrap, menu-bar controller, app-level commands.
- `Core`: clipboard, hotkeys, Keychain, onboarding helpers, security helpers, settings policy, selection and screen-area capture.
- `Providers`: provider registry, credential metadata, request builders, streaming adapters, SSE parser, cost table.
- `Translation`: prompt building, translation input/result types, service orchestration.
- `Presets`: user-facing translation profiles and persistence.
- `History`: GRDB-backed translation history and export.
- `UI`: SwiftUI/AppKit windows for popup, settings, welcome, and history.
  `UI/Common` holds the design tokens and shared components from `docs/design/DESIGN.md` (`FooterAction`, `KeyHint`, `ColumnSeam`, `Notice`, `EmptyState`, `Toast`); windows build from these instead of styling their own.

This layout is appropriate for the current app size. The main boundary to preserve is that providers emit stream events and should not know about UI, history, or clipboard side effects.

## Translation Flow

1. The popup view model receives text or image input.
2. `PromptBuilder` creates chat messages from the selected preset.
3. `TranslationService` resolves the provider and Keychain-loaded API key.
4. The provider adapter builds a request and streams `LLMEvent` values.
5. The popup updates UI state, records history, estimates cost, and copies the completed result.

Each preset can also bind two selection shortcuts. Both copy the frontmost app's selection through `SelectionCapture` (synthesized ⌘C, clipboard restored). *Translate Selection* opens the popup in output-only mode; *Replace Selection* runs `QuickReplaceCoordinator`, which waits for the full result, pastes it with ⌘V and records history without showing the popup. Failures in either path open the output-only popup with the error. See `docs/decisions/2026-10-19-selection-shortcuts-a7c1.md`.

A preset can also bind *Translate Area*. `PopupWindowController.translateArea` hides the popup and calls `AreaCapture.run()` (`Core/AreaCapture`): it checks the Screen Recording grant with `ScreenRecordingPermission` and throws before capturing without it, takes a still of every display with ScreenCaptureKit (`ScreenSnapshot`, leaving out TransFlex's own windows), shows them in `AreaSelectionOverlay`, one panel per display, and crops the dragged rectangle (`AreaSelection`). A preset with Reads images on gets that crop as an attached image through the same path as a pasted one. Any other preset gets the text `TextRecognizer` reads from it with Vision on this Mac, which then goes through the Translate Selection path, Secret check included; the image itself never leaves the Mac. `AppDelegate` warms Vision up after launch when a preset that does not read images has a Translate Area shortcut, because its first request after an install or update takes tens of seconds. See `docs/decisions/2026-12-04-translate-area-capture-and-ocr-b78c.md`.

Provider adapters share a small contract through `LLMProvider`, `LLMEvent`, request builders, `HeaderApplicator`, and `EventSource`.

## Security Model

Provider API keys are stored in Keychain. OpenAI-compatible header values are also kept in Keychain; `providers.json` stores metadata and header names only.

Each build uses one of two keychains, fixed at build time through the `TransFlexKeychainBackend` Info.plist key (see `KeychainBackend` and docs/decisions/2026-10-20-keychain-data-protection-21b6.md):

- Team-signed builds (a local `Config/Local.xcconfig`, or a Developer ID release) use the data protection keychain under the access group `<TEAM_ID>.<bundle id>`. Access follows the team and bundle ID, so rebuilds and updates read the same items without prompts.
- Ad-hoc builds (CI tests, earlier unsigned releases, contributors without a team) use the file-based login keychain. Its per-item ACL records the app's code hash, so macOS asks for the login password again after each rebuild.

The two keychains do not share items, and nothing migrates between them: switching a build from ad-hoc to team signing, or to another team, means entering the keys again.

Provider errors and URLs pass through secret redaction before being logged or surfaced. Network transport is HTTPS-only except explicit localhost HTTP for OpenAI-compatible development endpoints. The app has no telemetry.

## Onboarding Flow

The dedicated welcome window appears on first launch. If the user closes it without configuring a provider, the popup can still present a compact provider setup sheet. That fallback is intentional and should be removed only if another provider-setup path replaces it.

## Generated Project

`project.yml` is the source of truth. `TransFlex.xcodeproj` is generated with XcodeGen and ignored by git, which keeps the repository reviewable and avoids Xcode project churn.

## Current Tradeoffs

- The UI layer is intentionally AppKit/SwiftUI mixed because non-activating panels, LSUIElement behavior, Settings routing, and global hotkeys need AppKit control points.
- `PresetEditor.swift` and `PopupView.swift` are the largest files. They are still cohesive, but future feature work should split them only when new behavior creates a clear subcomponent boundary.
- Release CI/CD signs every artifact with Developer ID and notarizes it; it fails without the Apple credentials.
