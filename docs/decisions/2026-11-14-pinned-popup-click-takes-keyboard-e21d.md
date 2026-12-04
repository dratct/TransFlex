# A click on the popup gives it the keyboard

Status: accepted — 2026-11-14

## Context

The popup is a non-activating panel that takes the keyboard only when a
click lands on a text field. With the Original hidden (Hide text) a pinned
popup has no text field, so after working in another app a click on the
popup did nothing: ⌘I and ⌘C still went to the other app. A three-role
review (daily user, maintainer, dissenter) split two to one for fixing it.

## Decision

- A left mouse press anywhere on the popup asks for the keyboard, except on the
  drag area of its header.
- A press on the drag area does not: moving the popup aside leaves the
  keyboard with the app the user is typing in.

## Consequences

- A click on any button of a pinned popup, not only on its text, now takes
  the keyboard from the other app until the user clicks back there. This
  widens the case in 2026-11-11-popup-pin-e5a2 where a click on the pinned
  popup during a Replace run makes that run fail.

## Rejected

- Telling a click from a drag by how far the pointer moved: the header hands
  its drag to the window server, so the panel is not sure to see the mouse-up.
- Taking the keyboard only while the Original is hidden: the same click
  would then do two different things on one popup.
