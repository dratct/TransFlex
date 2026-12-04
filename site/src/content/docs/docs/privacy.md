---
title: Privacy
description: What TransFlex sends, where, and what it keeps on your Mac.
---

TransFlex has no account, no server of its own, and no telemetry or analytics.

## What leaves your Mac

| Goes to | What | When |
|---|---|---|
| The provider of the preset you use (OpenAI, Anthropic, Google, or the server you added) | Your text or image, the preset's instructions, and your key | When you translate |
| The same provider | A request for its list of models, with your key | When Settings shows the model list |
| GitHub | A request for the update feed, and the update itself | When checking for updates |

Nothing else. What a provider does with your text is covered by that provider's own terms.

With a model running on your own Mac, such as Ollama, your text does not leave the Mac at all; see [Providers](/docs/providers/).

## Secret check

Before your text goes to a provider, TransFlex looks in it for API keys and tokens in a known format: keys from OpenAI, Anthropic and Google, GitHub, AWS, Slack and Stripe tokens, private key blocks, and links that carry a password. When it finds one it sends nothing. It shows what kind it found, with only the first and last four characters, and you choose: go back to your text, or **Send anyway**.

- It reads text only. An image is never checked.
- It knows only those formats. An ordinary password, or a token with no fixed shape, passes.
- It is skipped for a model running on your own Mac.
- A translation sent with **Send anyway** is not saved to History.
- A text it stopped is not kept in the Popup after the Popup closes.

It is a safety net, not a guarantee. It is on by default; turn it off in **Settings › General › Check for secrets before sending**.

## What stays on your Mac

- **API keys**: in the macOS Keychain.
- **History**: `~/Library/Application Support/TransFlex/history.sqlite`. See [History](/docs/history/).
- **Presets and endpoint settings**: files in the same folder. Keys are never written there.

## The clipboard

- A result is copied when you press **Copy & Close**, or every time if you turned on **Copy result automatically**.
- **Translate selection** copies your selection to read it, then puts your previous clipboard back. Its result follows the rule above.
- **Replace selection** copies your selection, pastes the translation, and puts your previous clipboard back about half a second later. If the paste fails, the translation stays on the clipboard.

A clipboard manager may record these short-lived entries.

## The Accessibility permission

Only Translate selection and Replace selection use it, to press <kbd>⌘</kbd> <kbd>C</kbd> and <kbd>⌘</kbd> <kbd>V</kbd> for you in the app in front. The Popup works without it.

## The Screen Recording permission

Only Translate area uses it, and only after you press its shortcut. TransFlex then takes one still image of each display, shows it while you drag, and keeps just the area you drag over. Nothing is captured at any other time, and the stills are not saved.

- A preset with **Reads images** on sends that area to its provider as an image.
- Any other preset sends only the text macOS reads from the area. The reading happens on your Mac, the image never leaves it, and the text goes through the Secret check like any other.

macOS applies the permission only after it quits and reopens TransFlex.

On macOS 15 and later, macOS also asks whether TransFlex may “bypass the system private window picker and directly access your screen and audio”: at the first capture after you turn the permission on, and again from time to time. Choose **Allow**. The alert ends the selection on screen, so press the shortcut again. macOS asks because TransFlex captures the screen without the macOS window picker, which can pick a whole window, app or display but not an area.

## Check it yourself

TransFlex is open source. The code is on [GitHub](https://github.com/dratct/TransFlex).
