# 010: Moving real items with Command-drag

Date: 2026-12-15. macOS 27.2.1, the external (no notch) and the built-in (notch). Menubar
was quit, since it keeps an order of its own. Only test icons of our own were dragged (A1 and
A2 of one app, B1 of another) until the finished feature was run. Tools: `lab statusitems`
and `lab order`. Ordinary posted mouse events only: no private calls, and nothing taken from
PlatformRuntimeKit.

## A. It works, if it isn't too fast

Mouse down with ⌘ held on the item, moves along the bar, mouse up beside its new neighbour,
then the pointer is put back where it was.

| Steps × ms, pause before, pause after | Landed |
| --- | --- |
| No pauses | 0 of 1, then one place over instead of several |
| 6 × 10, 80, 80 | 0 of 14 |
| 8 × 12, 60, 60 | 7 of 14 |
| 12 × 12, 60, 100 | 14 of 14, about 0.36 s each |

- The drop point that works is 2 pt inside the neighbour's edge, on the side wanted.
- With another process moving the pointer 120 times a second, 3 of 3 still landed.

## B. Accessibility follows the drag

During the drag an item's frame is given as two places in turn: under the pointer, and the
slot it would drop into. So a fixed pause isn't needed. Holding the button until the item is
read beside its neighbour, then letting go, landed every time: usually 100–250 ms, 555 ms at
most. Once, the item never left its place in 807 ms; letting go changed nothing, and it could
be tried again.

## C. What macOS does with the order

- It keeps the new order when the app quits and comes back, and has **one order for both
  displays**.
- The overflow of the notched display takes the **leftmost** items first. Hidden items
  gathered at the left end are the first ones macOS puts away by itself.
- Dragging on the display **without** focus works and leaves the front app alone, but that
  display's bar stays the active one until the person switches apps and clicks. So items are
  moved only on the bar with focus.
- With the overflow expanded, an item can be dragged across the notch (480 ms).

## D. Found while running the finished feature

- **The system's count of seconds since a mouse event is coarse.** While the pointer moved
  without a break it said 0.6–1.0 s. "Is the mouse still?" has to compare the pointer's place.
- **Some apps keep room around their icon.** Others' icons overlap by 2 pt; one app's stood
  6 pt from its neighbours. Guessing another display's positions by the kind of item was
  16 pt off, and taking the gaps from what was read on either bar was 1 pt off.
- **A hung app answers nothing, but its icon stays on the bar.** Accessibility then gives
  "cannot complete", while an app without items gives "no value". Only the second means the
  icon is gone.

## What it means

The engine can order real items (ENGINE D6 c, 4.9): no pictures, so no recording dot, and
menus open where the icon is. Nothing has to be saved except where a hidden item came from.
