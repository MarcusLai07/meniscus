# Engine design (draft)

Status: draft for Marcus to react to. Everything here is built on what the
research notes in [research/](../research/) showed on macOS 27.2.1, or is marked
**proposal**. Nothing is built yet beyond the tools in `Sources/`.

Clean-room rule: this design uses only Accessibility, public AppKit and
ScreenCaptureKit behaviour, and what the experiments observed. It does not use
PlatformRuntimeKit or anything learned from it (see the README).

## 1. What the engine is for

Three jobs, in this order of importance:

1. **Know the bar.** Which items are on each display, who owns them, where they are,
   how much room is left, and where the app menus end, all live.
2. **Present the bar** the way Marcus wants: themed, with the status pill, a
   reveal bar below, widgets that move out of the way, and one fluid motion language.
3. **Act on the real bar** when he interacts with our version of it: open menus,
   open Notification Center, expand or collapse the system's overflow.

It is not a hider in the Thaw sense. How "hide" works is decision D1 below.

## 2. What the research gives us

| Capability | Evidence | Status |
| --- | --- | --- |
| List items with owner, frame, order | 001: Accessibility `AXExtrasMenuBar` per app | Works |
| Identify Apple's Battery, Control Center, Clock | 001: `com.apple.menuextra.*`, hosted by MenuBarAgent | Works |
| Where the app menus end | 001, 002: `AXMenuBar` of the front app; read at once and again at ~150 ms | Works |
| Which display the frames describe | 005 A: the display with focus only | **One bar at a time.** Infer the others |
| Per-item change events | 002: items refuse move/resize/value/title/destroy | **No.** Re-read on signals and a timer |
| Stable item identity | 002: one app recreated its item every 60 s | Match by owner + identifier, not element |
| Scan cost | 005 E: full scan ~18 ms, rare 1 s outlier; known frames 8.5 ms | Off the main thread |
| Bar capacity and overflow | 003 M, 006 D: ~645 pt right of the notch; extras collapse behind a « indicator, which is in Accessibility | Hard limit |
| Items in overflow | 006 D: an Accessibility press on the indicator expands it in 0.5 s; the hidden items then appear in Accessibility, left of the notch; a second press collapses it | Readable by expanding |
| Auto-hidden bar | 006 A: our tiles stay floating while the bar is away; the Window Server bar window gives position each frame | Hide and slide with it |
| Draw behind real items | 004: level 24 | Works |
| Draw over real items | 003 B, 004: level 25 or 26, click-through possible | Works |
| Take clicks and hover on our tiles | 005 B | Works; **the app must be background-only** or it takes focus |
| Tiles across a Space change | 003 R, 005 D: the system moves them; re-placing on the tile's notification holds | Works |
| Tiles in Mission Control | 005 G: they stay floating over the Spaces strip | Hide them; detect via the window list |
| Draw at the notch, below the bar | 005 F: placed exactly as asked | Works (notch area is invisible) |
| Open an item's menu | 003 N, 005 C: Accessibility press, no pointer move, works under a cover | Works; menu opens **at the real item** |
| Know a menu opened/closed | 005 C: `AXMenuOpened` (third-party), `AXWindowCreated`/`AXUIElementDestroyed` (Control Center) | Works |
| Close a third-party menu | 005 C: press and `AXCancel` don't; a click on our own tile does | Works |
| Picture of a covered item | 003 P, 005 E: ScreenCaptureKit excluding our windows; ~30 ms a capture, a stream ~0.3% CPU | Works |
| Open Notification Center | 003 C: forwarded real click; Accessibility press does not | Works |
| Open Battery and Control Center | 005 C: Accessibility press, 110–185 ms; a second press closes | Works |
| Battery draw | 003 E, L: IORegistry/IOPS, refreshes about once a minute | History is ours to record |
| Hide an Apple item | 003 H: `VisibleCC` flag did nothing live | Open (cover instead) |
| Per-app allowed table | 003 I, 006 C: switch in System Settings › Menu Bar; stored as `isAllowed` | Writable both ways, but **no effect** on our test app's item |

