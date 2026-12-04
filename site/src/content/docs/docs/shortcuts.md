---
title: Shortcuts
description: Every keyboard shortcut in TransFlex, and how to change them.
---

## Open the Popup

<kbd>⌥</kbd> <kbd>T</kbd> opens the Popup from any app, and closes it again.

Change it in **Settings → General → Popup → Open shortcut**.

## Shortcuts of a preset

Each preset can have four shortcuts of its own. None is set until you record one in **Settings → Presets**, under **Shortcuts**:

| Shortcut | What it does |
|---|---|
| **Choose this preset** | Makes it the Popup's preset, and opens the Popup if it is hidden. |
| **Translate selection** | Copies the text you selected in the app in front and shows its translation in a small popup. |
| **Replace selection** | Translates the selected text and pastes the translation over it. The Popup does not open. |
| **Translate area** | Freezes the screen so you can drag over any part of it, then shows the translation of that area in a small popup. |

Translate selection and Replace selection need the Accessibility permission; TransFlex asks for it the first time. See [Troubleshooting](/docs/troubleshooting/). Translate area needs the Screen Recording permission instead; see [Privacy](/docs/privacy/).

### Translate area, step by step

1. Press the shortcut. Every display freezes and dims.
2. Drag over the part you want translated. <kbd>Esc</kbd> cancels.
3. The small popup shows the translation. With a preset that does not read images, it first says **Reading text…** while your Mac reads the text in the area.

### Replace selection, step by step

1. Select text in any app and press the shortcut.
2. A small capsule beside the pointer says **Translating with** and the preset's name. <kbd>Esc</kbd> cancels.
3. The selected text is replaced, and the capsule says **Replaced · ⌘Z to undo**.

Your clipboard is put back as it was a moment later. If the text cannot be replaced, nothing is changed, the translation is left on the clipboard so you can paste it yourself, and a banner offers **Open Popup** and **Retry**.

A shortcut can belong to one action only: recording one that is already in use is refused.

## In the Popup

| Keys | Action |
|---|---|
| <kbd>⌘</kbd> <kbd>⏎</kbd> | Translate. After a result, translate the same text again. |
| <kbd>⌘</kbd> <kbd>C</kbd> | With a result showing: copy it and close the Popup. |
| <kbd>⌘</kbd> <kbd>N</kbd> | New: clear the text, the image and the result. |
| <kbd>⌘</kbd> <kbd>I</kbd> | In the small popup of Translate selection or Translate area: show the source text too. |
| <kbd>⌘</kbd> <kbd>P</kbd> | Pin or unpin the Popup. A pinned Popup stays open when you switch apps, and you can drag it by its header. |
| <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>V</kbd> | Paste an image from the clipboard and translate it. |
| <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>O</kbd> | Choose an image file. |
| <kbd>⌘</kbd> <kbd>Y</kbd> | Open History. |
| <kbd>⌘</kbd> <kbd>,</kbd> | Open Settings. |
| <kbd>Esc</kbd> | Stop a running translation. On an error card, go back to your text. Otherwise close the Popup. |

## Copy result automatically

A finished translation is copied only when you press <kbd>⌘</kbd> <kbd>C</kbd> or **Copy & Close**. To have every finished translation copied for you, turn on **Settings → General → Popup → Copy result automatically**. It is off by default.

## Keep last translation

**Settings → General → Popup → Keep last translation** decides what the Popup shows when you open it again: your last text and result, or an empty Popup.

The choices are **Don't keep**, **1** to **5 minutes**, and **Always**. The default is 2 minutes, counted from when the Popup was last hidden.
