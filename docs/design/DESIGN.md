---
colors:
  accent: { light: "#0F7A5F", dark: "#0E8466" }   # AccentColor asset; shown when system accent = Multicolor
  accent-text: { light: "#0F7A5F", dark: "#3DD6AC" }  # small accent text (the Translation label); 9.1:1 on dark
  on-accent: "#FFFFFF"                              # 5.29:1 light, 4.66:1 dark
  brand: "#21B38C"                                  # logo, app icon, Welcome illustration only
  brand-deep: "#0B5E4A"                             # Welcome brand panel behind white text; 7.7:1
  surface: windowBackgroundColor                    # window and popup body
  content: textBackgroundColor                      # cards, notices, form groups
  on-surface: labelColor
  on-surface-variant: secondaryLabelColor           # labels, metadata
  faint: tertiaryLabelColor                         # placeholders, key hints, cost
  outline: separatorColor
  code-inline-fill: on-surface at 10%               # behind inline code in the Markdown view
  code-fill: on-surface at 7%                       # a code block's box in the Markdown view
  danger: systemRed
  warning: systemOrange
typography:
  family: "SF Pro (system font through SwiftUI text styles)"
  fallback: ["-apple-system", "Helvetica Neue", "sans-serif"]   # HTML mockups only
  title: ".title3 — 15pt semibold"     # window and sheet titles
  reading: "15pt original / 17pt translation, line height 1.6"   # popup columns
  body: ".body — 13pt"                 # controls, form rows, list rows
  caption: ".caption — 11pt"           # key hints, cost, footers, metadata
spacing: [4, 8, 12, 16, 24]
rounded: [6, 10, 12]                   # control/inner · pane/card · popup window
elevation: [none, window-shadow]       # only the system window shadow; no inner shadows
motion:
  duration: [0ms, 150ms]               # frame changes: none · toast and state swap: 150ms ease-out
---

# TransFlex design

## Overview

TransFlex is a translator that lives in the menu bar. Every surface is built
to be **operated**, used many times a day. The **Popup** and the
**Output-only popup** are read at a glance and closed within seconds; a
pinned one stays beside the work for as long as the user wants it.
Settings and History are standard macOS utility windows. Welcome and
First-run are the only surfaces meant to persuade: they ask once for a
provider key.

The reference object is **Spotlight's result panel and System Settings**:
system materials, system type, one accent used sparingly.

The app follows light, dark and *Reduce transparency* / *Increase contrast*.
Every surface has to read correctly with an opaque background.

**Precision choice:** the popup frame comes from one function of
(mode, content). It never inherits a size from the previous open. The one
exception lasts a single open: a pinned popup keeps its top-left corner where
the user dragged it.

Static mockups of every screen in every state: [`mockups.html`](mockups.html).
Terms (Popup, Output-only popup, Draft…) are defined in [`CONTEXT.md`](../../CONTEXT.md).

## Colors

- Roles map to `NSColor` semantic colours, so dark mode and increased
  contrast come from the system. The only custom colours are `accent`,
  `brand` and `brand-deep`.
- `accent` lives in the `AccentColor` asset. A user whose system accent is
  not Multicolor sees their own colour; no view forces `.tint`.
- Accent is used for: the one prominent button of a state, focus rings,
  selection, toggles, and the result pane's 2pt leading rule.
  Never for small text: dark `accent` on `surface` is 3.6:1.
