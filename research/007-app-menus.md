# 007: the app menus behind our cover (E12)

Date: 2026-12-14. macOS 27.2.1. The first run had only a 1920×1080 external (lid closed);
the later runs had the 2560×1440 external with the built-in beside it. Menubar was running
throughout. Tool: `lab appmenus [STEP] [only]`, which starts its own test app
(`lab menutarget`) so that no real app's menus were opened or chosen.

Setup: the test app is a plain AppKit app in front, with the menus lab, File, Edit, View
and Help. Every entry prints `ACTION <title>`, and File › Ping A has the shortcut ⇧⌘K.
The experiment's process is background-only. As the "⋯" button would, it covers the titles
from the app's own menu to Help with a tile at level 26 that takes clicks, and leaves the
Apple menu showing. Keys were posted only while the test app was in front, and Escape
never.

## A. Reading the menus

- The whole tree reads through Accessibility while the menus are closed: titles, entries,
  separators, submenus, and each entry's shortcut (`AXMenuItemCmdChar` and
  `AXMenuItemCmdModifiers`).
- Cost of a whole tree, with the first read slower than the next:

| App | Titles | Elements | Read |
| --- | --- | --- | --- |
| Test app (in front) | 6 | 118 | 40–186 ms |
| Finder (not in front) | 8 | 339 | 59–298 ms |
| The app in front before the test | 11 | 463 | 104–274 ms |

- The tree includes the Apple menu as its first title, and the entries AppKit adds by
  itself: Writing Tools, AutoFill, Start Dictation, Emoji & Symbols, Enter Full Screen.

## B. Opening a menu by press, under the cover

- A press on a title opens its menu in 79–112 ms, at its real place under the title. The
  menu draws over our cover.
- The press returned success at once. Unlike a status item's press (005 C), it didn't
  wait for its timeout.
- For a menu, the window list's frame includes about 75 pt of margin on each side. With
  the File title at x 83, the window was x 3–284, and the menu itself was drawn at about
  x 78–210.

## C. The keyboard in an open menu

- **Right** moved to the Edit menu, whose window moved under the Edit title.
- **Down, Return** chose "Edit One", and the menu closed.

## D. Closing an open menu

| How | Result |
| --- | --- |
| `AXCancel` on the title | Closed after 263 ms |
| A second press on the title | Closed after 25 ms |
| A click on our cover | Closed after 217 ms. The cover got the click, and the title beneath didn't |

App menus close every way tried. A status item's menu closes only with the click (005 C).

## E. Choosing without opening, and shortcuts

- A press on a closed menu's entry (File › Ping B) ran its action. No menu window showed
  at any point.
- ⇧⌘K under the cover ran Ping A. Our tiles never get keys.

## F. The Help menu's search field

- A press on Help opens it with its search field already focused (`AXFocused` 1).
- **Typed text** (posted text events) reached the field 3 times out of 4. The one failure
  came 1.3 s after the posted ⇧⌘K. Real key presses worked then.
- **Setting the field's value through Accessibility** ran the search too, listing "Menu
  Items" (Ping A, B, C) and "Help Topics". The menu grew from 219 to 392 pt tall.
- The results aren't in the Help menu's Accessibility children, which stay the field and
  the app's own entry.
