# The dock: design

Status: **approved 2026-12-17**, with all three questions below answered. The three experiments ran the same day
([research/022](../research/022-a-dock-of-our-own.md)). The first of its three releases came in 0.5.0
(2026-12-20), the second and third together in 0.6.0 (2026-12-20). The spec has it as [§2c](../SPEC.md).

**What and why.** Meniscus draws a dock of its own at the bottom of every display and hides the macOS Dock while it runs. You
run two dock apps today, and want only the parts of each you like, in one app. It works when you can
quit both for a week, with the real Dock hidden, and miss nothing you chose for the dock itself.

**What you chose.** From the pick-list and the looks:

- **Float**: one rounded capsule, lifted off the bottom edge, the same on every display.
- **Always shown**, with windows kept clear of it. Hidden until the pointer reaches the bottom edge is the other way.
- Pinned apps, then running apps that aren't pinned, then folders and the Trash.
- No magnification. The icon under the pointer lifts.
- Window previews when the pointer rests on an icon. Clicking the app in front hides it.
- Folders that do everything the other dock app's do. All six notices above the dock.
- Three settings: size, which way it hides, and the hotkey that hides and shows it.

**How.** A dock controller of its own beside the bar's, in the same process. Its rules live in the model code, where they are
tested, and it can also run alone, as the music and workspaces widgets can.

```
macOS                      the rules (tested)                  what you see
running apps, windows ──▶  which tiles, in what order   ──▶   the capsule on each display
badges on the real Dock    how big, shrink or scroll           previews · folders · notices
the pointer, full screen   shown or hidden                     Settings › Dock
your pinned list           where a window must move to  ──▶   other apps' windows, moved clear
```

**How it's proven**, by the three means this repo has: tests on the rules, the pictures of `--panels`, and a run on the real
screen, first alone with `--dock` and then in the whole app.

**What the experiments found.** "Always shown, with windows kept clear" can be done.

- Another app's window moves where we ask in a few milliseconds, and the app tells us when one moves, resizes or opens.
- A zoomed window fills the screen first and settles above the dock about half a second later. You'd see that.
- The real Dock stays away with auto-hide and a long delay, but only after it restarts, so turning the dock on or off
  restarts the real one each time. That takes a fifth of a second.
- Badges read from the hidden Dock at no cost.
- Minimising: your own click minimises a window, but nothing a program does would, and the cause wasn't found
  ([research/023](../research/023-a-dock-on-the-screen.md) A). **You decided on 2026-12-17 to leave minimising out**,
  so the dock does nothing about it.

**Verdict: Go.** The design is approved and can be planned. Building waits for one thing: the first
Liquid release, which the dock is drawn from ([THEMES](THEMES.md)).

## Answered 2026-12-17

**1. May I run the three experiments on this Mac?** Each changes something of yours for a few minutes and puts it back. I'd
run them only while the Mac is idle.

| Experiment | What it does to your Mac | What it tells us |
| --- | --- | --- |
| **Hiding the real Dock** | Changes the Dock's hide settings and restarts the Dock, several times. Saves your settings first and restores exactly those. | Which settings hide it for good, what a restart disturbs, where minimised windows go, and whether the bottom edge still calls it up. |
| **Keeping windows clear** | Opens TextEdit, moves and resizes its window, and quits it. | Whether another app's window can be moved reliably, how we learn that one was moved or zoomed under the dock, and what watching costs. |
| **Reading the real Dock** | Reads the hidden Dock's items through Accessibility, and opens one item's menu. Takes pictures of TextEdit's window. | Whether badges and an app's own Dock menu can be read while the Dock is hidden, and how often the recording dot lights for previews. |

- [x] **Yes, all three, while the Mac is idle** (my pick). The default you chose rests on the second one. *Run 2026-12-17.*
- [ ] Only the ones that change nothing: the third.
- [ ] No. Then "always shown" is built on what the documentation says, and tried on the real screen later.
- [ ] Other:

**2. Does the dock turn itself on after the update that brings it?** It hides your real Dock, which no update has done before.

- [x] **No. It's a switch in Settings › Dock, off until you turn it on** (my pick). The first time, it copies your pinned apps
      from the macOS Dock.
- [ ] Yes, on at once, as Liquid will be.
- [ ] Other:

**3. In how many releases?** It decides when your week without the other two can start.

- [x] **Three** (my pick). First the capsule, tiles, hiding, the menu, the Trash and the real Dock hidden. Then windows kept
      clear, previews and badges, which rest on the experiments. Then folders and notices. Faults on the real screen show
      earlier, and you'd still need another app for folders until the third.
