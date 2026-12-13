# 005: engine experiments, round 2

Date: 2026-12-13. macOS 27.2.1, Menubar running. Two displays: an external
2560 × 1440 (main, bar 30 pt) and the notched built-in 1470 × 956 to its left
(bar 33 pt). Tool: `lab` (see its header). Screenshots stayed in the session scratchpad.

## A. Which display Accessibility describes (`lab displays`)

Item frames from Accessibility belong to **the display that has focus**, not the main
display. With focus on the external, all 11 items were on the external's bar (Clock
x 2423–2537, y 0). With a window focused on the built-in, 9 of them were on the
built-in's bar (Clock x -138 to -24, y 163) and 2 still reported external positions.
The front app's menus moved with focus in the same way.

Both bars always draw the same items. The bar without focus is drawn dimmed. The
offsets from the right edge match: the Clock ends 23–24 pt from the edge on both, and
Menubar's control item starts 431 pt from the edge on both.

So the engine can read only one bar at a time. For the other bar it **infers positions as
the same distances from the right edge**. That inference breaks where the narrower bar
runs out of room (the notch, overflow). It is corrected the next time that display gets
focus.

## B. A tile that takes clicks itself (`lab clicktile [key | prohibited]`)

A level-26 tile over the Clock with `ignoresMouseEvents = false` receives
`mouseEntered`, `mouseDown`, `mouseUp` and `mouseExited`. The Clock under it gets nothing
(Notification Center did not open).

| Variant | Gets clicks | Focus moves to our app |
| --- | --- | --- |
| Accessory app, non-activating panel | yes | **yes** (the app menus would switch to ours) |
| Same, panel allowed to become key | yes | **yes** |
| App with activation policy `prohibited` (background only) | yes | **no** |

So the engine process must be background-only. It switches to `accessory` only while
showing a window that needs the keyboard (settings, search), then switches back.

## C. Pressing items and their menus (`lab menus`, `lab menucover`)

| Item | Press result | Opens | Close by second press | Focus |
| --- | --- | --- | --- | --- |
| Battery | 0 | Control Center layer-101 window, after 110 ms | yes, ~300 ms | unchanged |
| Control Center | 0 | Control Center layer-101 window, after 185 ms | yes, ~300 ms | unchanged |
| Third-party item (native menu) | -25204 after 1.5 s (blocks) | its menu, AX `MenuOpened` events | **no** | unchanged |

- A third-party item's menu runs a tracking loop in its own app. The press call blocks
  until the messaging timeout and reports failure, even though the menu opened. With
  `AXUIElementSetMessagingTimeout(item, 0.2)` it returns after 205 ms. The engine
  presses from a background queue and checks for the menu window instead of the result.
- Neither a second press nor `AXCancel` on the menu (which reports success) closes it.
  A real click outside the menu does. A click on **one of our own tiles** dismisses it
  cleanly (`lab menucover`), and focus doesn't move.
- **Correction to 003 N:** the covered run there was confounded. The menu from the plain
  run was still open. Redone properly here: with the item under our cover, the menu
  opened 63 ms after the press, **at the real item's position**. The conclusion of 003 N
  stands.
- Side effect: today's Menubar opens its own reveal bar on any click in an "empty" part
  of the bar, including clicks that land on our tiles. It watches clicks globally. This
  goes away when Menubar is replaced.
- Accessibility menu events (`AXMenuOpened`) arrive from the third-party app.
  Battery and Control Center send `AXWindowCreated` / `AXCreated` on the Control Center
  process and `AXUIElementDestroyed` on close. So the engine can learn when a menu opens
  and closes without polling.

## D. Tiles and Space changes (`lab relocate 0|1`)

On every Space change on either display, entering or leaving full screen, the system
moves **all** our tiles. They momentarily get frames near the middle of the main display.
Each tile then gets `NSWindow.didChangeScreenNotification`. Putting it back from that
handler holds: every tile was in place 3 s later, and the full-screen screenshots show
both tiles over the real items.

Timing: when entering full screen, the tile notifications and `activeSpaceDidChange` arrive
together, about 570 ms after the request. When leaving, the tile notifications arrive after
18–28 ms and `activeSpaceDidChange` about 550 ms later. So the engine re-places on the
tile's own notification, not on the Space notification.

## E. Costs (`lab cost`, `lab slowapps`)

| Operation | Cost |
| --- | --- |
| Full scan (63 apps asked, 15 items) | median 18 ms, but one pass took 1082 ms |
| Re-reading frames of known items (15) | median 8.5 ms |
| Window list, on screen only | 1.4 ms; 0.3 ms without desktop elements |
| `SCShareableContent` | 36 ms |
| Capture of the whole bar (5120 × 60 px) or one item | about 30 ms each (first 106 ms) |
| Live stream of the whole bar, up to 10 fps, 6 s | 0.3% of a core; frames only when pixels change |

The slow scan pass did not repeat: in `lab slowapps` no app took more than 32 ms over
12 passes. Scans therefore run off the main thread, with a short timeout per app.
Apps without an extras bar are skipped until they change.

For pictures of items, one capture of the whole bar, cut into items, costs the same as
one item. A low-rate stream of the bar is cheaper still, because it delivers only changes.

## F. The notch and the area below the bar (`lab notch`)

A tile across the notch (x -864 to -605, notch x -824 to -645) and a tile just below the
bar are both placed exactly as asked. The middle 179 pt is simply not visible. The engine
must split any drawing at the notch, but nothing stops it from placing windows there.
The area below the bar, for the reveal bar, has no restrictions.

## G. Mission Control (`lab mission`)

In Mission Control the real menu bar disappears and the Spaces strip ("Desktop 1, 2, 3")
takes its place. **Our tiles stay floating at the top, both the level-26 covers and the
level-24 backdrops**, over the Spaces strip. Mission Control opened and closed cleanly by
launching it twice.

No Space notification fires. The signal is the window list: WindowManager adds an
`ExposeShieldWindow` (layer 19, full display) on each display and a `Spaces Bar`
(layer 14). The Dock adds a full-screen layer-20 window. At 0.3–1.4 ms per window-list
read, a light poll (for example 5 Hz while idle) can hide our surfaces during Mission
Control.

## Still untested (each needs a setting changed or Menubar quit)

- Writing `isAllowed` for our own probe in Control Center's tracked-apps table (E2).
- The system overflow while our engine is running: needs a full bar, and Menubar
  quit, as in 003 M.
- "Automatically hide the menu bar": a System Settings change.
- Stage Manager: a System Settings change.
- Hiding Battery from the bar through System Settings (the supported route; 003 H showed
  the preferences flag alone does nothing live).
