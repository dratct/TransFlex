# Translate Area: a frozen ScreenCaptureKit snapshot, and Vision OCR for presets that do not read images

Status: accepted — 2026-12-04

## Context

Translating text inside an image took three steps: ⌃⇧⌘4 to copy an area,
the Open Popup shortcut, then ⌘⇧V. Easydict and Bob offer the same thing on
one key (⌥S). The built-in presets ship with Reads images off, so an image
cannot be translated with them at all.

Five ways to get the area were weighed:

- a shortcut that only pastes the clipboard image — no new permission, but
  still two steps;
- posting the system's ⌃⇧⌘4 and reading the clipboard — no new permission
  if the system does the capture, but it could not be shown to work, breaks
  when the user rebinds that shortcut, and overwrites the clipboard;
- running `/usr/sbin/screencapture -i` — the system's own UI, but the tool
  carries `com.apple.private.tcc.check-allow-on-responsible-process` for
  `kTCCServiceScreenCapture`, so macOS checks TransFlex's own Screen
  Recording grant anyway;
- an overlay the app draws, over ScreenCaptureKit (macOS 14+);
- the same overlay over the obsolete CoreGraphics capture functions, to keep
  macOS 13.

Reading text out of the area for a preset without Reads images had two
options: Vision's `VNRecognizeTextRequest` on this Mac, or no text path at
all. On macOS 27.2.1 (M2) Vision's accurate level read Vietnamese, Japanese,
Chinese and English sample text without an error in 0.05–0.17 s, but the
first request of each new executable took about 41 s.

## Decision

- TransFlex draws its own selection overlay. On the shortcut it captures
  every display with `SCScreenshotManager` first and shows that still image
  under the overlay, so the user selects on the screen as it was at the
  press; the area is cropped from that capture. This needs the Screen
  Recording permission, asked for on first use. The app's minimum becomes
  macOS 14 (see `2026-12-04-minimum-macos-14-2b54.md`).
- A preset with Reads images on gets the area as an image, through the same
  path as a pasted image. A preset with it off gets the text Vision reads in
  the area, translated as text.
- Vision OCR runs only for Translate Area. An image pasted, dropped or chosen
  in the Popup is still refused by a preset without Reads images.
- The result shows in the Output-only popup, as for Translate Selection.
- No new package: ScreenCaptureKit and Vision are system frameworks.

## Consequences

- TransFlex asks for a second permission, Screen Recording, besides
  Accessibility. Apple's sample code says the app must be relaunched after
  the grant. macOS 15 and later show a recurring alert to apps that capture
  without the system picker ("bypass the system private window picker").
  macOS 27.2.1 showed it at TransFlexDev's first capture after the grant
  (2026-12-04), and the alert ended the selection on screen; after Allow,
  later captures ran without it. How often it comes back is not documented
  for macOS 26 or 27; the 15.1 release notes say apps used regularly see it
  less often.
- The OCR route carries Vision's limits: lines come back one per visual
  line, icons can be read as stray characters, and the first OCR after an
  install may take tens of seconds.
- On the OCR route the Draft is text, so the Secret check, History's
  Translate again and Hide text work as for a selection. On the image route
  the existing image rules hold: the Secret check does not look at images.