- Once, a press on Help 0 ms after the posted shortcut showed the File menu instead
  (File's frame and entries). With a 1.3 s gap, Help opened every time. Treat a press
  right after a shortcut as unreliable.

## G. A menu of our own, from the background-only process

The menu is an `NSMenu` mirroring the tree: one submenu per title, and each entry presses
the real entry through Accessibility. It popped up from the cover.

- It showed below the cover.
- **It took the keyboard**, although our process is never active. Down, Down, Right,
  Down, Return chose "Ping B", and the press of the real entry ran the test app's action.
- While it is open, AppKit's menu tracking holds the main thread. Work queued with
  `DispatchQueue.main`, sync or async, doesn't run until it closes, and the first run hung
  on exactly that. Work during the menu has to stay off the main thread. To close it from
  elsewhere, use `cancelTracking()` sent through `CFRunLoopPerformBlock` in the common
  modes.

## H. The Apple menu and keyboard access to the bar

- A press on the first title opens the Apple menu, owned by the front app's process. A
  click on our cover closes it.
- **Control-F2** ("Move focus to the menu bar", on by default) works only when the event
  carries the fn flag, as a real keyboard's F2 does.
  - Accessibility then marks "Apple" selected (`AXSelected`), and Down opens its menu.
  - Right would move the highlight onto titles under our cover. The highlight would be
    hidden there, but `AXSelected` still says which title has it, and the menus still
    open below the cover, where they show.

## I. Not run at first

How the cover meets expanded overflow, which draws hidden items left of the notch beside
the app menus (006 D). That needs a full bar on the notched display, which means quitting
Menubar, and for the first run the built-in wasn't connected. Tried in K.

## J. Reading one menu at a time (2026-12-15)

While writing the "⋯" menu, `menubar-fluid --menus` read the menus of Finder and of an
Electron app, neither in front (the screen was locked). Read-only.

- **Cost:** titles in 14–36 ms for 8 (one call each for title, position and size).
  A menu's entries, one call per entry with `AXUIElementCopyMultipleAttributeValues`, took
  0–5 ms a menu, for up to 41 entries.
- **Enabled states are stale while a menu is closed.** Finder reported 35 of its 39 File
  entries disabled. Apps check their entries when a menu opens, so a closed menu says what
  was true the last time.
- **The Help menu's search field isn't there while Help is closed.** Finder's closed Help
  menu had 2 entries and no field. Nothing else marks the Help title: Finder's and the
  Electron app's last two titles had the same attributes and actions.
- **Alternates aren't marked.** They are listed as entries of their own, with no attribute
  that says so. Their modifier mask is there even without a key: Finder's "Always Open
  With" has no key and Option. In Finder's File menu, entries with the same key and another
  mask were sometimes alternates ("Close All", ⌥⌘W after "Close Window", ⌘W) and sometimes
  entries of their own ("New Folder with Selection", ⌃⌘N after "New Folder", ⇧⌘N).
  Entries with the same title ("Eject" three times) were alternates.
- **Custom views** show up as entries without a role we can show: Finder's tag row in File
  is a radio group, buttons and an image.

## K. Live, with the cover built (2026-12-15)

Menubar quit, menubar-fluid running, focus on the notched bar, its overflow collapsed.

- **Expanded overflow:** a click on the indicator drew 8 items left of the notch, from
  x 2220, and the cover's right edge went from 2565 (the notch) to 2220 once a scan saw
  them. Nothing overlapped after that. Collapsing it put the cover back.
- **Reading a closed menu's entries wakes its app's menu code.** A test app's menu delegate
  got `menuWillOpen` and `menuDidClose` when its children were read, with no menu on
  screen. So reading one menu when it is shown (J) is also the more polite way.
- **Two bars in one read:** right after focus moved between displays, the Apple menu's
  frame was still on the old bar while the other titles were on the new one.

## What it means

- **Both ways of opening the menus work** from a background-only cover: pressing the real
  titles (they open under their hidden titles), and a menu of our own built from the tree
  (it opens under our button and presses the real entries).
- **Shortcuts are untouched**, and so is keyboard access to the bar. `AXSelected` lets the
  cover follow the highlight.
- **Help search works in the real Help menu**, opened by press. Our own menu could instead
  search the tree we already read.
- The tree costs up to about 0.3 s, so it is read off the main thread and kept per app.
  Read one menu at a time, it is fast enough to read when shown (J).
- Our menu can't trust enabled states from a closed menu, or find Help by its search field
  (J).
- No code of ours may wait on the main thread while one of our menus is open.
