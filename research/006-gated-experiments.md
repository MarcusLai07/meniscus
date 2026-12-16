# 006: experiments that needed a setting changed or Menubar quit

Date: 2026-12-13. macOS 27.2.1, same two displays as 005. Marcus approved this round.
Every setting was put back afterwards and checked. Tool: `lab` (`autohide`,
`autohidetiming`, `statusitem`, `overflow`), plus scratch scripts that drive System
Settings through Accessibility (not in the repo).

## A. Automatically hidden menu bar (`lab autohide`, `lab autohidetiming`)

Set through System Settings › Menu Bar › "Automatically hide and show the menu bar" →
Always (stored as `_HIHideMenuBar = 1`, `AppleMenuBarVisibleInFullscreen = 0`). Put back
to Never afterwards (`0` and `1`, as before).

- While the bar is hidden it is gone on **both** displays. **Our tiles stay floating at the
  top**, covers and backdrops alike, over the wallpaper and windows.
- When it slides in, items draw over our backdrop as usual.
- Accessibility does not change for the Clock: it reports `y 0` whether the bar is hidden or
  shown. (Other apps' items do go away while it is hidden: 008 B.)
  `NSScreen.visibleFrame` doesn't change either (top gap 0 on the external, 32 on the
  built-in).
- The signal is the Window Server's `Menubar` window: on screen only while the bar shows.
  Polled every 10 ms, it slides from `y -28` to `y 0` in about 150 ms, starting 153 ms
  after the pointer reaches the top edge. It slides back out in about 140 ms, starting
  about 100 ms after the pointer leaves.
- Each display reveals its own bar: only the external's bar window appeared while the
  pointer was on the external.

So with auto-hide on, Surface hides our tiles while the bar is away. During the slide it
offsets them by the bar window's `y`, read from the window list every frame, so they move
with the bar. The window list is cheap enough for a few hundred milliseconds at 100 Hz
(005 E). The engine can start that fast poll when the pointer nears the top edge.

## B. Stage Manager

Already on (`com.apple.WindowManager GloballyEnabled = 1`). Every experiment in 003–006
therefore ran with Stage Manager on, and none showed an effect from it. It wasn't turned
off and on, because that rearranges all of Marcus's windows.

## C. Per-app "Allow in the Menu Bar" (E2)

The supported switch is in System Settings › Menu Bar, one checkbox per app (22 rows,
including our test app "FluidProbe"). It stores `isAllowed` in Control Center's
`trackedApplications` table (003 I).

Test app: `com.marcuslai.fluidprobe`, an ad-hoc-signed `LSUIElement` bundle holding one
status item (`lab statusitem`). With Menubar running, its item never got a place on the bar
and wasn't in Accessibility or Menubar's reveal bar, so this ran with Menubar quit.

| Route | Stored value | Item |
| --- | --- | --- |
| Direct write of our entry through `defaults` (cfprefsd) | `false` | Still on the bar; System Settings still showed the switch on |
| System Settings switch off, pressed through Accessibility | `false` | Still on the bar after 3 s |
| Same, then the app relaunched from `/Applications` | `false` | Still appears |
| Same, then relaunched from the exact path the table stores (`~/Applications/FluidProbe.app/.../probe`) | `false` | Still appears |

So on this Mac, turning an app off **did not hide our test app's item**, either live or on
relaunch. Not tested, because each goes past what was approved: restarting MenuBarAgent,
switching off a real (properly signed) app, or a Developer ID-signed test app. Until one of
those is tried, D1 option (c) is not a working route.

Bookkeeping: the backup taken before any write had 28 entries. The live table had 22 when
the first write read it, and System Settings listed 22 apps before that write. The six
missing entries all belong to apps that are no longer installed (Thaw among them). Control
Center pruned them itself. Each write here changed only
our test app's `isAllowed`, and afterwards every remaining entry's flag matched the backup.
The test app bundles were removed.

## D. The system overflow with a full bar (`lab overflow`)

Menubar quit. That alone brings Apple's Now Playing, Wi-Fi and Focus items onto the bar,
which Menubar normally keeps off it. Focus moved to the notched built-in (bar: 645 pt
right of the notch).

- **Collapsed:** the indicator `menu-bar-overflow-indicator` is in Accessibility
  (MenuBarAgent, x -595 to -577, just right of the notch, drawn «). 13 items are listed;
  three apps' items are missing.
- **Accessibility press on the indicator** expands it within 0.5 s: it becomes
  `menu-bar-overflow-indicator-expanded` (drawn »), and the three missing items appear in
  Accessibility, **left of the notch** (x -959 to -844), beside the app menus.
- It stayed expanded for the 4 s observed (focus unchanged). A second press collapsed it,
  and the list went back to 13.
- Our level-26 cover over one revealed item (x -959 to -923) sat exactly on it.
- Focus was given back afterwards, and Menubar was relaunched. Its control items returned
  to the same places.

Seen on 2026-12-16, with menubar-fluid on the bar:

- The indicator's identifier changes within 0.1 s of a press; the icons take the half second.
- A real click elsewhere leaves it expanded (3 s watched).
- Another app coming to the front collapses it, and it is still collapsed on going back.
- With every switch of apps the indicator is **another element**, and the old one goes on answering as it
  was: read the bar afresh before trusting what it says.

So the engine can see everything by pressing the indicator. It reads positions while
expanded and puts the user's state back. Revealed items take space beside the app menus,
which is the LeftBar's zone, so the blocker solver (ENGINE 4.4) must treat expanded
overflow as a blocker. Not seen here: a front app with menus long enough to collide with
revealed items (003 M saw items drawn over that side).

## E. Side finding: what Menubar does today

With Menubar running, its hidden items (Wi-Fi, Sound, Focus, Now Playing and several
third-party items) and new items (our test app) are not in Accessibility at all, not just
moved. Its engine keeps them off the bar entirely. The clean-room engine cannot do that
(D1), so hidden items there are either covered, or left to the system overflow and
revealed by expanding it.
