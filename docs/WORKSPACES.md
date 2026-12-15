# Workspaces: design

Status: written, and tried beside Menubar on two displays. Not yet run on the real bar.

Chosen 2026-12-16: every desktop shows the icons of its apps, all the time, without numbers. New code and a new look;
Menubar's Workspaces was only a reference for what it does.

## 1. What it shows

- Each display's bar has that display's desktops, in their order, as tiles.
- A tile has the icons of the apps with a window there, up to five, in the order their windows were made, so they don't
  change places as you work. Windows in Stage Manager's strip count; minimised and hidden ones don't.
- A desktop with no windows is a dot. It can be clicked all the same.
- The one that shows is lit in the theme's accent. The light slides to a tile as soon as it is clicked.
- On a crowded bar tiles show fewer icons, then only dots, and then the widget waits for room (ENGINE 4.4). It goes after
  the microphone and camera lights and before the music pill.

## 2. Switching

A click presses the person's own "Switch to Desktop N" shortcut. Where that is off, as it is for most people, it goes one
desktop at a time with "Move left / right a space". A full-screen app has no number, so it is always reached that way. The
shortcuts are read each time and never changed. If both kinds are off, a click beeps.

A right-click has Mission Control, Hide Workspaces, Settings and Quit. Settings › Workspaces turns it on again
(`workspaces` in the preferences; on by default).

## 3. Parts

| Part | Where | Does |
| --- | --- | --- |
| `DesktopsFile`, `DesktopsState` | `BarModel/Desktops.swift` | What macOS's file says, put together with the windows on screen ([research/015](../research/015-desktops.md)). Pure, tested. |
| `DesktopRoute`, `DesktopStrip` | `BarModel/Desktops.swift` | The next shortcut on the way, and the tiles' sizes. Pure, tested. |
| `DesktopsWatch` | `Engine` | Reads on macOS's notices, and every 3 s for what has none; presses the shortcuts. |
| `WorkspacesModel`, `WorkspacesView` | `App/Workspaces.swift` | One bar's tiles. |
| `WorkspacesAlone` | `App` | `--workspaces`: the tiles below the bar, beside another menu bar manager. |