- One fixed use: the Translate Area hint is filled with the dark `accent`
  value (#0E8466) whatever the system accent, because white text clears
  4.5:1 on it (4.66:1) and not on every accent a user can pick (blue 4.0:1,
  graphite 3.4:1, yellow 1.6:1).
- The popup material is near-opaque (94% light, 93% dark) because text sits
  on it directly; with Reduce transparency it is fully opaque `surface`.
- `code-inline-fill` is the text colour at 10% opacity, so it lifts inline
  code in light and dark alike without a second hue beside the links'
  `accent-text`: #EBEBEB on #FDFDFD light (1.17:1), #444444 on #2C2C2C dark
  (1.43:1); code on it is always `on-surface`, even in a quote, so it stays
  11.1:1 light, 7.9:1 dark (a quote's grey would be 3.0:1). `code-fill`, lighter,
  fills a code block: #F1F1F1 light (1.10:1), #3C3C3C dark (1.27:1), where
  `content` would be 1.01:1 and 1.03:1 against the popup.
- `danger` is only for destructive buttons (Delete All) and the error icon.
  `warning` is unused unless a warning state is added.

## Typography

- SwiftUI text styles (`.title3`, `.body`, `.caption`) everywhere except the
  popup's two reading sizes: Original 15pt and Translation 17pt, so the
  translation leads by size alone, with no box around it.
- Settings and History use three sizes (15 / 13 / 11). The popup uses four
  (17 / 15 / 13 / 11) on purpose: the two reading sizes carry the hierarchy
  that boxes used to.
- Numbers (cost, token counts, character counts) use `.monospacedDigit()`,
  not a monospaced font.
- Vietnamese: SF Pro carries every Vietnamese glyph, so no extra font is needed.

## Layout

- Spacing comes only from the scale: 4 (icon↔label), 8 (inside a group),
  12 (pane padding, between footer buttons), 16 (window edge), 24 (between
  sections).
- **Popup frame**
  - Popup: 60% × 60% of the visible screen, centred, minimum 520 × 360.
    At ≥ 720pt wide the Original and Translation columns sit side by side,
    otherwise stacked, with the Original half capped at 38% of the height.
  - Output-only popup: opens at the size its source text predicts. The
    source is measured in the Translation font at the column width, plus
    10% for the translation. Height fits that estimate, clamped to
    160pt … 60% of the screen. Width is 40% of the screen, minimum 420pt,
    never past 660pt: about 80 characters a line at the translation size,
    the longest line that still reads easily. When the estimate still
    overflows, the width widens toward 660pt until it fits. A translation
    longer than the estimate grows downward with a fixed top edge; the
    popup never shrinks while open, except when a pinned Popup takes the
    permission card or a Replace error (see Pin). Each new Translate
    Selection starts from its own content and never from the last size.
  - ⌘I goes from the Output-only popup to the Popup frame. No transition
    keeps the other mode's layout. In the Popup, ⌘I hides and shows the
    Original and never changes the frame. A pinned popup keeps its top-left
    corner through ⌘I and is moved only as far as it takes to fit the screen.
- The header (preset picker, History, Settings, Markdown, Pin — no attach button) and the footer (cost, actions)
  are identical in both modes. While pinned, the Pin button is filled in
  `accent-text` and a Close button (✕) follows it. While the Markdown view
  is on, the Markdown button is filled in `accent-text`; with no translation
  on screen it is dimmed and looks off. Each header icon is named in its
  tooltip, with its shortcut when it has one ("Settings · ⌘,"); the popup
  shows them while another app is in front too. Every tooltip in the app
  appears 0.5 s after the pointer stops, not after macOS's 1.5 s; a delay
  the user set with `defaults write` wins.

## Elevation & Depth

- One level: the system window shadow on the popup, Settings, History and
  Welcome. Panes are flat; depth comes from `content` on `surface`, plus a
  1pt `outline` border. A code block in the Markdown view is the one
  exception: `code-fill` and no border, because `content` is almost the
  popup's own colour.
- The popup material is `NSVisualEffectView.popover`. With Reduce
  transparency it becomes opaque `surface`, and nothing else changes.

## Shapes

- 12pt continuous corners on the popup window; 10pt on cards, notices and
  sheets drawn by the app; 6pt on inner controls (search field); key hint chips are capsules.
- System controls keep their own shapes. No radius is invented per view.

## Components

| Component | Rule |
|---|---|
| `TranslationColumns` | Airy columns (chosen 2026-11-01): no inner box. **Original** (15pt, `on-surface-variant`) on the leading side, **Translation** (17pt, `on-surface`) on the trailing side, 28pt side margins, 26pt gutter, divided by the `ColumnSeam`. Labels are 11pt semibold uppercase with 0.06em tracking: `faint` for Original, `accent-text` for Translation. Under 720pt wide they stack with a horizontal `ColumnSeam`. With the Original hidden (Hide text ⌘I) the Translation stands alone, centred, at its reading width of at most 660pt. |
| `ColumnSeam` | The rule between the columns (chosen 2026-11-02): 1pt `hair-2`, fading out at both ends, broken at its midpoint by a 10pt ✦ spark in `accent-text`. While a translation streams the spark hides and the rule fills with `accent-text` from the start, led by a 7pt dot whose glow breathes (1.2 s); a short light runs down the filled part every 1.4 s, and down the whole rule before the first token arrives, so the seam never stands still. The fill follows translation length over source length in characters, eased toward 92% (`0.92 × (1 − e^(−1.6 × ratio))`) so it keeps moving when the translation outgrows its source and never reads as finished. Done, Stop or an error returns it to the neutral rule with the spark. Under Reduce Motion there is no running light, no breathing and no easing: only the fill and the dot. Stacked, it runs left to right. |
| `FooterAction` | Title + `KeyHint`. Exactly one `.borderedProminent` per state (the primary); secondary actions `.bordered`; "New" is borderless. System button styles only, at `.controlSize(.large)` in the popup footer, `Notice` actions and sheet action rows: macOS 26 and later draw these as capsules (grey fill for secondary, accent fill for primary), macOS 14–15 as classic push buttons. Buttons inside `SettingsRow` stay at the regular size. No custom `ButtonStyle`, no `.glass`/`.glassProminent`, no `.tint`: the accent comes from the AccentColor asset. |
| `KeyHint` | 10.5pt keycaps in capsules on a faint fill (white at 22% inside the primary button). One keycap per key (`⌘`, `⇧`, `V`), so VoiceOver reads it as part of the button label ("Command Shift V"). |
| `Notice` | Errors and requests never render inside the `TranslationColumns`. Three forms: **card** — replaces the sheet when there is nothing to show (missing key, permission): 52pt tinted symbol tile, 15pt title, one line of body, actions; **strip** — docked between the sheet and the footer when a partial result exists: symbol, title, the provider's reason, Retry; **banner window** — a standalone panel (440pt for Translate Selection, 360pt for Replace) for failures that happen while the user is in another app (see Translate Selection and `ReplaceCapsule`), with a ✕ to close. The Secret check uses the card in the popup and, for Replace Selection, a 360pt banner window with one action (see `ReplaceCapsule`); neither ever shows the whole value. |
| `HistoryEntry` | Sidebar row: the text, then "preset · time · cost" in `.secondary` (the model when the preset was deleted). Detail: "Today at 4:29 PM" with Delete… and Translate again on the same row, then "model · duration · tokens · cost" at full width so the cost is never truncated; below, the entry as `TranslationColumns` with 24pt side margins to line up with the header (stacked under 720pt; Translation alone when there is no original text, an image without a caption), each column with a copy icon beside its label that shows a checkmark for 1.5 s. The window opens at 1000×560 so the columns start side by side; a sidebar dragged past 280pt stacks them. Delete… asks first; Translate again opens the full popup with the entry's text and preset; it is disabled with the reason as its tooltip when the preset was deleted or now uses another model ("This preset now uses gpt-5.2, not gpt-4o."), and hidden for any translation that had an image, caption or not. The window subtitle holds "Today: $X · N unpriced", hidden when nothing today has a price. |
| `MarkdownView` | The Translation drawn as Markdown (see Popup states › Markdown view). Headings semibold at 28 · 24 · 21 · 19 · 17 · 15pt for `#` to `######`; other text 17pt as in `TranslationColumns`; 12pt between blocks. Lists indent 20pt a level, 6pt between items: a 6pt bullet by level (disc, ring, square, then again), numbers right-aligned in their column, a task item's box `square` / `checkmark.square` in `on-surface-variant`. Quotes: a 3pt `outline` bar, 12pt gap, text in `on-surface-variant`. Code: 15pt monospaced in a box filled with `code-fill`, no border, 6pt corners and 10 × 12pt padding, its language in 11pt `on-surface` above the code when given; label and code stay `on-surface` inside a quote (a lighter grey falls under 4.5:1 on the fill); a long line scrolls sideways. Tables: a semibold header row, cells padded 6 × 10pt and wrapping past 320pt, 1pt `outline` rules under the header and between rows, each column aligned as written; a table wider than the column scrolls sideways. `---` is a `Divider`. Inline code, in any block, is monospaced at 15/17 of the size around it (15pt in text, keeping a heading's or header cell's weight; bold inside bold body text) on `code-inline-fill`, square-cornered and with no padding characters, so a selection copies it as written; it keeps `on-surface` inside a quote. Links in `accent-text`, and only http and https open. An image shows its description in italics ("Image" when it has none) and is never loaded; HTML shows as text, its comments hidden. No caret while streaming: the `ColumnSeam` shows it. |
| `EmptyState` | Tinted symbol tile, 15pt title, one line that says how to fill it. History empty / no results, model picker no match. |
| `ModelPicker` | Popover: search field first (focused), text models only, grouped by family, newest first, and a "Use '<typed>' as a custom model ID" row. |
| `ReadsImages` | A per-preset switch the user sets. The app does not detect image support: OpenAI and Gemini model lists do not report it (checked 2026-11-01). |
| `SettingsRow` | Label (+ optional one-line explanation in `faint`) leading, one control trailing; rows grouped in a `content` box with hairline separators. |
| `ReplaceCapsule` | Replace Selection feedback: a non-activating capsule beside the mouse pointer (the selection's position is not reliably known). Spinner + preset name + "esc to cancel" while translating; check + "Replaced · ⌘Z to undo" for 1.5 s; a failure hands over to the `Notice` banner window, which says nothing was changed, offers Open Popup and Retry, and stays until closed: it holds Esc system-wide so Esc closes it from any app. When the popup is already showing and not pinned, the failure goes into the popup as a card instead. When the focused field did not change after ⌘V, or the copied-from field could not be brought back before pasting, the banner says the translation is on the clipboard instead. Never takes key focus. When the Secret check stops the selection, the banner reads "<Kind> found" with the masked value and "Not sent to <Provider>. Your text was left as it was."; it has Send anyway (not prominent, no key, so a stray Return cannot send) and ✕ only, with no Retry and no Open Popup. Send anyway brings the capsule back and the run pastes over the selection that was copied, but only while that text is still selected there; otherwise it sends no ⌘V and the failure banner says the translation is on the clipboard. Closing the banner drops that selection. |
| `ProviderLogo` | The provider's own mark from `Assets.xcassets` (`ProviderOpenAI`, `ProviderAnthropic`, `ProviderGemini`) in a 28pt tile; OpenAI-compatible endpoints use initials. Used in Providers, the Provider row of a preset, and Welcome. |
| `Toast` | Dark capsule with a check symbol, centred above the footer. Only "Copied". With Settings › General › "Copy result automatically" on, a finished translation is already on the clipboard; off (the default), only Copy puts it there. |
| `Welcome` | 800×500, two panes. Left, 290pt: the brand panel, `brand-deep` from the top to just past the text (white text reads at 7.7:1), lightening to `brand` at the bottom, behind a small drawing of the popup; it never changes between steps. Right: "Step N of 4" (12pt, `.tertiary`), a 20pt semibold title and a `.secondary` lead, the step, then a footer with 4 progress bars on the leading side and the buttons trailing. Steps: Intro (Get Started) → Provider (Back · Skip for now · Continue) → Shortcut (Back · Continue) → Done (Back · Open Translator). Back and Skip are text buttons; the primary is the one filled button and takes Return. Continue on Provider saves the key first and stays with the error if it cannot. Shortcut and Done show the shortcut as 22pt keycaps. |
| `ProviderSetupForm` | Shared by Welcome's Provider step and the popup's First-run sheet: three cards (`ProviderLogo`, name, one line in `.tertiary`; the chosen one ringed 2pt in the accent), "<Provider> API key" and a secure field, the error in red under it, then "Where do I get a key? ↗" to the provider's key page. Changing card clears the typed key. First-run: "Skip for now" · **Save & Start**. |

Popup states (footer primary in **bold**):

| State | Sheet | Footer |
|---|---|---|
| idle | Original: editor, focused, 17pt placeholder “Type or paste text”, and at the foot of the column one 12pt `faint` tip “Images work too — drop one here, press ⌘⇧V, or choose a file” (one light keycap, no icon; “choose a file” opens the file picker; shown only when the preset reads images); Translation: empty | **Translate ⌘↩** |
| streaming | Original dimmed and read-only; Translation streams with a caret; the `ColumnSeam` fills | Hide text ⌘I · Stop esc (not prominent) |
| done | both halves; Original editable | Hide text ⌘I · New ⌘N · Translate again ⌘↩ · **Copy & Close ⌘C** |
| error, nothing received (a translation that ends with no text included: "The provider returned an empty translation.") | replaced by a `Notice` card | Back to text esc + the card's own actions |
| secret found | replaced by the Secret check card: shield tile, "<Kind> found", the value masked to its first and last four characters, "Not sent to <Provider>. Turn this check off in Settings › General." | Send anyway ⌘⇧↩ · **Back to text esc**. ⌘↩ and Return do nothing |
| stopped | the text that arrived before Stop, Translation labelled "stopped"; not saved to History | as done |
| error, partial received | partial text marked "incomplete" + `Notice` strip | Hide text ⌘I · New ⌘N · strip: **Retry ⌘↩** |
| Original hidden (streaming, done, or error with a partial) | the Translation alone, centred, at most 660pt wide, with no `ColumnSeam`; the popup keeps its frame and the Translation its scroll position. Ends when the result leaves the screen, on New, when the popup hides or is opened afresh, on ⌘⇧V or ⌘⇧O (the image or its message shows in the Original) and on a preset's Open shortcut | as the state, with Show text ⌘I in place of Hide text; Show text puts the keyboard back in the editor |
| Markdown view (streaming, done, stopped, or error with a partial) | the Translation drawn by `MarkdownView` instead of plain text; while it streams it is read again at most every 0.1 s, the newest line kept in view. ⌘M or the Markdown button turns it on and off. Every open starts with plain text; within one open it lasts through Translate again, New, a preset switch and ⌘I, and waits, the button dimmed, while no translation is on screen. Copy, History and Replace Selection keep the plain text. A taller Output-only popup grows downward and does not shrink when it is turned off | unchanged; header: Markdown filled |
| pinned (any state above) | unchanged; header: Pin filled, Close ✕ added | unchanged |
| reading text (Translate Area, Output-only popup) | the Translation column: the typing dots and "Reading text…" in `.secondary`; nothing has been sent | Stop esc (not prominent), which closes the popup |
| Screen Recording needed (Translate Area, Output-only popup) | replaced by the permission card: "One permission needed", "<App> needs <pane> to see the area you select.", then four steps: the third "Choose **Quit & Reopen** when macOS asks, then press the shortcut again.", the fourth "If macOS then asks to let <App> bypass the system private window picker, choose **Allow** and press the shortcut again." (macOS 15 and later may ask this at the first capture after the grant; the alert ends the selection). The pane is "Screen & System Audio Recording" on macOS 15 and later, "Screen Recording" on macOS 14. No confirmed state: macOS applies the grant only after Quit & Reopen | **Open System Settings ⌘↩** |

The Output-only popup shows only the Translation half and adds Show text ⌘I.
Its failures use the banner window, never an Output-only popup with an empty
sheet; the exceptions are a pinned popup, which keeps its error card (see Pin),
and the Secret check card, whose footer there is Send anyway ⌘⇧↩ · **Show text ⌘I**. 4xx errors show the provider's reason; 5xx read "<Provider> is having
trouble. Try again in a moment." Esc always closes, whatever holds focus.

### Website (`site/`)

The site at transflex.aiaz.io is Starlight with the app's tokens
(`site/src/styles/theme.css`): the same accent, set in Be Vietnam Pro. The landing page
persuades; Docs and Blog are read. Its one bold move is a hero laid out as the
popup at page size, on dark green, with the shortcut drawn as keycaps. Every picture is a real `--screenshots` capture,
light and dark, swapped with the page theme (`Shot.astro`); Hero and Header
are overridden only to keep the capture's aspect ratio and to give phones a
language picker.

The site has two calls to action of equal weight: the download, filled in the
accent, and the support button, filled in a warm coral of its own (`.tf-support`)
so the two are never confused. The support button is in the header of every
page, beside the download in the hero and in the closing block, and in the footer.

The hero and Replace row are `--clips` renders of the app's views over a still
(shown without JavaScript or motion), never `autoplay`, which runs before
reduced motion is checked. Privacy and licence: five tiles, three over two.

### Pin

The Pin button in the header, or ⌘P while the popup has the keyboard, pins
the popup for this open. A pinned popup:

- stays when another app comes forward or the user clicks elsewhere;
- keeps its top-left corner where it was dragged, while it grows and through
  ⌘I. Any popup is dragged by the empty part of its header; an unpinned
  Output-only popup goes back to its usual frame on ⌘I, and any unpinned
  popup on the next open;
- shows a Close button (✕), because Esc may stop a stream or go back to the
  text instead of closing;
- refuses Translate Selection and Translate Area (see each) and is left alone by
  Replace Selection, whose failures use the banner window. Two things still
  show in a pinned popup: the Accessibility permission card, and the error
  after Open Popup is pressed on the Replace banner;
- keeps the error card with Retry when its own translation fails before any
  text arrives, instead of the banner window;
- is not given the keyboard when Settings or History closes: the app behind
  keeps it. A preset's Open shortcut selects that preset in the pinned popup
  and gives it the keyboard. So does a click anywhere on the popup except
  the drag area of its header: dragging it aside leaves the keyboard with
  the other app.

Pin again, ⌘P, or anything that hides the popup (✕, Esc, Copy & Close, ⌘Y,
the Open Popup shortcut) ends the pin. So does anything that opens the Popup
afresh at its usual frame: Translate again in History, or Welcome's last
button. The next open is unpinned, at the
usual frame. Nothing about the pin is saved.

VoiceOver hears what only changes on screen, once per outcome: "Translation
ready", "Couldn’t translate. <reason>", "Copied", and for Replace "Replaced
with the translation" or "Couldn’t replace the selection". Stop, Esc and
reopening the popup say nothing. The typing dots read as "Translating". The
header buttons read "History", "Settings", "Show Markdown" or "Show plain
text", "Pin" or "Unpin", and "Close". Headings in the Markdown view are read
as headings.

## Translate Selection

A failure the user can fix where they are goes to a banner window near the
top of the pointer's screen: "Nothing selected" (no Retry), "You're offline",
"Couldn't reach <Provider>", "<Provider> refused the request" with its reason,
"<Provider> is having trouble", and "Couldn't translate" for anything else,
an empty translation included. It hides itself 4 s after it shows unless the
pointer rests on it, and never holds Esc, so Esc stays with the app in front.
A failure that needs the popup — the Accessibility permission, a rejected key,
a broken preset — opens the popup with its card instead. So does a selection
the Secret check stops: the banner would be gone before the user could choose.

While the popup is pinned the shortcut copies nothing and the same banner
says "The popup is pinned" / "Unpin it to translate a new selection." (no
Retry). During a Replace run it only beeps, so the capsule stays.

## Translate Area

The shortcut hides an unpinned popup, then freezes every display: each shows
a still of itself from the moment of the press, under 40% black, with a
crosshair pointer. Until the button goes down, the display with the pointer
also shows a hint beside it: a label filled in TransFlex green (#0E8466) with
a 1.5 pt white border at 90% and a soft shadow, so it stands out on a dark
still and a light one alike. It reads "Drag a box around the text" (13 pt
semibold) over "Release to translate · esc to cancel" (12 pt), with esc on a
keycap. It sits 12 pt above and to the left of the pointer
(to its right near the left edge, below it near the top), and two 1 pt dashed
guide lines, white and black dashes in turn, across the whole display through
the pointer. Both follow the pointer, move to the display it enters, and go
away at the press for the rest of the selection. The dragged rectangle shows undimmed with a 1 pt white
border and stays on the display where the drag started. Releasing translates
that area. Esc, a release under 8 × 8 pt, ⌘Tab or a display change closes the
overlay and nothing is sent. Esc, a small release and a finished drag give the
keyboard back to the app that was in front; ⌘Tab leaves it where the user sent
it.

A preset that reads images sends the area to the model, and the Output-only
popup shows the result. Any other preset reads the text on this Mac first: the
popup shows "Reading text…" with Stop, then translates that text as Translate
Selection would, Secret check included. A preset chosen meanwhile, in the
picker or with its Choose shortcut, is the one that translates it. ⌘I shows the text that was read,
editable, or the area as an attached image.

Failures use the Translate Selection banner window and timing:
"No text found" / "Select an area with text in it." (no Retry; nothing sent);
"Couldn't capture the screen" with the reason and Retry, which runs the
shortcut again; "Couldn't read the text" with the reason (no Retry). A provider failure before
any text has Retry, which sends the same area again without a new capture.
Without the Screen Recording permission nothing is captured and the
Output-only popup shows its card (see the popup states).

While the popup is pinned no overlay opens and the banner says "The popup is
pinned" / "Unpin it to translate an area." (no Retry). During a Replace run,
or while another Translate Area is selecting or reading, it only beeps. While
the overlay is up every other TransFlex shortcut only beeps too: TransFlex is
in front then, so Translate Selection and Replace Selection would copy from the
overlay, and the popup would take its keyboard and Esc.

## History

Search matches every typed word as the start of a word in the text or its
translation ("transl" finds "translation"); punctuation separates words, so
"example.com" finds "example.com". Results load 100 at a time as the list
scrolls. A translation finished while History is open appears at the top, and
the subtitle total updates. Export… asks for the format in a sheet, then opens
the save panel on the History window; a failed write shows an alert.

## Do's and Don'ts

- Do give each state exactly one prominent action, because the eye needs one
  place to land in a window that is open for two seconds.
- Do keep the source editable after a result. Editing and pressing ⌘⏎ is the
  common correction loop, and ⌘N would lose the text.
- Don't colour buttons by meaning (blue New, purple Copy, orange Stop).
  Coloured text on glass was unreadable on light backgrounds (audit D6, R3).
- Don't tint the button group or use the glass styles. With `.tint` the
  secondary button also turns accent-coloured and fades in dark mode, and
  tinted glass makes primary and secondary look alike (rendered on macOS 27,
  2026-11-02).
- Don't put an error inside the translation. It hides the result and reads
  like translated text; use a `Notice` (owner request, 2026-11-01).
- Don't use emoji as icons. One SF Symbol set, one weight.
- Don't lower the popup material's opacity below 92%. Text sits on it with no
  box, so legibility depends on it.
- Don't use a monospaced font for numbers or URLs in forms. It made rows in
  one form look like they came from different apps (audit D3, D13).
- Don't let focus land on the preset picker when the popup opens. It draws
  a ring and swallows ⌘⏎ (audit D4).
- Don't nest a scroll view inside a scrolling form (the preset prompt). Give
  the editor a fixed height and an "Expand" sheet at 80% of the window.
- Don't write a cost any other way than `CostFormat`: "96 tokens · $0.0004"
  (input plus output tokens), "price unknown" when the model has no price.
  The popup and History once showed "0.0004 USD · 56 tok" and "495 tokens"
  for the same translation.
- Don't put read-only text in a toolbar item: macOS draws it as a button
  capsule. History's daily total is the window subtitle.
- Don't open a window behind another one of the app's windows. Settings and
  History come to the front and cascade by 24pt.
- Don't style an element's `display` from the site's unlayered CSS where
  Starlight hides it with a layered utility (`light:sl-hidden`, `md:sl-hidden`):
  the unlayered rule wins and both theme images, or the phone-hidden ⌘K, show.
- Don't hide Settings or History when another app comes forward. They float
  only while TransFlex is active and stay open behind the other app.
