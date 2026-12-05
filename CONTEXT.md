# TransFlex — terms and rules

## Terms

**Popup** — the floating translator panel opened with the Open Popup shortcut;
it shows the source editor and the result.
_Avoid_: main window, translator window.

**Output-only popup** — the same panel showing only the result of a
Translate Selection or Translate Area shortcut, the partial result of a translation that
failed midway, or the card for a failure the user must act on (Accessibility
or Screen Recording permission, missing or rejected key). Its other failures (nothing selected,
offline, provider error before any text arrived) show in the banner window
instead, unless a Replace Selection is still running: its capsule keeps the
HUD, so the failure shows in the Output-only popup. ⌘I (Show text) turns it
into the Popup; in the Popup itself ⌘I is Hide text (see Rules).
_Avoid_: quick popup, mini popup.

**Translate Selection** — a per-preset shortcut that copies the selection in
the frontmost app and opens the Output-only popup with its translation.
_Avoid_: quick translate.

**Replace Selection** — a per-preset shortcut that translates the selection
and pastes the result over it; the popup appears only on failure.

**Translate Area** — a per-preset shortcut that freezes the screen, lets the
user drag a rectangle on it, and opens the Output-only popup with the
translation of what is inside.
_Avoid_: screenshot translate, snip, region capture, OCR translate.

**Pin** — a state of the popup for one open: it stays when another app comes
forward and keeps the place it was dragged to. Set with the Pin button or ⌘P.
A click on it gives it the keyboard; dragging it does not.
_Avoid_: sticky, always on top, lock.

**Markdown view** — a way of looking at the Translation, turned on and off
with ⌘M or the Markdown button in the popup header: the result drawn as
formatted Markdown (headings, lists, quotes, code blocks, tables) instead of
plain text.
_Avoid_: preview, rich text, render mode.

**Draft** — what the user typed or attached in the Popup and has not cleared.
_Avoid_: input state, session.

