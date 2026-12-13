# 002: what the menu bar tells us as it changes (watch v0)

Date: 2026-12-13. macOS 27.2.1, one notched display, five apps with status items.
Tool: `swift run watch [seconds]`. Read-only: it subscribes to Accessibility
notifications and polls; it presses and moves nothing. Third-party app names are
left out.

Test: 40 s run; apps already running were brought to the front in turn (3 s apart):
A, B, C, A, B, C, then the app we work in. No item was added or removed.

## What we saw

**Subscriptions.**
- The app element and its extras bar accept `AXCreated`, `AXUIElementDestroyed`
  and `AXLayoutChanged`.
- An item (`AXMenuBarItem`) refuses `AXMoved`, `AXResized`, `AXValueChanged`,
  `AXTitleChanged` and `AXUIElementDestroyed` with `-25207` (unsupported), for every
  third-party item, including the ones that drew a new picture. There is no
  per-item "moved" event.
- Apple's items (hosted by `MenuBarAgent`) were not subscribed to individually.

**Item identity.** One app's item element was destroyed and recreated every 60 s
(at 9.5 s and 69.5 s of a 120 s run), probably when its text refreshes. An element
is not a stable identity for an item.

**App switches.**
- `NSWorkspace.didActivateApplicationNotification` fired for every switch (7 of 7),
  within a polling interval of a 100 ms front-app poll.
- Reading the new front app's menus' end *at the moment of the notification*:
  - 5 of 7 reads were already final;
  - 2 of 7 were 5 pt off and settled to the final value **61 ms and 107 ms** later
    (477 → 472, 401 → 396);
  - nothing changed after the first 110 ms in any of the 1-second windows.
- So the 400 ms wait in menubar's LeftBar is longer than needed here. A read at
  once plus one more at about 150 ms would have been enough in this sample (n = 7;
  not a proof).
- Switching apps produced `AXCreated` of windows (small window-like elements) and
  `AXUIElementDestroyed` on the app elements we watch, which is noise for our
  purpose. No `AXLayoutChanged` came from the extras bars.

## What it answers

- Spec §5 item 4 (read where the app menus end, live): **yes**, and quickly: use the
  activation notification, read at once, read again at about 150 ms. A true "menus
  changed" event for the front app wasn't seen; menus that change while an app
  stays in front (a menu appearing or disappearing) are untested.
- Spec §5 item 1 (list items live): the list is readable at any time, but **we can't
  be told when one item moves.** Item changes will have to be detected by re-reading
  frames when something else signals (activation, `AXCreated`/`Destroyed` on an
  extras bar, display changes) and on a slow timer.

## Not answered, next

1. What happens on an item being added or removed (does the extras bar fire `AXCreated`
   or `AXLayoutChanged`? do other items shift, and how quickly)? Needs a test status
   item, which touches the live bar, so ask first and expect the current Menubar to
   notice it.
2. Do `AXLayoutChanged` or other events fire while the front app's menus change in
   place (for example a menu bar item appearing in an app that stays in front)?
3. Menu extents on a second display.