- [ ] One, when all of it is ready. Nothing half there, and a long wait.
- [ ] Other:

Remarks:

---

<details>
<summary><b>Goals, and what this isn't</b></summary>

**Goals**

- You can quit both dock apps and keep the macOS Dock hidden.
- Everything you ticked for the dock itself: A1 to A4, A6 to A8, B1 to B6, C1, C2, C4, D1 and the hotkey from F2.
- It looks like Meniscus in every theme, built from the themes' shared parts.
- It costs little at rest: nothing redraws while nothing changes.

**Not part of this page.** Each is a page of its own, in this order:

1. Bar widgets that can live in the dock: music, Workspaces beside it, the Timeline beneath it. It needs a saved place for
   every widget, which the bar doesn't have today.
2. New widgets: E3 and E5 to E11, and an app switcher from B7.
3. Profiles, the AI assistant and hiding from screen sharing: F1, F3, F4. The first two go against the spec's "few settings,
   one process", so the spec is decided there.

Also out: the left, right and top edges; magnification; a dock beside the real one; a floating dock; minimised windows.

**What would make it a failure**

- The Mac left with no dock at all: ours gone and the real one still hidden.
- Your real Dock's settings not put back exactly as they were. It happened once with another dock app.
- A window that jumps while you are dragging it, or that we move and can't put back.
- A dock that redraws all the time, or lights the recording dot when you didn't point at anything.
- A click on the dock that goes to the window behind it, or the other way round.

</details>

<details>
<summary><b>Constraints from macOS and from the app as it is</b></summary>

- **The real Dock can't be quit.** It also draws Mission Control and the copies of windows that slide between desktops. It can
  only be hidden. Another dock app does that with auto-hide and a delay of 1000 seconds.
- **No app can shrink the screen for others.** With the real Dock hidden, macOS tells every app the screen reaches the bottom
  edge. "Kept clear" therefore means moving other apps' windows through Accessibility. Meniscus has never moved another
  app's window; today it only reads.
- **A preview picture lights the recording dot** for about 1.3 s each time ([research/009](../research/009-capturing-the-bar.md)).
  You chose previews on rest knowing that.
- **Badges exist only on the real Dock's items.** Nothing in Meniscus reads them yet.
- **Meniscus's own Timeline and music card** take the usable screen from macOS, so with the real Dock hidden they would run
  under ours. They have to be told about the dock.
- **One panel is open at a time**, and a click on any of our windows below the bar's level closes it. A dock click would
  close a bar panel today.
- **The bar's drawing hides everything while a bar slides away.** The dock must not be tied to that.
- **Our windows never take the focus**, and the app has no Dock icon of its own. Dropping a file on a tile and dragging tiles
  about have never been tried in such a window.
- The themes work is rewriting the shared drawing parts now, in the same three files a dock touches.
- macOS 15 is the oldest version it runs on. Accessibility is already required; Screen Recording is asked for only when
  previews are first used.

</details>

<details>
<summary><b>Approaches</b></summary>

| | What it is | For | Against |
| --- | --- | --- | --- |
| **A controller of its own** (my pick; you left the how to me) | Beside the bar's, in the same process, with its own windows on each display | It lives when a bar hides. It can run alone. Its rules are tested without macOS. | A second place that follows displays and themes. |
| Inside the bar's drawing code | The dock as one more piece of each bar | Least new code | It would vanish whenever a bar slides away, and that file is the busiest in the app. Ruled out. |
| A helper app | A second process that only draws the dock | A crash there can't take the bar down | The spec says one process. Two apps would share settings and permissions. Ruled out. |

</details>

<details>
<summary><b>What it does, part by part</b></summary>

Codes are the rows of the pick-list. G and C say whose version you ticked. "My call" marks what you didn't decide.

**Where it sits (A1 to A4)**

- Bottom edge, centred, on every connected display, with the same tiles on each.
- Float: a capsule about 68 pt high for 48 pt icons, lifted 10 pt off the edge. Sizes are from the draft; the real ones come
  from pictures. (My call.)
- The size setting scales icons, capsule and gaps together. When the tiles don't fit, they shrink to a smallest size and then
  scroll (C).
- While the dock is on, the macOS Dock is hidden. Its settings are saved before the first change and put back exactly when
  the dock is turned off, when Meniscus quits, and at the next launch after a crash. If our dock can't be drawn on a display,
  the real one is brought back. (My call.)
- **A Dock hidden already.** If the real Dock is already hidden by a long delay when the switch is turned on, another dock
  app hid it, and may have quit and left it so. Meniscus uses it as it is: it writes nothing, keeps nothing and puts
  nothing back, so it never fights that app. It never saves a hidden Dock as "how it was": a Dock you can use comes
  before an exact copy. (Yours, 2026-12-18: a dock app was seen to leave the Dock hidden when it quit.)
