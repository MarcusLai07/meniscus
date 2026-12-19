# 022: hiding the real Dock, moving other apps' windows, and reading the Dock while it is hidden

2026-12-17, macOS 27.2.1, two displays (1920×1080 external as the main one, and the built-in), another dock app running that
keeps the real Dock hidden with auto-hide and a delay of 1000 s. Small Swift scripts using Accessibility, ScreenCaptureKit
and synthetic pointer events, run while the Mac was idle. TextEdit was the other app. Everything prints counts and sizes.
Only official means were used.

**Questions**, for [docs/DOCK.md](../docs/DOCK.md). Can the real Dock be hidden and brought back at will? Can a window of
another app be kept clear of a dock of ours? Can badges and an app's own Dock menu be read while the real Dock is hidden?
What do window pictures cost?

## A. Hiding the real Dock

- **Auto-hide with a delay of 1000 s keeps it away.** With the pointer held on the bottom edge for 4 s it didn't come up.
- **A changed delay counts only after the Dock restarts.** Written with `defaults write`, with or without posting
  `com.apple.dock.prefchanged`, it changed nothing in either direction: at delay 0 the Dock still stayed away, and after a
  restart at delay 0, writing 1000 again didn't stop it coming up.
- **A restart is quick.** The Dock was back and readable through Accessibility 170 to 235 ms after `killall Dock`, four
  times. The ordinary windows on screen were the same before and after, and the other dock app and Meniscus went on running.
- So turning a dock of ours on or off costs one restart of the real Dock each time. The setting stays written, so after a
  crash of ours the real Dock stays hidden until someone writes it back and restarts it.
- A hidden Dock that was restarted and never shown reports its list at (0, 0) with no size. Its items and their attributes
  read as before; only places are missing.

## B. Reading the Dock while it is hidden

- Its list reads through Accessibility as if it were shown: 15 items here, 13 apps, a separator and the Trash, 5 of them
  running.
- An app's item has `AXStatusLabel` (the badge), `AXIsApplicationRunning`, `AXURL`, `AXProgressValue` and
  `AXShownMenuUIElement`, and the actions `AXPress`, `AXShowMenu` and `AXShowExpose`.
- Reading every item's badge took 0.45 ms. Asking once a second costs nothing worth counting.
- **An app's own Dock menu can only be read by opening it for real.** `AXShowMenu` on a hidden item put the real menu on
  screen, near the middle of the display, with 23 rows: the app's own "New Document" and the standard Options, Show All
  Windows, Hide and Quit. `AXCancel` closed it. There's no way to read it unseen.

## C. Another app's window

- **Moving and resizing work, and are quick.** Setting `AXPosition` took 0.2 to 4 ms and `AXSize` 8 to 11 ms. The window
  ended exactly where asked. TextEdit stayed in the background.
- **The app tells us.** A watcher on the app gets `AXWindowMoved` and `AXWindowResized` within the same few ms, and
  `AXWindowCreated` about 100 ms after a window opens.
- **A drag says nothing when it ends.** A real drag by the title bar sent 8 moved notices on the way and none on letting
  go. The button's release has to be watched; the bar's observer already does that. Lifting the window clear afterwards
  took under 1 ms.
- **A zoomed window reaches the bottom edge** while the real Dock is hidden, so it would go under ours. Zooming sent 35
  resize notices over its animation, the first after about 350 ms. It would be seen to fill the screen and then settle.
- **The green button's `AXPress` is full screen, not zoom.** The zoom is its `AXZoomWindow` action. Found by accident: the
  first run put TextEdit in full screen for some seconds and took the focus.
- Watchers on all 5 apps with a place in the Dock were set up in 57 to 68 ms. Meniscus has none today.

## D. Pictures of a window

- One picture took 37 to 116 ms, the first the slowest, as in [009](009-capturing-the-bar.md).
- **A window that opened a second ago isn't in ScreenCaptureKit's list yet.** Two of TextEdit's windows were listed, neither
  of them the document. Six seconds later it was there.
- A hidden app's window was pictured with its content, in 55 ms.
- A script has to make an `NSApplication` before `SCContentFilter(desktopIndependentWindow:)`, or it crashes for want of a
  connection to the window server.

## E. Not settled: minimising

Minimising TextEdit's window through Accessibility, by `AXMinimized` and by pressing its yellow button, returned success
three times, and the window was never minimised. No minimised item appeared on the Dock. Setting `AXMinimized` back to false
brought TextEdit to the front. Whether that is the hidden Dock, the other dock app, or a window in a background app isn't
known. It wasn't tried by hand.

## Not tried

- A real badge: no item had one during the runs. Whether a watcher hears a badge change.
- Windows that resist: fixed sizes, apps without Accessibility, full screen, Stage Manager's strip, other desktops.
- What a Dock restart does to Mission Control, to desktops, and to windows that are minimised.
- The recording dot on macOS 27 for pictures of another app's window; 009's times are taken as they stand.
- Pictures of minimised windows and of windows on another desktop.
- Dropping a file on a window that never takes the focus.
- Any of it with no other dock app running, and the cost of the watchers over hours.

## What it did to the Mac

The real Dock restarted four times. TextEdit was opened five times in the background and quit each time; once it went full
screen for some seconds, and once a script crashed and left it open for under a minute. The pointer went to the bottom edge
of the main display about ten times and was put back. Afterwards the Dock's settings were the saved ones, and it stayed away
at the edge.