## 3. Architecture

One process, one observable store. Swift package, small targets, pure code kept apart
from code that touches the system.

```text
        Widgets / Pill data   (battery, calendar, controls, Encore, ...)
                   │
 Surface  ◀──  Arrangement  ◀──  BarModel (snapshots)  ◀──  Observer ◀── Accessibility, window list, NSWorkspace, displays
 (windows)      (pure planner)        ▲                        (impure)
     │                                │
     └────────▶  Actuator  ───────────┘  (menus, overflow, NC)  ──▶  real bar
```

| Target | Pure? | Holds |
| --- | --- | --- |
| `FluidAX` (exists) | no | Accessibility helpers |
| `BarModel` | yes | `Display`, `Item`, `ItemID`, `BarSnapshot`, `Capacity`, `Zone`; no AppKit |
| `Observer` | no | Scans, signals, produces a stream of `BarSnapshot`, one per display |
| `Identity` | yes | Matches items between snapshots, assigns stable `ItemID`s |
| `Layout` | yes | Infers positions on displays without focus (005 A) |
| `Arrangement` | yes | The user's wishes (sections, order, theme) and the planner: snapshots + wishes → a `Plan` |
| `Surface` | no | Tiles per display: backdrop, covers, reveal bar, widget zone; animation; re-placing |
| `Actuator` | no | Opening and closing menus, overflow, Notification Center, pointer save/restore |
| `Capture` (stage 3) | no | ScreenCaptureKit pictures of items for drawn copies |
| `Providers` | no | Battery recorder, calendar, controls, widgets |

Rules, taken from what Thaw's own docs admit went wrong: pure planners never call
adapters or read global state; managers take their dependencies, not a god object;
every system write goes through `Actuator`, which can be switched to dry-run.

**The process is background-only** (activation policy `prohibited`, 005 B). Otherwise a
click on any tile makes it the front app, and the bar would show our menus instead of the
user's app. It switches to `accessory` only while a window that needs typing is open
(settings, search), then switches back.

### 3.1 Data model (proposal)

```swift
struct ItemID: Hashable { var owner: String        // bundle id
                          var key: String }        // AX identifier, else "#<ordinal in app>"
struct Item { var id: ItemID; var pid: pid_t; var title: String
              var frame: CGRect                    // screen, top-left origin
              var source: Source                   // .read (focused display) | .inferred
              var kind: Kind                       // .apple(name) | .thirdParty | .ours
              var visibility: Visibility }         // .onBar | .overflow(known) | .unknown
struct BarSnapshot { var time: Date; var display: DisplayInfo; var focused: Bool
                     var items: [Item]             // sorted by frame.minX
                     var menusEnd: CGFloat?        // front app's menus
                     var overflow: OverflowState   // .none | .collapsed | .expanded
                     var capacity: CGFloat; var used: CGFloat
                     var notch: ClosedRange<CGFloat>?; var indicatorDot: CGRect? }
```

## 4. Mechanisms

### 4.1 Observation

- **One bar at a time.** Accessibility reports positions for the display that has focus
  (005 A). For the others, `Layout` infers positions as the same distances from the right
  edge, which matched exactly on both displays. It marks them `.inferred`, and they are
  corrected when that display next gets focus. Where a narrower bar runs out of room (the
  notch, overflow), inferred positions are unreliable, and Surface draws nothing it can't
  trust there.
- **Signals** (re-read at once and again at ~150 ms where menus matter): app
  activation, focus moving to another display, active Space change, screen parameter
  change, `AXCreated` or `AXUIElementDestroyed` on an app or its extras bar, app launch
  and quit.
- **Timers:** re-read known frames (8.5 ms) about every 2 s, because items give no move
  events. A full scan (about 18 ms) runs less often and after app launches. Both run off
  the main thread with a short timeout per app, because one pass in 15 took a second
  (005 E). Run faster (about 100 ms) only while something animates or the user interacts.
