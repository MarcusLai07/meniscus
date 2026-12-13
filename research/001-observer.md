# 001: what the menu bar shows (observer v0)

Date: 2026-12-13. macOS 27.2.1, MacBook with a notch, one display.
Tool: `swift run observe` (`--attrs` dumps every Accessibility attribute of each item).
Method: public APIs only (AppKit, CoreGraphics, Accessibility). Read-only; nothing
was moved, hidden or pressed. Third-party app names are left out of this note.

## What we saw

**Display.** 1470×956 pt at 2×. Bar window 33 pt tall; safe-area top 32 pt. The
notch is 179 pt wide, from x 645.5 to x 824.5. `NSStatusBar.system.thickness`
says 22 pt and is not the bar's real height. Don't use it.

**Windows near the top (CGWindowList).**
- A full-width, 33 pt window at layer 24 owned by the Window Server, named
  "Menubar": the system's bar background.
- Another app's overlay window (Menubar's own tint) at layer 24, 38 pt tall.
- A floating panel at layer 26 over the notch (another app's).
- Two 28 pt "StatusIndicator" windows at the top right at a very high layer: the
  privacy indicator dot.
- Status items themselves have **no windows** in this list.

**Status items (Accessibility, `AXExtrasMenuBar` of each app).** Every item shows
up with a real frame, in order, no Screen Recording needed for this path.
- Third-party items: role `AXMenuBarItem`, 24 pt tall at y 4.5, owned by their own
  app. Some have an identifier, some only a help string, none had a title.
- Apple's items come through the process `MenuBarAgent` as `AXGroup` /
  `AXHostingView`, 33 pt tall at y 0, each with one child. The child names the item:
  - `com.apple.menuextra.battery`, label "Battery", 26 pt wide
  - `com.apple.menuextra.controlcenter`, label "Control Center", 26 pt wide
  - `com.apple.menuextra.clock`, label "Clock", 114 pt wide
  Only these three were visible (the others are off in System Settings).

**The front app's menus.** `AXMenuBar` of the front app lists each menu with its
frame (neighbours overlap by 1 pt). The last one's `maxX` is where the menus end
(633 pt for an app with 11 menus).

## What it answers

- Spec §5 item 1 (list items, owner, bounds, order, live): **yes through
  Accessibility.** Not yet tested: items hidden by another manager, items behind the
  notch, several displays, and how fast the list changes after an item appears.
- Spec §5 item 4 (read where the app menus end, live): **yes**, per front app.
  Not yet tested: being told when it changes (AXObserver) instead of polling.
- Spec §5 item 7 (hide Apple's items): **not answered.** We now know their identifiers
  (`com.apple.menuextra.*`) and that they are hosted by `MenuBarAgent`. That only
  tells us what to try.

## Next experiments

1. Subscribe to `AXObserver` notifications on the menu bar and watch what fires
   when an app switches, an item appears and an item is removed.
2. Observe (don't change) what System Settings › Control Center shows for the
   Apple items, and read the matching preference domain without writing it.
3. Press the Clock item through Accessibility and see whether Notification Center
   opens, on a bar nothing covers. (Changes the screen, so ask first.)
