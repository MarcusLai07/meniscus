# Workspaces: design

Status: written, and run on the real bar with two displays on 2026-12-16 (§3).

Chosen 2026-12-16: every desktop shows the icons of its apps, all the time, without numbers. New code and a new look;
Menubar's Workspaces was only a reference for what it does.

## 1. What it shows

- Each display's bar has that display's desktops, in their order, as tiles.
- A tile has the icons of the apps with a window there, up to five, in the order their windows were made, so they don't
  change places as you work. Windows in Stage Manager's strip count; minimised and hidden ones don't.
  Where a window fills the display the strip is put away past its edge, onto the next display if there is one. Its windows still
  belong to their own desktop ([research/015](../research/015-desktops.md)).
- A desktop with no windows is a dot. It can be clicked all the same.
- The one that shows is lit in the theme's accent. The light slides to a tile as soon as it is clicked.
- On a crowded bar tiles show fewer icons, then only dots, and then the widget waits for room (ENGINE 4.4). It goes before
  the microphone and camera lights and the music pill, which come and go without moving it.
- The strip has a home with room before it for the longest app name, so a tile stays under the pointer whatever app a
  desktop has in front.

## 2. Switching

A click presses the person's own "Switch to Desktop N" shortcut. Where that is off, as it is for most people, it goes one
desktop at a time with "Move left / right a space". A full-screen app has no number, so it is always reached that way. The
shortcuts are read each time and never changed. If both kinds are off, a click beeps.

A right-click has Mission Control, Hide Workspaces, Settings and Quit. Settings › Workspaces turns it on again
(`workspaces` in the preferences; on by default).

## 3. On the real bar

Run with real clicks on 2026-12-16, with Menubar quit.

- **The strip jumped.** Placed right after the menus each time, it went from x 643 to 406 and back with the app in front on
  each desktop. Keeping its last place wasn't enough: something that was in the way for a moment left it at 186, 406 and 482
  within minutes. It now has a home it comes back to, and copies of our own windows that the Dock draws while desktops slide
  don't count (ENGINE 4.4). It stood still through two desktops and back.
- **One tile for three desktops.** With the second screen unplugged, macOS's file went on naming the laptop's display by the one
  desktop it had before, and the widget showed every desktop as that one, its icons changing. The main display's desktops are
  now always the ones the file calls "Main", and which one shows is learned from the windows behind it (research/015).
- **Settings opened behind the front app.** macOS passes over the plain request for the front; the window now asks in the way
  that is granted.
- **Full screen:** a full-screen app gets a tile some seconds after it enters, lit, with its icon. Going from it to desktop 1
  and back worked; the way back was three steps and took about 3 s. Its tile is there as long as one of its
  windows is and isn't on another desktop now, so a hidden app keeps it. Before
  (until 2026-12-17) the tile stayed as a dot until macOS wrote its file, usually some seconds. But when an app ended in full
  screen the desktop stayed in the file for an hour, and the widget showed four desktops where there were three.
- **The second display** has its tile beside the menus while it is in use. While its bar shows an app whose menus were never
  read, there is none, as with every widget (ENGINE 4.4).
- **Cost:** 1.0% of one core at rest with the widget, 0.8% without.

Not tried: Stage Manager off, the strip of the second display put away, a second display with several desktops, the music pill beside it, a bar that hides itself, and
plugging the second screen in again while the app runs.

## 4. Parts

| Part | Where | Does |
| --- | --- | --- |
| `DesktopsFile`, `DesktopsState` | `BarModel/Desktops.swift` | What macOS's file says, put together with the windows on screen ([research/015](../research/015-desktops.md)). Pure, tested. |
| `DesktopRoute`, `DesktopStrip` | `BarModel/Desktops.swift` | The next shortcut on the way, and the tiles' sizes. Pure, tested. |
| `DesktopsWatch` | `Engine` | Reads on macOS's notices, when `WindowWatch` sees windows come, go or move (once a second at most), for some seconds after Mission Control closes, and every 30 s for the rest; presses the shortcuts. |
| `WorkspacesModel`, `WorkspacesView` | `App/Workspaces.swift` | One bar's tiles. |
| `WorkspacesAlone` | `App` | `--workspaces`: the tiles below the bar, beside another menu bar manager. |