- **Window list poll** (0.3 ms a read, 005 E), a few times a second: Mission Control
  (`ExposeShieldWindow` from WindowManager), open menus of items, the recording dot, and
  with auto-hide on, the Window Server `Menubar` window (on screen only while the bar
  shows; 100 Hz while it slides, 006 A).
- **Identity:** key by owner and AX identifier; where there is no identifier, by
  ordinal among that owner's items, kept stable by frame order. Recreated elements
  (seen at 60 s) must keep their `ItemID`.
- **Overflow:** detect the indicator (`menu-bar-overflow-indicator` and `-expanded`
  from MenuBarAgent). While collapsed, items behind it are unknown; the snapshot says so
  instead of pretending the list is complete. A press on the indicator reveals them in
  Accessibility, left of the notch (006 D).
- **Capacity:** right area (notch edge to the screen edge) minus reserved space for the
  recording dot (28 pt at the far right, drawn above everything).

### 4.2 Two drawing layers

From 004:

- **Backdrop, level 24:** the theme. Rounded pills, gaps and colours behind the real
  items. Real items are untouched and keep their places.
- **Cover, level 25 or 26:** tiles that hide what is underneath: the status pill over
  Battery, Control Center and Clock; later drawn copies of third-party items.

Surface builds the bar from **small tiles, not one full-width window**, so gaps are
real bar and "never lose an item" has a natural fallback: wherever we have not drawn
something trustworthy, the real item shows.

Surface also owns three housekeeping rules from the experiments:

- **Re-place on `NSWindow.didChangeScreenNotification`.** Every Space change moves all
  our tiles; putting each back from its own notification holds, and comes ~0.5 s sooner
  than `activeSpaceDidChange` (005 D).
- **Hide during Mission Control.** Our tiles otherwise float over the Spaces strip (005 G).
- **Split at the notch.** Windows can be placed across it, but the middle is invisible
  (005 F).
- **Follow an auto-hiding bar.** Hide tiles while the bar is away, and during the 150 ms
  slide offset them by the bar window's `y` (006 A).

### 4.3 The status pill

A cover tile over Battery, Control Center and Clock (their frames are known live),
drawn as one piece, which takes clicks and hover itself (005 B). Battery and Clock
expand in place (calendar, consumption curve). Control Center's controls are ours (Wi-Fi
power, volume settable, Bluetooth state, brightness via a private framework; Focus and
now-playing unsolved, see 003 E and L).

Falling back to the real thing is always possible: Battery and Control Center open with an
Accessibility press and close with a second one (005 C). Notification Center opens with a
forwarded real click on the Clock (003 C), with the pointer saved and restored. The pill
reads the Clock's frame at click time, not a fixed spot. Battery history is recorded by
us, one point a minute at best (003 L).

### 4.4 Widgets that move out of the way (the LeftBar rule)

A pure solver: given the zones a widget may use and a list of **blockers** (front
app's menus end, notch, expanded overflow drawing over the left side, recording dot,
and the right-side items), choose the nearest free gap and animate to it. Inputs are
live from the observer, with the 150 ms re-read after switches, instead of a fixed
distance and a 400 ms wait. On a display without focus the blockers are inferred (4.1).

### 4.5 Motion

One shared spring for every change of position, size, opacity and theme. Tiles
animate between plans; nothing jumps. Surface owns animation, and the planner only says
where things should end up.

### 4.6 Acting on the real bar

- `Actuator.open(item)`: an Accessibility press from a background queue, with a 0.2 s
  messaging timeout. A third-party press blocks until the timeout and reports failure even
  when the menu opened (005 C), so success is judged by the menu appearing: `AXMenuOpened`
  or a new layer-101 window of the item's app. No pointer movement, works under a cover.
- `Actuator.close(item)`: Apple's items close with a second press; a third-party menu
  closes only with a real click outside it, which we post onto one of our own tiles
  (005 C).
- `Actuator.notificationCenter()`: a real click on the Clock, pointer saved and restored.
- `Actuator.setOverflow(expanded:)`: an Accessibility press on the indicator (006 D);
  remember the user's state and put it back when we quit.
