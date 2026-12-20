# 023: minimising, a window that never takes the focus, and what the tiles are read from

2026-12-17, macOS 27.2.1, two displays, Stage Manager on. Phase 1 of the dock's plan, for [docs/DOCK.md](../docs/DOCK.md),
after [022](022-a-dock-of-our-own.md). Small Swift scripts with Accessibility and synthetic pointer and key events, run
while the Mac was idle. TextEdit was the other app. Everything prints counts.

## A. Minimising: a program can't, the person can, and the cause isn't found

022 E left open whether the hidden Dock or the other dock app stops a window minimising. Neither does: it fails without
them too. The owner's own click on a yellow button does minimise a window, with both in place.

| Other dock app | Real Dock | TextEdit | Way | Minimised |
| --- | --- | --- | --- | --- |
| quit | shown | in the background | `AXMinimized`, the yellow button's `AXPress` | no |
| quit | hidden, delay 1000 | in the background | the same two | no |
| running | hidden | in front, window on screen | `AXMinimized`, Minimize in the Window menu, ⌘M | no |
| quit | shown | in front, window on screen | `AXMinimized`, ⌘M as a real key | no |
| quit | hidden, delay 1000 | in front, window on screen | `AXMinimized`, ⌘M as a real key | no |
| running | hidden | Calculator, in front, on screen | `AXMinimized`, ⌘M as a real key, the yellow button's `AXPress` | no |

- Every Accessibility call returned success. `AXMinimized` reports as settable, and the yellow button as enabled.
- No minimised item ever appeared on the Dock's list.
- With TextEdit in front, Minimize in its Window menu was enabled, and ⌘M still did nothing.
- A real click on the yellow button wasn't made: another window was reported over it each time.
- **A window opened in the background isn't on screen** with Stage Manager on, and its Minimize is disabled. Opened in
  front, it is on screen and Minimize is enabled.
- Of the 4 running apps with a Window menu, Minimize was enabled in 1, the one in front.
- So it isn't TextEdit, and it isn't minimising itself. What fails is every means a program has, a synthetic ⌘M
  included, on apps the script opened.
- **Not tried:** Stage Manager off, which is a system setting. A hand's click on a window the script opened. A program
  minimising a window the person opened.
- So bringing minimised windows back, and what a Dock restart does to them, couldn't be tried at all.
- **Decided the same day: the dock leaves minimising out**, so the cause wasn't looked for further.
- Quitting the other dock app left auto-hide on and removed the delay: the real Dock came back, hiding at the edge.
- On 2026-12-18 the same app, quit the same way, left both: auto-hide on and the delay at 1000, so the real Dock
  stayed hidden with no dock app running. Whether that depends on the app's version or its own settings wasn't looked into.
- On 2026-12-19 it left both again. The other dock app has no Dock icon of its own (`LSUIElement`), and NSWorkspace's
  `didTerminateApplicationNotification` wasn't heard when it quit; a watch on `runningApplications` was. With that, the
  test copy took the real Dock about a second after the app quit and the delay was removed by hand, kept auto-hide on and
  no delay, and put that back when switched off (plan, Question 15).

## B. A window that never takes the focus

A borderless, non-activating panel in an app with the policy `.prohibited`, as `Tile` is.

- **Level 20**, the real Dock's own, puts it over the one ordinary window there was. Our bar's windows are at 24 to 26 and
  a menu at 101. Nothing else on screen was between 1 and 23.
- **The pointer**: entering, moving and leaving arrive with another app in front, with a tracking area that is always
  active. Nothing arrives while the pointer rests, so a rest is ours to time.
- **A left click** arrives as down and up. The front app didn't change, and we didn't become active.
- **A right click opens a menu**, a row lights under the pointer, and a click chooses it. The front app didn't change
  while the menu was open or after.