**Keep last translation** — the General setting that decides whether the
Popup opens empty or with its last Draft and result, by how long it has been
hidden (don't keep, 1–5 minutes, always).
_Avoid_: Clear previous translation, reset policy.

**Secret check** — the General setting **Check for secrets before sending**
(on by default) and what it does: before source text goes to a provider, the
app looks for known key formats in it and, on a hit, sends nothing until the
user chooses.
_Avoid_: secret scan, DLP, redaction.

**Send anyway** — the user's choice, on a Secret check hit, to send that text
as it is.
_Avoid_: ignore, bypass, allow.

## Rules

- When the Popup is opened after a Translate Selection, its Draft comes back
  only if Keep last translation would keep it, timed from when the Popup
  itself was last hidden. A Translate Selection in between does not reset or
  extend that time.
- The Output-only popup always starts from the new selection; it never shows
  an earlier Draft.
- In the Popup the source text stays editable in every state except while a
  translation streams; the last result stays beside it until ⌘⏎ translates
  again.
- Replace Selection shows its progress without taking focus from the app
  being edited: a capsule beside the pointer while it translates and after it
  pastes; a failure opens a notice that says nothing was changed. If the
  Popup or Output-only popup is open and not pinned when it fails, the failure shows in the Popup instead and Esc
  is not held.
- A pin lasts one open. Everything that hides the popup ends it, Copy & Close
  included, and so does Translate again from History; the next open is
  unpinned and at its usual place.
- While the popup is pinned, Translate Selection is refused: nothing is
  copied, the pinned content stays, and a banner says to unpin first.
  Translate Area is refused the same way: the screen does not freeze.
- While the popup is pinned, Replace Selection runs as if no popup were open
  and reports a failure through its notice. The pinned content changes only
  for the Accessibility permission card, or when the user presses Open Popup
  on that notice.
- A translation that fails inside a pinned Output-only popup before any text
  arrives shows its error card with Retry there, not the banner.
- Replace Selection counts as done only when the focused field's text changed
  after the paste. If the field reads the same before and after (a read-only
  field, a page that blocks paste), it fails and leaves the translation on the
  clipboard for the user to paste. Only a focused field whose Accessibility
  text contains the selection is checked; anything else counts as pasted.
- Replace Selection pastes only where the text was copied from. If the user
  moved to another app, field or selection while it translated, it brings
  that app, field and selection back first; if it cannot, it sends no ⌘V,
  fails, and leaves the translation on the clipboard.
- While a Replace Selection translates, Esc anywhere cancels it; the app holds
  Esc system-wide only for that run and, after a failure, while its banner is
  showing, where Esc closes the banner. The banner never hides by itself.
- Stop keeps the text received so far as the result, marked "stopped"; Copy
  and Translate again work on it as on a finished result. A stopped result is
  not saved to History.
- Switching preset keeps the result on screen, finished or partial, until ⌘↩
  translates again with the new preset.
- Copy (⌘C or the button) copies the result and closes the popup; the button
  says so ("Copy & Close").
- A finished translation reaches the clipboard only through Copy, unless the
  General setting **Copy result automatically** (off by default) is on.
- A key combination belongs to one action at most. Recording a combination
  another action already uses is refused, and the recorder names that action.
- Saving the first provider key, when it is for Anthropic or Gemini, moves
  the built-in presets the user has not edited (name, instructions and
  model unchanged) to that provider: a preset on a fast model gets the provider's
  fast model, one on a strong model its strong model. A new preset starts on
  a provider that has a key.
- There is always at least one preset: deleting one asks first, and the last
  one cannot be deleted.
- Pasting an image with ⌘⇧V attaches it and translates at once; an image
  dropped or chosen from a file waits for ⌘↩.
- Translate Area sends a preset with Reads images on the area as an image.
  For a preset with it off, macOS reads the text in the area on this Mac and
  that text is translated, as if it had been selected. Only Translate Area
  reads text out of an image: an image pasted, dropped or chosen in the
  Popup still needs Reads images.
- Translate Area shows the screen as it was when the shortcut was pressed,
  so a menu, a tooltip or a video frame stays put while the user drags.
- While a Replace Selection runs, or another Translate Area is still
  selecting or reading, Translate Area only beeps. While the screen is
  frozen for a selection, every other TransFlex shortcut only beeps.
- A preset chosen while Translate Area reads the text is the one that
  translates it.
- When macOS reads no text in the area, the user is told so and nothing is
  sent.
- Translate Area needs macOS's Screen Recording permission. Without it
  nothing is captured and the Output-only popup asks for it; macOS applies
  the permission only after it quits and reopens TransFlex.
- After a partial result the popup offers Retry, which translates the whole
  source again; it never sends the partial result as new source.
- The Secret check covers text only, never an image; it is skipped for an
  endpoint on this Mac (`localhost`, `127.0.0.1`, `::1`).
- A Secret check hit shows the kind of secret and its value masked to the
  first four and last four characters, never the whole value. In the Popup
  and the Output-only popup it is a card; ⌘↩ and Return do not send from it.
  Replace Selection shows it in its banner, with Send anyway and without
  Retry; Send anyway there translates and pastes as usual, but only while
  the text it stopped is still the selection.
- Send anyway covers that exact text until it changes, the preset changes or
  the popup hides. A translation sent with it is not saved to History.
- A Draft the Secret check would stop, and that was not sent with Send
  anyway, is not kept when the popup hides, whatever Keep last translation
  says: the card may be showing, or the user may be back in the text.
- While a result is on screen in the Popup (streaming, done, or an error
  with a partial result), Hide text ⌘I hides the Original column and Show
  text ⌘I brings it back. Hiding is only a way of looking at the Popup: it
  lasts until the result leaves the screen, the popup hides or is opened
  afresh, or New, and it changes nothing in the Draft, History or what Copy
  copies. Attaching an
  image, or a preset's Open shortcut, shows the Original again.
- While a result is on screen in either popup, ⌘M turns the Markdown view
  on or off. Every open of the popup starts with plain text; within one open
  the choice stays through Translate again (⌘↩), New, a preset switch and
  ⌘I. It changes nothing in History, Copy or Replace Selection, which keep
  the plain text. In the Markdown view an image shows only its description
  and is never loaded, HTML shows as text, and only http and https links
  open.
- A translation that ends with no text is a failure, shown like any other
  with Retry: it is not copied, and not saved to History.
- Settings and History are ordinary windows: they stay open when the user
  switches to another app, until the user closes them.