- "Copy the macOS Dock's apps again" adds the apps that are missing, at the end. It never removes or reorders. (My call.)

**Hiding (A6)**

- **Always shown** (default): the dock stays, and windows are kept clear of it (A7).
- **Hidden until the edge**: it slides up when the pointer reaches the bottom edge and away when the pointer leaves. Windows
  are left alone.
- It always hides while a full-screen app is in front, and comes up at the edge. (C's default, without a setting.)
- The hotkey puts the dock away and brings it back, and starts as ⌃⌥⌘D. It can be changed. Put away from
  "always shown", the dock is gone until the hotkey is pressed again: the edge doesn't call it up, and windows get their
  room back. In "hidden until the edge", the hotkey shows it until the next click elsewhere. After a relaunch it is back as
  the setting says. (My call.)
- **Something that needs you brings it up** (yours, 2026-12-25), also over a full-screen app or when the hotkey put it away: a question
  from Claude Code, a session of it that waits for you, or a reminder that comes due. Its widget has to be at the dock and allowed to
  open up. Its tile opens with a border round it; the card stays closed. The rest is my call:
  - It comes up once for each thing, on the display the pointer is on.
  - It goes 8 seconds after you are back at the Mac, or once what it came up for is dealt with. While nobody touches the Mac, or with
    the pointer on it, it stays. A click elsewhere puts it away, but not in its first 3 seconds, as that click was meant for
    something else. The hotkey puts it away at once.
  - A dock that is there anyway doesn't call: the border says it. An icon that Meniscus moves on the bar meanwhile counts as a touch.
  - A question left to Claude Code doesn't call again, and a session that has waited for an hour no longer counts.
  - "Come up when something needs you" turns it off. `DockCalls` (BarModel) has the rule.
- How long it waits and how tall the edge strip is are tuned once, with no settings. A "fade when a window
  overlaps" falls away, because windows are either kept clear or the dock is hidden.

**Windows kept clear (A7, C)**

- A window that is dragged, resized or zoomed so that it ends under the dock is moved or shortened to end above it, after
  you let go. Never during a drag.
- A window that an app opens or restores under the dock is moved up the same way; we hear of it about 100 ms after it
  opens. (My call.)
- A window that is already under the dock when the dock turns on is left until it next moves. (My call.)
- A window is under the dock only where the capsule is: beside it, a window may reach the bottom edge. One that was dragged there
  moves up as it is; one that was resized or zoomed keeps its top and is shortened. (My call.)
- A window that doesn't go where it was put, or that its app puts back within 3 s, is left there, and isn't asked again until
  it moves. (My call.)
- A window we shortened gets its height back when the dock goes away, by the hotkey, the switch or quitting, unless you
  have moved or resized it since. This is kept in memory only, so not after a crash. (My call.)
- Moving works (research/022 C). It needs a watcher on every app, which Meniscus doesn't have yet, and the mouse button's
  release, which the bar already watches. Not yet tried: windows of a fixed size, apps that don't answer Accessibility,
  Stage Manager. Such a window is left where it is.

**Tiles (B1, B2, B5)**

- Order: pinned apps, then running apps that aren't pinned, then folders and files, then the Trash.
- A running app has a glowing dot under it, and the app in front a short line, both in the theme's accent, as you have them
  in another dock app.
- Drag a tile to reorder it; drag an app onto the dock to pin it, off the dock to unpin. No spacers (C). Dragging is always
  on, without a switch. (My call.)
- A click opens or brings forward. A click on the app in front hides it.
- The icon under the pointer lifts a little, and its name shows above it.

**Badges (B3, G)**: the count on the real Dock's item is shown on ours, read once a second. Seen with a
test app's badge (2026-12-20). From a thousand it says "999+". An app folder adds up its apps' numbers, or shows a dot
when one of them has a badge that isn't a number. (My call.)

**Previews (B4, C)**

- When the pointer rests on a running app's tile, its windows appear above it as pictures, those on other desktops and
  hidden ones too, each with its name. A click goes to that window.
- Each picture has buttons for halves, corners and full size, which place the window. This is a small window manager
  from B7. There are nine: four halves, four corners and full size, all below the bar and, while the dock is always shown, above
  it. They place the window on the display it is on. (My call.)
- Nothing is pictured while the pointer only passes over the dock: the windows show after 0.45 s on a tile, and from then on
  each tile's at once. (My call.)
- A click on a window on another desktop goes to that desktop. When a window can't be told from another of the same name and
  place, its app comes forward. (My call.)
- Pinning a window as a tile of its own is left for later. (My call.)
- The first time, Meniscus asks for Screen Recording. Without it, the list shows names only.
- A window that opened seconds ago has no picture yet and shows by name (research/022 D).

**The right-click menu (B6, C)**

- New Window, on this desktop, and Open Recent, both taken from the app's own menus, which Meniscus already reads.
- The items an app adds to its own Dock menu are left out: they can only be read by opening the real menu on screen
  (research/022 B).
- Keep in Dock or Remove, Show in Finder, Change Icon. Open at Login is left out: turning it on for another app
  needs one more permission. (My call.)
- Hide, Quit, and Force Quit with Option held.
- New Message and browser-profile windows are made for particular apps and are left for later. (My call.)

**Folders (C1, C2)**

- An app folder is a group you make by dropping one app on another. A Finder folder or a file is pinned by dragging it in.
- A folder opens as a panel above its tile: a grid with search, sorting by name, kind, size and date, and a filter by kind.
  A Finder folder can be walked into, with the path shown, or opened in Finder.
- A folder has a colour and can have an icon of your choosing.
- An app dragged over another for a moment lights it up, and goes into a folder with it when let go; at a tile's edge it only moves
  between. Taking out the last app, or "Take Apps Out" from the folder's menu, ends the folder, and its apps go back on the dock.
  A running app keeps a tile of its own while it runs, as on the macOS Dock. (My call.)
- The search takes the keyboard as a folder opens, and Return opens the first one left. Folders come among the rest, as in
  Finder, and first when sorted by kind. A refused folder says so and still opens in Finder. (My call.)
- The dock's panel is its own. Opening it closes a bar panel, and the other way round. (My call.)

**Trash (C4)**: the last tile. It looks full or empty. A click opens it, the right-click menu empties it, and files dropped
on it go to the Trash.

**Drops** (my call, as the macOS Dock does): a file dropped on an app's tile opens in that app, on a Finder folder's tile
moves into it, and on the Trash goes to the Trash. Between the folders, right of the apps, a file or a folder is pinned, with a
line where it would go. A file moved into a folder never replaces one there: it gets a number, as Finder's copies do. From
another disk it is copied, and shows under its name only once it is whole. What couldn't be moved is said in a notice.

**Notices (D1, G)**: a small piece for about two seconds: the volume changing, a sound device connecting, the sound output
changing, Caps Lock, the input source, and the battery at 20%. They show on the display the pointer is on, the next one takes the
place of the last, and a device that connects and takes the sound is said once. macOS's own volume picture shows as before.

- **Whether, which and where** are in Settings › Dock (yours, 2026-12-25). Each kind has a switch, and with none on nothing is listened
  to. A file that couldn't be moved is always said, as nothing else would tell you.
- There are nine places: the corners, the middle of each side, and the middle of the screen. They start at the bottom, above the dock,
  or at the bottom edge while it is hidden. At the top they are under the menu bar. A press on a place shows one there.

**Permissions.** You said all those named in the pick-list are fine. Building it adds these, each asked by macOS the first
time and yours to answer:

- Finder, to see whether the Trash is full and to empty it. Refused, the Trash tile still opens and takes drops, and always
  looks the same.
- Your Downloads, Documents or Desktop folder, when one is pinned. Refused, that folder only opens in Finder.
- Devices are told from the sound system Meniscus already listens to, so Bluetooth isn't asked for. A device that plays no
  sound, like a mouse, gets no notice. (My call.)

**Motion (A8, G)**

- Everything moves with the app's one spring, and Reduce Motion is honoured. There's no switch for animations. (My call:
  the spec's "few settings".)
- An app that is opening bobs until it is ready.
- **Minimising is left out** (your decision, 2026-12-17). The dock shows no minimised windows and doesn't bring them
  back. A window you minimise yourself goes to the hidden macOS Dock, and comes back from the app's Window menu.

**Settings › Dock**: the switch, the size, which way it hides, the hotkey, whether it comes up when something needs you, the notices,
and "Copy the macOS Dock's apps again".

</details>

<details>
<summary><b>What is stored</b></summary>

All new, in the app's preferences beside the bar's, and all names and shapes are my calls.

| Key | Holds | For |
| --- | --- | --- |
| `dock` | on or off | The switch. Off until question 2 says otherwise. |
| `dockSize` | a number from small to large | The size setting |
| `dockHides` | yes or no | Hidden until the edge, or always shown |
| `dockHotkey` | a key and its modifiers | Hide and show |
| `dockComesUp` | yes or no, yes at first | Up when something needs you |
| `dockNotices`, `dockNoticesOff`, `dockNoticePlace` | yes or no, the kinds that are off, one of nine places | The notices |
| `dockItems` | the list below | What is pinned, in order |
| `dockSystem` | the macOS Dock's own hide settings as they were, and when they were saved | Putting the real Dock back exactly |

```mermaid
erDiagram
    DOCK_ITEMS ||--o{ ITEM : "in order"
    ITEM ||--o{ ITEM : "an app folder holds apps"
    ITEM {
        string kind "app, appFolder, folder or file"
        string app "bundle identifier, for an app"
        data place "bookmark, for a folder or file"
        string name "for an app folder"
        string colour "for a folder, optional"
        data icon "your own picture, optional"
    }
```

The Trash and the running apps aren't stored: the Trash is always last, and running apps come from macOS. Nothing of
another dock app's settings is read by the app. The first list is copied from the macOS Dock.

</details>

<details>
<summary><b>How it's tested</b></summary>

| Seam | Catches | Misses |
| --- | --- | --- |
| **The rules, in the model's tests** | Tile order; sizes, shrinking and scrolling for a display's width; shown or hidden for the pointer, full screen and the hotkey; where a window under the dock must go; the stored list read and written; the real Dock's settings saved and put back | Whether macOS does what the rules ask |
| **`--panels` pictures** | How the capsule, tiles, dots, badges, a preview, a folder and a notice look in every theme and colour set, to their edges | macOS's glass, motion, and anything that needs a pointer |
| **The real screen** | Hiding the real Dock, moving real windows, badges, previews, drops, two displays, full screen. First with `--dock` alone, then in the whole app. | Nothing, but it's slow and done by hand, so it comes last |

The stored list changes a format that doesn't exist yet, so there's no old format to read.

</details>

<details>
<summary><b>Left to the builder</b></summary>

- The names and files of the new code, and how the controller follows displays.
- Which window level the dock uses, so that it sits above ordinary windows and under the bar's panels.
- How the pointer's rest is timed, and the exact waits for hiding and showing.
- How the hotkey is registered.
- Try dropping a file on a tile in a window that never takes the focus early. If it can't work, say so before building
  folders and the Trash on it.

</details>

## Widgets at the dock

Status: **released 2026-12-21 as 0.7.0**. Shaped the same day on a canvas of three looks
(Widgets around the dock); you picked **A · Apart**, to keep the menu bar
from filling up and to have more to arrange at the dock, and asked to build it before writing more, as using it may say
otherwise.

**What it does.** Workspaces and Music can each sit in a capsule of their own beside the dock, as high as it and in its look,
and the Timeline in a tube beneath the whole row. Each is chosen per widget in Settings › Widgets, next to where it can be
already: Music *Off, Desktop, Menu bar, Dock*; Workspaces *Off, Menu bar, Dock*; Timeline *Off, Left edge, Right
edge, Under dock*. Music and Workspaces each choose a side, left or right; Workspaces starts on the left, Music on the right.

**Answered with the looks (2026-12-21).**

- They hide with the dock, by the hotkey, at the bottom edge or for a full-screen app. With the dock off they are where they
  would be without it: the song and the desktops on the bar, today at the left edge.
- Each display's dock has that display's desktops. Music is at the main display's only, as there is one player. The tube is
  under the dock of the display chosen for the Timeline, and only that dock rises over it.
- Without room, the widgets give way first: Music becomes its cover, with the song's progress round it, then the desktops
  become dots; only then do the icons get smaller. Past the smallest icons, the tiles scroll as before.

**How.** `Dock.row` (`BarModel/DockShelf.swift`) lays the row out from the dock's icon size `s`: a desktop is `s × 7/6` wide,
or `s / 2` as a dot; the song `s × 35/6`, or square as its cover; `s / 4` between pieces. The row is centred on the display
as it is with nothing opened up, so a widget that opens up moves only what is beyond it. A running app gets its tile once it has run for
2 seconds or been in front: many only look in for a moment, and each had moved the whole row out and back (2026-12-25).
The tube is 28 pt high, 8 pt off the edge and 10 pt under the row, so windows stop 122 pt above the edge with it and 86 without.
The pointer anywhere along the row keeps a hiding dock up. `DockShelf` (App) draws each piece in a window of its own at the
dock's level, which slides down with it. Clicking the song opens its player above its capsule; pointing at an event in the tube
shows it in a card above the row, and a click opens Calendar there.

**Left for later.** Two widgets on one side sit with the desktops nearer the dock; dragging one past the other is not built.
The song doesn't follow the main display when that changes while it plays.