- Every action returns what it changed, so Arrangement can verify and recover.

## 5. Decisions and open questions

**D1. What "hide an item" means.** Options, and what is known:

| Option | Per item? | Evidence / risk |
| --- | --- | --- |
| a. Cover it with a tile | Yes, but leaves a gap, and the item still uses capacity | Cover works (003 B); gap and capacity remain |
| b. Drawn copies in our own order, real bar kept underneath | Yes, no gaps | Cover, capture and press all work (003 P, 005 C). Its menu still opens under the real item (D4) |
| c. macOS per-app allowed table (`isAllowed`) | Per app, like System Settings | Writes work by either route, but neither hid our test app's item, live or on relaunch (006 C) |
| d. System overflow | Not controllable | Hides what doesn't fit; items vanish from Accessibility |

Proposal: stages 1 and 2 use (a), covering, for items the user wants hidden, and leave
what doesn't fit to the system overflow (d), which the engine can now expand and read.
(c) is dropped unless a later test shows it working for real apps; (b) is stage 3.

**D2. Full-screen Spaces (answered in 003 R, 005 D).** The bar stays visible in full screen
and our tiles show over it on both displays. Every Space change moves our tiles, and
Surface re-places them from each tile's own screen-change notification. No full-screen
detector is needed.

**D3. Overflow.** Expanding works through Accessibility and reveals every hidden item, left
of the notch beside the app menus (006 D). Proposal: observe collapsed; expand briefly to
learn what's hidden, or when the user opens the reveal bar; treat expanded overflow as a
blocker for widgets; always put the user's state back.

**D4. Menu anchoring (answered in 003 N, redone in 005 C).** A menu opened from an item
appears at the item's real position, even under our cover. A drawn copy somewhere else gets
its menu away from it. Options for stage 3, to choose then: keep copies at the real items'
positions (restyle, don't reorder); or, when opening a hidden item's menu, slide the cover
aside around the real item for the menu's lifetime (open and close are both detectable, C).

**D5. Displays without focus (new, 005 A).** Positions there are inferred. Proposal: draw
backdrops on every display, but draw covers and copies only where positions were read, or
inferred with room to spare. Decide after stage 1 shows how often this matters.

## 6. Stages

1. **Backdrop and pill.** Observer (one bar at a time, inferred elsewhere), Identity,
   Surface (backdrop at 24, pill tile at 26, re-placing, Mission Control), Actuator for
   Battery, Control Center and Notification Center, battery recorder. Background-only
   process. Real third-party items untouched.
   Delivers: themes, the combined pill, the Notification Center button.
2. **Arrangement.** Sections and order as wishes, the reveal bar below, hiding by (a)
   and optionally (c), widgets with the blocker solver (LeftBar done right).
3. **Drawn copies.** Capture (one bar stream, cut into items), copies tile by tile with
   the real item as fallback, with the D4 choice.

## 7. Experiments

| # | Question | Result |
| --- | --- | --- |
| E1 | Where does an item's menu open when pressed? | At the real item, even covered (003 N, redone 005 C) |
| E2 | Can we flip `isAllowed` for our own probe and see its item come and go? | Flips, but the item stays (006 C) |
| E3 | Can a level-24 panel sit between items? | No need: covers handle per-item, backdrops sit behind all (004) |
| E4 | Full-screen Spaces | Tiles move on Space changes; re-placing holds (003 O, R; 005 D) |
| E5 | Picture of a covered item | Works (003 P); costs in 005 E |
| E6 | Which bar Accessibility describes | The focused display's (005 A) |
| E7 | Tiles that take clicks without taking focus | Background-only process (005 B) |
| E8 | Opening and closing menus | 005 C |
| E9 | Mission Control, notch | 005 F, G |
| E10 | Overflow with a full bar | Indicator readable, expand and collapse by press (006 D) |
| E11 | Auto-hidden menu bar, Stage Manager | Hide and follow the slide (006 A); Stage Manager was on throughout (006 B) |