- **A drag**: 10 moves inside the panel and 10 outside it arrived, and the release outside was heard.
- **Once, the first press after the menu closed didn't arrive.** Without the menu step it did. Not understood.
- **The hotkey**: `RegisterEventHotKey` (in the SDK's `CarbonEvents.h`, available since 10.0) took ⌃⌥⌘D and fired once
  with another app in front. A watcher of all keys saw a plain key and didn't see this one, so it is swallowed.
- **Shared and exclusive** (2026-12-19). Two processes, with ⌃⌥⌘F19, a key nobody can press here: while one held it the
  ordinary way, the other was given it exclusively (status 0); while one held it exclusively, the other was refused
  exclusively (-9878, `eventHotKeyExistsErr`) and given it the ordinary way. So of the header's two notes, the function's
  is right: only an exclusive holder refuses an exclusive one. The other note says an exclusive holder silences the
  ordinary ones; that wasn't tried.
- **A key another app holds** (2026-12-19). In the test copy, ⌃⌥⌘D, held by us exclusively, put the dock away and back
  with another app in front and with Settings in front. Once we held ⌃⌥⌘J instead, ⌃⌥⌘D pressed while Settings waited
  for a key never reached it, and didn't move the dock: another app here holds ⌃⌥⌘D the ordinary way and took it. A
  recorder has to turn hotkeys off while it waits (`PushSymbolicHotKeyMode`).
- **What takes a click** (2026-12-19). Squares in panels like the dock's, over a window of our own to hear what went through,
  each clicked once: filled with black at alpha 0 the click went through; at 0.002, 0.004, 0.008, 0.02 and 0.05 it was
  taken; with macOS's glass behind, every one was taken, alpha 0 included. So the capsule takes clicks wherever it is drawn,
  and only what is fully clear lets them through.
- **SwiftUI is stricter about a control inside a window** (2026-12-20). A menu's own button at opacity 0.02, drawn over by one of
  ours, never got a click, though it was there and enabled; at 0.05 neither, at 0.2 the menu opened. Settings' menus in Liquid
  were dead for that. A `Menu` with a label of ours opens at every place on it.
- **Full screen**: with `.fullScreenAuxiliary` the panel shows over a full-screen app. Taking that behaviour away while
  it was there didn't remove it, so "only when asked" isn't settled.
- **Drops** weren't tried then. With a test window's own files (2026-12-20) a folder was pinned, a file moved into it, and one came
  out of its panel. A drag made by a script has to keep moving: held still, the dock heard of it only after it was let go.
- A script needs the app's own event loop for any of this: with a bare run loop, nothing arrived at all.

## C. What the tiles are read from

- **The pinned list is in the Dock's settings file**, `persistent-apps`: 11 apps, each with a bundle identifier, and 0
  folders. Finder and the Trash aren't in it.
- The Dock's list through Accessibility has 13 app items, each with a bundle identifier, read in 34 ms. It holds the
  pinned and the running ones without saying which is which, so it isn't the source for what is pinned.
- **Running apps**: 4 with a place in the Dock, none without a bundle identifier, of 111 processes. The Dock's list
  called 5 running; the one more wasn't looked into.
- **An app opening**, in ms after asking: in the running list 48, `willLaunch` 113, `didLaunch` 215,
  `isFinishedLaunching` 238, first window 332. Quitting: `didTerminate` after 64.
- **The File menu** was read in the background in 6 ms: 22 rows, New and Open Recent both found, the latter with 4
  named rows of which the last clears the menu.
- **Choosing New through Accessibility opened a window** without the app coming forward. It would be off screen, as in A.
- **The Trash isn't settled.** The script could list its folder, but under the terminal's permissions, not the app's.
  The Dock's Trash item has a title, a badge and a menu, and nothing that says full or empty.

## What it did to the Mac

The other dock app was quit and opened again twice. The real Dock restarted six times and was shown for about a minute
twice. TextEdit was opened nine times and quit each time; once it was full screen for six seconds, on purpose. A test
panel stood on the main display four times for under a minute. The pointer was moved and put back. One plain key, the
hotkey and ⌘M were sent as key presses. Afterwards the Dock's settings were the saved ones.
