# 008: Spaces, auto-hide, display changes and the lights, live

Date: 2026-12-15. macOS 27.2.1, the external (1920×1080, bar 30 pt) and the notched built-in
(1470×956, bar 33 pt). Menubar quit, Meniscus running, a test app with menus of its own.
The bar was filmed at 60 fps while the window list was read every 8 ms. Every setting was put
back afterwards and checked.

## A. Switching Spaces

- A switch between desktops takes about 0.9 s. For all of it the Window Server's bar windows
  slide sideways: one per Space, 1984 pt apart on a 1920 pt display, none at the display's own
  left edge until the slide lands. The other display's bar doesn't move.
- The system carries our windows along, and draws them on the arriving Space too (not with every way of
  switching: [024](024-a-see-through-bar-on-film.md) C). Moving or
  resizing one during the slide ties it to one Space, and it is missing from the other until
  the slide lands.
- The app that comes to the front is announced when the slide lands (Control-arrow), or before
  it starts when the switch comes from activating the app.
- Entering full screen slides the same way. The full-screen Space has no bar at first: it
  slides down about 0.2 s after landing, when bars stay visible in full screen.

## B. Items come and go with the bar

- **While a bar is hidden, only Apple's items exist.** With the external's bar auto-hidden,
  Accessibility listed 7 items there; with it showing, 16. The other apps have no extras bar
  (`kAXErrorNoValue`) until it shows. 006 A looked only at the Clock, which stays.
- Opening a full-screen Space takes one or more apps' items away for a moment in the same way,
  in 3 of 3 tries. A read in that moment misses them.

## C. Auto-hide

- The setting is `_HIHideMenuBar` and `AppleMenuBarVisibleInFullscreen` in the global domain
  (booleans) and `AutoHideMenuBarOption` in Control Center's (0 Always, 3 Never, 2 used here
  for In Full Screen Only). Posting `AppleInterfaceMenuBarHidingChangedNotification` applies the
  first at once. An app reads the full-screen one when it launches.
- The bar slides away about 100 ms after the pointer leaves it, also into one of our panels.
  It stays while a menu is open, ours included, and slides in by itself when an item's menu is
  opened by press.

## D. Display changes

Done with app-only display configurations, which revert when the tool exits: the built-in
mirroring the external (one display fewer), the external mirroring the built-in (the notched
display becomes the main one), and the external at 1600×900. Screens, bar windows and item
positions all followed. No other app's window moved.

## E. Microphone and camera

The "running somewhere" flags followed the built-in microphone and a photo app's camera, both
ways. Playing sound didn't set the microphone's. All 6 audio devices here are input-only or
output-only; one that is both (some USB headsets) has a single flag, so playing sound through
it would probably read as microphone use. Not tested.
