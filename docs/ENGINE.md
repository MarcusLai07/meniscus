# Engine design (draft)

Status: draft for Marcus to react to. Everything here is built on what the
research notes in [research/](../research/) showed on macOS 27.2.1, or is marked
**proposal**. Stage 1 is written (`Sources/BarModel`, `Engine`, `App`) and was first run
on the live bar on 2026-12-14 (section 6 says what that showed). Stage 2 (2a–2e) is
written, checked with tests and read-only runs, and not yet run live.

Clean-room rule: this design uses only Accessibility, public AppKit and
ScreenCaptureKit behaviour, and what the experiments observed. It does not use
PlatformRuntimeKit or anything learned from it (see [the clean-room rule](DEVELOPING.md#clean-room-rule-read-before-touching-the-engine)).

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
| App menus on a display without focus | Stage 1 live run (2026-12-14): each bar shows the menus of the app last active on its own display, not the front app's | Remember the menus last read on each display |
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
| Picture of a covered item | 003 P, 005 E, 009 A: ScreenCaptureKit on the bar's own window, which comes without wallpaper or covers; 33–62 ms a picture | Works, but **every capture lights the recording dot** (009 B), and a stream keeps it on |
| Put items in another order | 010: macOS's own Command-drag, posted as ordinary mouse events and watched through Accessibility; about 0.4 s an item. macOS keeps the order, one for all displays | Works on the bar with focus |
| Open Notification Center | 003 C: forwarded real click; Accessibility press does not | Works |
| Read the app menus | 007 A: the whole tree with shortcuts while closed; 40–300 ms an app. 007 J: one menu at a time, one call per entry, 0–5 ms a menu. Closed menus report stale enabled states, and Help's search field only appears once it opens | Titles with every scan; a menu's entries when ours opens it |
| Open, move through and close app menus | 007 B–D: press opens at the real title under our cover in ~0.1 s; arrow keys work; `AXCancel`, a second press or a click on our cover closes | Works |
| Choose an app menu entry | 007 E: a press on the entry, menu closed, runs it with nothing showing | Works |
| A menu of our own | 007 G: pops up from a background-only process and takes the keyboard; holds our main thread while open | Works; nothing may wait on the main thread meanwhile |
| Open Battery and Control Center | 005 C: Accessibility press, 110–185 ms; a second press closes. The press goes to the item's inner child (the stage 1 run showed the outer element does nothing) | Works |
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

Stage 1 keeps the parts as files in three targets rather than a target each:

| Target | Pure? | Holds |
| --- | --- | --- |
| `BarModel` | yes | `DisplayInfo`, `Item`, `ItemID`, `BarSnapshot`; `Identity` (stable IDs), `Layout` (one read → a snapshot per display, inferring the displays without focus, 005 A), `Plan` (where the pill, the menus cover and the backdrop shapes go), `Arrange` (wishes, covers over hidden items, the free gaps and the widget slot, 4.4), `Order` (which item to move next, 4.9), `Ink` (item pictures in the theme's colour, 4.8), `AppMenu` (menu entries, shortcuts, alternates), `Theme`, `BatteryHistory`, `Kept` (what is known of each running app), `Refusal` (when to start anew because apps refuse us, 4.1). No AppKit; tested in `Tests/BarModelTests` |
| `Engine` | no | `Observer` (scans and signals → snapshots and the front app's menu titles), `MenuReader` (titles and entries), `MenuSelection` (the highlighted title), `WindowWatch` (bar windows, Mission Control, open menus), `Actuator` (presses and forwarded clicks), `Mover` (one Command-drag, 4.9), `Capture` (pictures of items, 2d), `PrivacyWatch` (microphone and camera in use, 2e), `BatteryRecorder`, `Geometry` |
| `App` | no | `Surface` (tiles per display: backdrop, pill, menus cover, covers over hidden items, the widget, re-placing, hiding), the pill and its panels, the cover and its "⋯" menu (`AppMenusMenu`), the reveal bar (`HiddenViews`), `SettingsWindow`, `Gatherer` (when an item may be moved, 4.9) |
| `MeniscusAX` | no | Accessibility helpers shared with the tools |

Stage 2 added `Arrange` (the planner for hiding and widgets) and `Capture` (pulled forward
from stage 3 for the reveal bar's pictures). Stage 3 added
`Order`, `Mover` and `Gatherer`; the widgets have their own notes ([MUSIC.md](MUSIC.md),
[WORKSPACES.md](WORKSPACES.md)).

Rules, with thanks to what Thaw's docs say of its own design: pure planners never call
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
  corrected when that display next gets focus.
- **Each bar has its own overflow** (stage 2 run). With focus on the notched bar,
  Accessibility listed 8 items while the wide bar still showed 15 or more, and an opaque
  cover hid the rest. So the observer remembers the items last read on each display. A bar
  without focus shows those, moved along with the leftmost item both bars have, and keeps
  its own overflow indicator. Items left of the read bar's indicator say nothing about
  another bar. On a bar never read, items within 64 pt of the notch aren't trusted once
  any item didn't fit, and while the read bar has overflow the snapshot is marked
  incomplete (`itemsComplete`): no cover over its "empty" part, and no widget.
- **Torn reads.** While focus moves between displays, one read can catch both bars (the
  Apple menu on one, the other titles on the next). `Layout.torn` spots that, and the
  observer drops the read and reads again after 50 ms, up to five times in a row.
- **Menus are per display.** Each bar shows the menus of the app last active on its own
  display (seen in the stage 1 run: a chat app on one bar, Finder on the other). So the
  observer remembers the menus last read on each display and uses them while that display
  is without focus; only a display never read falls back to the focused bar's menus at
  the same distance from the left edge.
- **Signals** (re-read at once and again at ~150 ms where menus matter; a full scan at
  150 and 600 ms after an app activates, and after a click on a bar): app
  activation, focus moving to another display, active Space change, screen parameter
  change, `AXCreated` or `AXUIElementDestroyed` on an app or its extras bar, app launch
  and quit. A click anywhere else than on a bar or on another display reads nothing.
- **Timers:** re-read known frames (8.5 ms) every 2 s, because items give no move
  events, and not while no bar shows. Four times a second only the icon furthest left is asked where it is (0.5 ms): icons line up
  from the right, so it moves with every one that comes, goes or changes its width, and then all are read at once. Before
  (until 2026-12-17) a hidden icon that shifted stood beside its cover for up to 2 s. A full scan (about 18 ms) runs every 10 s and after app
  launches. Both run off the main thread with a short timeout per app, because one pass in 15
  took a second (005 E). Which apps can have items is asked once per app and remembered
  (`Kept`): asking for all of them took 15 ms each time ([research/019](../research/019-what-the-app-asks-too-often.md)).
  An app without any is asked again 0.5, 2.5, 8 and 20 s after it starts, since some put their icon on the bar late and
  nothing tells. All of them are asked again 8 and 25 s after we start, for a login, and once a
  minute, on the 10 s timer and so never while someone waits for an app to come to the front.
- **Window list poll** (0.3 ms a read, 005 E), five times a second: Mission Control
  (`ExposeShieldWindow` from WindowManager), open menus of items, the recording dot, and
  with auto-hide on, the Window Server `Menubar` window (on screen only while the bar
  shows; 60 Hz while it slides or, if bars can hide and the pointer is at the top of a display, may
  slide away, 006 A, 008 C; which bars can hide is one setting for all displays). It rests while the display sleeps. When it sees ordinary windows come, go or move it tells
  the desktops' tiles, which used to look by themselves every 3 s.
- **Displays one above the other** have bars with the same left edge, so a bar belongs to a display
  by its height on the desk as well (`Layout.sits`). Tested in the model; no such desk was at hand.
- **Where a bar is** (`Layout.barPlace`): home, away (hidden, or a full-screen Space without
  one), or passing: sliding sideways with its Space (008 A). Surface leaves its windows alone
  while a bar passes, because the system carries them, and reads the window list afresh before
  every redraw so it never moves one after a slide has begun.
- **Menus read off the side of the screen** are no bar's: the ones read before stay. They used to count as
  the nearest display's, and a free span ending before the bar began stopped the app (crash of 2026-12-16,
  14:16; most likely read while a desktop slid away, which the report can't confirm).
- **Items that leave with the bar** (008 B). While a bar is away, what was last read stays, and
  when one appears everything is read again at once and for the next second. An app that loses
  its items at any other time is asked again at every read; its items stay put for 1.5 s,
  unless the overflow explains it.
- **Identity:** key by owner and AX identifier; where there is no identifier, by
  ordinal among that owner's items, kept stable by frame order. Recreated elements
  (seen at 60 s) must keep their `ItemID`.
- **Refused although we're allowed.** An app asks macOS whether we may read it when we first do, and keeps the answer for as long as we run. At a
  login macOS couldn't tell for half a minute, so everything that had started before us said no, and the bar stayed macOS's own
  ([research/028](../research/028-refused-at-login.md)). Such an app answers `apiDisabled`, and nothing else does. Then a second process
  of ours (`SecondAsk`) asks the same apps, every 5 s for the first twelve times and then once a minute. After two yeses in a row
  Meniscus starts anew (`Refusals`, by the rules of `Refusal`): at most three times an hour, and not while something is open, plays,
  records or waits on the person. A yes is when at least as many of them answer as refuse, so that one that refuses everybody doesn't
  stand in the way; when none says anything, it isn't one. The same goes for a start at which macOS says there is no permission at all.
- **Overflow:** detect the indicator (`menu-bar-overflow-indicator` and `-expanded`
  from MenuBarAgent). While collapsed, items behind it are unknown; the snapshot says so
  instead of pretending the list is complete. An app whose items are all in there has no
  extras bar at all, like an app without items, so one that ever had an item is always
  asked, and the rest are asked again when the overflow or the focused display changes.
  A press on the indicator reveals them in
  Accessibility, left of the notch (006 D).
- **Capacity:** right area (notch edge to the screen edge) minus reserved space for the
  recording dot (28 pt at the far right, drawn above everything).

### 4.2 Two drawing layers

From 004:

- **Backdrop, level 24:** the theme: a palette drawn in a style (`Look`), each piece as the same
  `Island` view the pill, covers and widgets use. What a screen is made of are parts, and each part
  draws itself by the style's kit: Liquid, Classic, or the one the six others share ([THEMES](THEMES.md)). Rounded pills, gaps and colours behind the real
  items. Real items are untouched and keep their places.
- **Cover, level 25 or 26:** tiles that hide what is underneath: the status pill over
  Battery, Control Center and Clock; later drawn copies of third-party items.

Surface builds the bar from **small tiles, not one full-width window**, so gaps are
real bar and "never lose an item" has a natural fallback: wherever we have not drawn
something trustworthy, the real item shows.

**See-through** ([research/017](../research/017-see-through-bar.md)): the look's opacity, 0 to 1, goes for every piece. A cover
must still hide what is under it, so it has macOS's glass behind its colour, with what the glass does to colours taken back
([research/020](../research/020-glass-on-any-wallpaper.md)), and the backdrop has a hole of the cover's size. The white of the
words and icons under it is taken back only where they are (`Haze`, worked out with the cover), or bare bar under the same cover
would come out too dark ([research/024](../research/024-a-see-through-bar-on-film.md) A). Classic still takes it back all
along the cover, as it draws exactly what it did ([THEMES](THEMES.md)). When
an ordinary window is behind the bar, macOS fills its own bar, which hides the backdrop; then nothing is drawn behind the real items,
so the arrow beside them doesn't look cut off.

**Pieces that run together** ([THEMES](THEMES.md), [research/021](../research/021-liquid-joins.md)): in Liquid the sides of every piece on a
bar are worked out together (`BarPieces`), and each window draws the stretch of the outline that lies in it. A window is as wide
as that stretch and no wider, since it takes the clicks even where it is clear. While a piece moves it's on its own, and once it's
there the bar is laid out again and it joins.

Surface also owns three housekeeping rules from the experiments:

- **Re-place on `NSWindow.didChangeScreenNotification`.** Every Space change moves all
  our tiles; putting each back from its own notification holds, and comes ~0.5 s sooner
  than `activeSpaceDidChange` (005 D).
- **On every desktop only while it shows.** macOS can tie a hidden window to one desktop, most likely while a display is away, and
  pop-ups then didn't show on the others ([research/026](../research/026-pop-ups-on-one-desktop.md)). So a `Tile` and the player's
  window give up `.canJoinAllSpaces` when they hide and take it again right before they show. Both at once does nothing.
- **A stand-in on every other desktop.** Our tiles are on all desktops, and macOS takes those away with the one that slides out, so
  the next one came in with macOS's own bar for a quarter of a second ([research/024](../research/024-a-see-through-bar-on-film.md) C).
  So each desktop that has shown gets two windows that stay on it (`StandIn`), one under the real items and one over them, with the same
  views on the same models. They show only while their desktop doesn't; where the bar itself is, they're clear and empty. `Landing`
  decides, at every layout and when macOS says that another desktop shows. Which one is here it has from the window list
  (`WindowWatch.places`), which is right at the landing: `isOnActiveSpace` turns 50 ms later, and the bar was drawn twice until
  something else changed. The one here is cleared and sent to the screen before the others are drawn. A desktop that hasn't shown since the app started has none
  yet, so its first slide is still bare. Where the bar comes and goes by itself (over a full-screen app, or with auto-hide on) none is
  made, or it would lie on the app. Nothing of theirs shows in Mission Control, and nothing in them ticks.
- **Hide during Mission Control.** Our tiles otherwise float over the Spaces strip (005 G).
- **Split at the notch.** Windows can be placed across it, but the middle is invisible
  (005 F).
- **Follow an auto-hiding bar.** Hide tiles while the bar is away, and during the 150 ms
  slide offset them by the bar window's `y` (006 A).

### 4.3 The status pill

A cover tile over Battery, Control Center and Clock (their frames are known live),
drawn as one piece, which takes clicks and hover itself (005 B). Its window and its buttons
are as high as the bar in every style, whatever its shape: until 2026-12-25 a click on the top
or bottom 3 pt went past it to the real item under it. Battery and Clock
expand in place (calendar, consumption curve). Control Center's controls are ours (Wi-Fi
power, volume settable, Bluetooth state, brightness via a private framework; Focus and
now-playing unsolved, see 003 E and L).

Falling back to the real thing is always possible: Battery and Control Center open with an
Accessibility press and close with a second one (005 C). Notification Center opens with a
forwarded real click on the Clock (003 C). The bell lies over the Clock, so the click lands right under
the pointer, which doesn't move; it used to jump to the Clock's middle and back. The pill
reads the Clock's frame at click time, not a fixed spot. Battery history is recorded by
us, one point a minute at best (003 L).

**The battery's panel** shows the charge and the Mac's use over six hours, where the power comes from
now (`PowerReading`: the adapter, the battery, or both when the Mac uses more than the adapter gives),
the battery's temperature, its cycles and its health. All but the health come from the battery's
registry entries, read every 3 s only while the panel is open; on macOS 27 the temperature is with the
battery's pack. The health is macOS's own figure, from its power report once a day, since the registry
only has the capacities (4554 of 4629 mAh, 98 %, where macOS says 100 %). In the pill the battery's tip
is a bolt while it charges and a plug while the adapter runs the Mac.

**Events** in the clock's panel come from macOS's calendar store (EventKit, `CalendarReader`), read
while the panel is open, and today's for the Timeline and the clock's countdown
([TIMELINE.md](TIMELINE.md)), from the calendars left on in Settings › Clock, and only once the
person allows it; the panel has the button that makes macOS ask. A process started from a terminal
would ask in the terminal's name, so it doesn't ask and says why. Opened as an app, Meniscus
waits for Accessibility rather than quitting, and starts its bar once that is allowed. Which events
a day has, what comes next and how that is said are `Agenda`'s, which is pure. The clock ticks once
a second, and stops when the panel closes. A click on an event opens Calendar at it, with the kind of link Calendar
declares for itself (`ical://ekevent/…`), which needs no permission.

**A panel that pours** ([THEMES](THEMES.md), [research/021](../research/021-liquid-joins.md)): in Liquid the clock's and the battery's panel and
the hidden icons run down out of the bar. The outline for every moment of it is worked out in `Pour`. All of it is drawn in the
panel's own window, which reaches up to the bar's top behind the pill. What it hangs from turns solid with it as it runs out, and see-through again once it is back, both with the app's own movement; its glass
stays under it, or what it covers would show through as that changes. The neck follows what it hangs from, for hidden icons the arrow that was clicked, and the window grows with it.
Each time it's a new window: macOS gives the clicks in a window's clear parts to what is under it, but only as long as nobody has ever set
`ignoresMouseEvents` on that window, to either value (tried 2026-12-17). Opening a hidden icon sets it on all our windows for a moment, so
after that a click in a clear part closes the panel instead.

**Closing a panel.** A click anywhere else closes it, on our own pieces too, and so does Escape. Only Settings and the
player can have the keyboard, so otherwise the key is just overheard, and the app in front gets it as well. The music pill's
play and pause button leaves an open panel alone.

### 4.4 Widgets that move out of the way (the LeftBar rule)

A pure solver: given the zones a widget may use and a list of **blockers** (front
app's menus end, notch, expanded overflow drawing over the left side, recording dot,
and the right-side items), choose the nearest free gap and animate to it. Inputs are
live from the observer, with the 150 ms re-read after switches, instead of a fixed
distance and a 400 ms wait. On a display without focus the blockers are inferred (4.1).

Every widget has a **home** on its bar (`Arrange.Homes`) and stands still there. The row starts after
the "⋯" button with room left for the longest name of an app that runs, so it is in the same place
whichever app is in front; only an app that reaches further still moves it, once. The desktops come
first in the row. The microphone and camera lights and the music pill get their homes behind them, and
coming or going never moves the desktops. What is in the way for a moment sends a widget to the nearest
room, and it comes back afterwards. It would rather show fewer icons at home than go elsewhere.
Homes, and how far the longest menus reached, are forgotten when the display itself moves (`Arrange.Memory`):
plugging in another shifts the built-in one, and its desktops then sat at the far right (2026-12-17).

Three things made the tiles jump before (all live, 2026-12-16): they were placed right after the menus
of each app; after that was mended, they kept whatever place something had pushed them to; and while
desktops slide, the Dock draws copies of every window that is on all desktops, so the widgets made way
for copies of themselves. `WindowWatch` now leaves the Dock's windows out.

### 4.5 Motion

One shared spring for every change of position, size, opacity and theme. Tiles
animate between plans; nothing jumps. Surface owns animation, and the planner only says
where things should end up. With Reduce motion on, everything goes to its place at once (`Motion`). What can be clicked on the
pill and in the reveal bar gets lighter under the pointer (`HoverButtonStyle`).

Liquid at rest is a still picture: bubbles in the battery rise for four seconds when the charger goes in and at each new percent, and
the Timeline's surface takes a step each minute. A panel that pours has its own movement, up to a little past its end and back, and
closes faster.

### 4.6 Acting on the real bar

- `Actuator.open(item)`: an Accessibility press from a background queue, with a 0.2 s
  messaging timeout. A third-party press blocks until the timeout and reports failure even
  when the menu opened (005 C), so success is judged by the menu appearing: `AXMenuOpened`
  or a new layer-101 window of the item's app. No pointer movement, works under a cover.
- `Actuator.close(item)`: Apple's items close with a second press; a third-party menu
  closes only with a real click outside it, which we post onto one of our own tiles
  (005 C).
- `Actuator.click(on:)`: a real click, through our windows, for Notification Center and for a bar without
  focus. Under the pointer if that is on the target or within 8 pt of it (`Arrange.clickPoint`), else in its
  middle, with the pointer put back.
- `Actuator.setOverflow(expanded:)`: an Accessibility press on the indicator (006 D);
  remember the user's state and put it back when we quit.
- Every action returns what it changed, so Arrangement can verify and recover.

### 4.7 The app menus button (proposal, stage 2)

The spec collapses the front app's menus behind a "⋯" button at the left (SPEC §2b).
Known: where the menus end, live, from the front app's `AXMenuBar` (001, 002), which the
blocker solver already uses.

Proposal: a cover tile over the app menus, up to `menusEnd`, with the "⋯" button on it.
Opening it either presses the real menu bar items, which would open at their real places
like item menus (D4), or shows our own menu built from the `AXMenuBar` tree and presses
the chosen entry. Keyboard shortcuts keep working, because the real menus are still there,
only covered. The space the cover frees becomes room for widgets (4.4), with the button as
the blocker instead of `menusEnd`. Whether the Apple menu stays visible is open.

E12 (007) answered most of this:

- The whole tree reads while closed, with shortcuts, in 40–300 ms an app.
- Pressing a title opens its menu at the real place, under our cover, and it closes with
  `AXCancel`, a second press, or a click on the cover.
- A press on an entry runs it with no menu showing.
- Shortcuts pass untouched. Control-F2 keyboard access still works, and `AXSelected` says
  which title is highlighted under the cover.
- The real Help menu's search works when opened by press.
- A menu of our own, popped up from the background-only process, takes the keyboard.

Proposal, from those results:

- The "⋯" button opens **our own menu**, built from the tree that was read: one submenu per
  title, with the real shortcuts shown. Choosing an entry presses the real one.
- The menu's last entry opens the real Help menu by press, for its search.
- The tree is read when an app comes to the front and kept per app.
- While Control-F2 focus is in the bar, the cover shows the highlighted title, read from
  `AXSelected`.
- No code may wait on the main thread while our menu is open: AppKit's menu tracking holds
  it (007 G).

The cover meets expanded overflow, which draws hidden items in the same area (006 D), by
stepping back left of what it reveals (007 K).

As built in 2a (run live 2026-12-15, results in 6):

- **The cover** starts at the bar's left end (since 2026-12-16; before, it left the Apple menu). It
  draws the Apple logo, the app's name and File where the real ones are, then the "⋯", all on one
  piece. A click on one presses the real one, whose menu opens there; on a bar without focus it is a
  real click. Past the piece the cover looks like the bar. On a theme with an opaque bar that is plain
  bar up to the first item or the notch, so a longer menu never shows while the new app's titles are
  being read. On one without it is macOS's clear glass, put right to the bar's own colour (research 016),
  as long as the longest menus seen on that bar, only where they were read, and it grows without animating. Widgets may sit on that part. The cover
  always stops short of the first item to its right, which is how it steps back from expanded
  overflow. `appMenus` in the preferences is `button` (only the "⋯"), `first` or `all` (the real
  titles, with only the logo drawn).
- **Our menu** lists the titles from the last read, and reads each title's entries when its
  submenu opens (007 J: 0–5 ms), with a time limit. Shortcuts and checkmarks are shown;
  alternates are paired when they add Option or repeat the title (007 J). Every entry is
  choosable, because closed menus report stale enabled states. Choosing presses the real
  entry; "Search Menus…" presses the last title, which is Help by convention.
- **A bar without focus** offers the menus of the app last active on it.
- **The highlight** is read from `AXSelected` ten times a second, only after Control-F2, ⇧⌘/,
  "Search Menus…" or a menu of the front app opening, until nothing has been highlighted
  for a second, and drawn on the cover where the real title sits.

### 4.8 Pictures of items

`Capture` takes one picture of the system's bar window on a display, alone (009 A), and cuts
it into items. The background is already clear, so nothing is guessed. `Ink` then gives what
has no colour of its own the theme's text colour, since the bar draws plain icons white or
black to suit the wallpaper, and brings a bar without focus up to full strength. An item with
nothing drawn in its place gets no picture, and its app's icon stands in.

Every capture lights the recording dot for a second or more (009 B), so pictures are taken
only when something shows them: the reveal bar opening, and the settings window.

### 4.9 Order: the real items, moved

The app moves the real items with macOS's own Command-drag (D6, research 010). One rule:
**hidden items gather at the left end of the bar.** One cover then holds them all, the gaps
they left close, and on the notched display they are the first to go into the system's
overflow. The cover looks like the bar with the icons gone (4.7, research 016); only a small arrow,
joined to the icons that show, opens the reveal bar. macOS keeps the order, so ours isn't saved; people put shown items in order
themselves by holding ⌘ and dragging them on the bar.

- **One arrow.** macOS's own « for what has no room on a notched bar comes just before the hidden icons, and
  stood there alone once they were covered. The cover takes it in. Since 2026-12-21 the reveal bar opens
  macOS's overflow by itself as it opens on the bar that has the focus, where Accessibility can do it
  without a click; before, it started with a « that had to be pressed. It does so only as it opens: if macOS
  closes it again, or it hasn't opened 1.5 s later, the « is back. The « is left only on a bar
  without the focus, where it would take a real click. What the overflow lets out is listed in the same
  reveal bar, and the overflow closes again when the reveal bar, or the menu opened from it, closes. Meanwhile the bar looks as it did: the
  icons come out of the notch under the menus cover, which stays where it is, and a narrow one between it
  and the notch. Run live
  2026-12-16: eight icons listed instead of five, a menu and a panel opened from the new ones; the panel
  stayed when the overflow closed after four seconds.
- **Closed again.** One press opens or closes the overflow, whichever it isn't, so `OverflowChange`
  asks macOS what it is right before each press, presses again when nothing came of it, and is done only once
  it stays closed; after six seconds it gives up and the » shows, to close it by hand. A click elsewhere
  doesn't make macOS close it, another app coming to the front does (006 D). It is also closed when the app
  quits, and at the start if an earlier run left it open. On a bar without focus nothing can be read, so it
  waits, covered, for the focus.
- **`Order`** plans one move at a time from what was just read, and is asked again after each.
  It moves whichever takes fewer drags: the hidden items, or the shown ones between them.
- **Going home.** Hiding an item remembers the shown item to its right (`Wishes.homes`).
  Showing it again puts it back before that one, and then forgets it.
- **Never moved:** Battery, Control Center, Clock and the overflow indicator; macOS 27.3's icon for apps that
  control the Mac, as a press opens its panel and a drag starts with one (2026-12-21). It may be hidden where it stands:
  the hidden items gather beside it, and shown ones between are moved past it;
  and its live activities and other pills, such as Now Playing, which come and go and have no place in the order; and items known
  only by their place among several of one app's, because moving one would swap their names.
  If hidden, those keep a cover where they are. A pill is a `com.apple.MenuBarAgent` item whose name starts with
  `live-activity-` or has `-pill-` in it, never one of its `com.apple.menuextra.` icons. The one for a microphone in use
  (`av-module-pill-`, with an identifier new each call; the camera's is thought to be the same, not yet seen) was taken
  for an icon until 2026-12-24: dragged past the hidden ones, put back by macOS and dragged again, the pointer went to
  and fro during a call.
- **`Mover`** does one drag: our windows let it through, real mouse input is held back for
  that half second so a hand can't pull the item off the bar, and the button is let go only
  once Accessibility shows the item in its new place. It checks again afterwards and tries a
  second time, more slowly.
- **`Gatherer`** waits for a good moment: the bar with focus, in its place; no menu, panel,
  settings window or Mission Control; no camera in use and no other app recording, as someone on a call keeps still
  without being away and may share the screen (2026-12-24). `PrivacyWatch` only tells that a device with a microphone
  runs, which a headset playing music does too, so then every process but ours is asked (`Microphone.anyoneRecording`,
  off the main thread); an answer counts for 2 s, and until the next is in it counts as recording; no button down, no click, scroll or key, and the pointer
  still, for 2 s (`GatherPace`). One drag follows another only while the pointer stays where the last one put it
  back. Until 2026-12-21 any came within 1.5 s of the last, whatever the mouse did, and after a macOS update the
  pointer was taken from someone using the Mac again and again. After eight drags in a minute, the
  next waits for the minute to pass. Where hidden items show on a bar with a collapsed overflow, it opens that once,
  moves them, and closes it again (D3). It does so after every start and every change of what is hidden.
  Closing used to wait for a quiet moment too, and the opened overflow had no cover: with someone at the
  keyboard, macOS's » and a second arrow stood beside the notch meanwhile (2026-12-16). Now it is
  covered as for the reveal bar, and closing only waits for a menu or a drag to end.
- **Giving up.** Two misses in a row, or five moves in ten minutes (another app keeps putting
  it back), and the item is left where it is, under its own cover, until the wishes change.
  An item whose app doesn't answer is looked at again every 5 s.
- **Other displays** share the order, so what was remembered of them is put in the order just
  read (`Layout.reordered`), with the gaps seen on either bar.

`defaults write com.marcuslai.Meniscus gatherHidden -bool false`, or the switch in
Settings, turns it off; hidden items are then covered where they are, as in stage 2.

**An order of one's own** (2026-12-16). Settings › Icons lists the items as they sit on the bar, to be
dragged into another order. From then on that order is kept (`Wishes.order`):

- `Order.arranging` takes the fewest moves: the most items that are in order already stay, and the
  others join them one at a time. An item the order doesn't know stays beside its neighbours.
- With gathering on, hidden items still go left; shown again, they return to their place in the order,
  so their remembered neighbour no longer counts.
- The same items in another order, not moved by us, means someone held ⌘ and dragged one: the order
  follows the hand. When the items themselves change, as when an app starts again, the order holds.
- `Gatherer` waits and gives up as above. Until someone arranges the items, macOS's order is left alone.

### 4.10 The dock

[docs/DOCK.md](DOCK.md) says what it does. `DockController` runs beside `Surface` and owes it nothing, so the dock stays while a
bar slides away. The app starts one while the switch `dock` is on and lets it go when it goes off; `--dock` starts one alone,
which keeps its list in memory. Its rules are pure, in `BarModel`: the tiles and their order (`Dock.tiles`), sizes, shrinking
and scrolling (`Dock.layout`), shown or hidden (`DockHiding`), clicks, drags and drops, the menu's rows (`DockMenu`), the stored
list (`DockList`), what to write to the real Dock (`DockSettings`), which windows must move and where (`DockClearing`), when a
preview opens and closes (`DockResting`), what a folder shows (`DockFolder`), and what a notice says (`DockNotice`).

- **Its windows.** One per display, at the real Dock's level, 20 (`Tile.dock`): over ordinary windows, under the bar's. The
  window reaches above the capsule for a lifted tile and its name, and down to the edge for the capsule to slide out of;
  clicks go through wherever nothing is drawn. It never takes the focus. A click on it doesn't close a bar panel unless it
  brings an app forward (`DockAction.bringsForward`, or Open, Show in Finder or New Window from its menu), and a click on
  the bar does count as a click elsewhere for a dock held up by the hotkey.
- **What it reads.** `DockWatch` observes `NSWorkspace.runningApplications` and hears when an app has finished launching
  (`didLaunchApplicationNotification`, read again 0.3 s later), which some apps never do, so an app counts as opening for
  10 s from its launch at most, and is read once more then. Until 2026-12-25 it observed each app's `isFinishedLaunching`:
  an app that quit before it was ready, as Quick Look making a thumbnail does within 50 ms, was freed with that watch still
  on it, and Meniscus crashed. Nothing of ours observes another app's `NSRunningApplication` now. It reads
  the macOS Dock's pinned apps from its settings with them (research/023 C). They become the first list, and are read again
  for "Copy the macOS Dock's apps again". Full screen comes from `DesktopsWatch` as for Workspaces: a full-screen app's desktop has no number.
  The Trash looks full while Finder's Empty Trash is enabled, read every 10 s and after a change of ours.
- **The real Dock** can't be quit, only hidden: `autohide` on and `autohide-delay` 1000 in `com.apple.dock`, which count
  only after the Dock restarts (research/022 A). What was there is stored in `dockSystem` before anything is written, so a
  crash leaves it to be put back at the next launch, or carried on if the dock is still on; without Accessibility it is put
  back whatever the switch says. The Dock to restart is found in the kernel's list of processes, where one launchd has only
  just started is already, so two writes close together both count. A Dock found hidden by a long
  delay is someone else's: it is used as it is, and read again 1 s and 3 s after any app quits, so that when the other dock
  app shows it again it is taken then. With no display connected for 3 s the real Dock comes back.
- **The hotkey** is Carbon's `RegisterEventHotKey` (`Hotkey`), which needs no permission and takes the key from every other
  app. It is registered exclusively: one that another app holds exclusively too is refused and the one before stays; one
  held the ordinary way can't be told (research/023 B), and while ours is registered that app doesn't hear it (the header
  says so; not tried). It needs two
  of ⌃ ⌥ ⌘, since one alone is a key apps or typing use (⌘W, ⌃C, ⌥E), and isn't ⌥⌘D, macOS's own for the Dock's hiding.
  While Settings waits for a key every hotkey is off (`HotkeysOff`, `PushSymbolicHotKeyMode`), so that one another app
  holds reaches the recorder; macOS turns them on again if Meniscus stops being in front.
- **Keeping clear.** `room(on:)` is a display's layout while its dock is up and always shown. The Timeline and the music card
  end above it (`Dock.clear`), and are placed again when its top moves. Other apps' windows are `DockClearer`'s: `AppWindowsWatch`
  has an observer on each app for windows that open, move and resize. One is looked at 0.2 s after it was last heard of and never
  while a mouse button is down, put once, and not again until it moves itself, so a window that resists, or that its app puts back
  within 3 s, isn't fought. An app that doesn't answer is asked five times more. Heights it took
  are kept in memory and given back when the dock goes; on quitting the app waits for that, after the real Dock is back.
- **Windows and previews.** `AppWindows` lists an app's windows from the window server, on every desktop, and finds the same window
  in Accessibility by its name and place, which is all both know. Some apps give the two different names: then a place only one
  has, or the beginning of the name, tells. When two can't be told apart it finds none. Asked off the main
  thread, since an app may not answer. Pictures are taken by `Capture.windows` as a preview opens, at the size they are shown, and
  after a window was placed.
- **Badges** are the `AXStatusLabel` of the hidden Dock's items (`DockBadges`), read once a second off the main thread.
- **Panels.** `DockPanel` is at the dock's level and none of the bar's. A preview never takes the keyboard. A folder's does, as a
  non-activating panel: the app in front stays in front. One of the bar's opening closes it (`Surface.onPanelOpened`), and the other
  way round.
- **Folders and files** are kept as bookmarks and looked for off the main thread every 10 s, since one on a server may take its time.
  Reading one is what makes macOS ask about Downloads, Documents and Desktop, so it is read only when it is opened.
- **Notices** come from listeners of CoreAudio, the keyboard's flags, the input source and the power source (`NoticeWatch`); nothing is
  polled.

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
(c) is dropped unless a later test shows it working for real apps. Stage 3 keeps (a) and
gathers the hidden items at the left end, so the gaps close (D6, 4.9); (b) is dropped.

**D2. Full-screen Spaces (answered in 003 R, 005 D).** The bar stays visible in full screen
and our tiles show over it on both displays. Every Space change moves our tiles, and
Surface re-places them from each tile's own screen-change notification. No full-screen
detector is needed.

**D3. Overflow.** Expanding works through Accessibility and reveals every hidden item, left
of the notch beside the app menus (006 D). Proposal: observe collapsed; expand briefly to
learn what's hidden, or when the user opens the reveal bar; treat expanded overflow as a
blocker for widgets; always put the user's state back. Since stage 3 it is also opened, once
for each change of wishes, to gather hidden items or take one home, and from the reveal bar's « (4.9).

**D4. Menu anchoring (answered in 003 N, redone in 005 C).** A menu opened from an item
appears at the item's real position, even under our cover. A drawn copy somewhere else gets
its menu away from it. Options for stage 3, to choose then: keep copies at the real items'
positions (restyle, don't reorder); or, when opening a hidden item's menu, slide the cover
aside around the real item for the menu's lifetime (open and close are both detectable, C).
Stage 2's reveal bar already does the second for hidden items: the chosen item comes out
from under its cover while its menu is open. With real items (D6) that is all it takes.

**D5. Displays without focus (new, 005 A).** Positions there are inferred. Proposal: draw
backdrops on every display, but draw covers and copies only where positions were read, or
inferred with room to spare. Decide after stage 1 shows how often this matters.

**D6. Drawn copies or the real items (009, 010). Decided 2026-12-15: (c), the real items.**
SPEC §2b chose drawn copies before their cost was known.

| | Always right? | Recording dot | Menus | Look |
| --- | --- | --- | --- | --- |
| a. Copies from a stream | Yes | **Always on** | Open at the real item, away from a moved copy (D4) | Theme colours, our order, no gaps |
| b. Copies from single pictures | No: a silent change shows late (009 C) | Blinks at each refresh | As (a) | As (a) |
| c. Real items, moved with macOS's own Command-drag | Yes | Never | Under the item, as now | The items' own colours; hidden ones gathered at one end under one cover |

It keeps every item live, and gathering the hidden ones closes the gaps, which was the main
reason for copies. What it gives up is shown icons in the theme's colours; the reveal bar's
pictures still have them.

- **One look in the reveal bar.** With Screen Recording allowed every item is a picture of itself,
  tinted in the theme's ink. Pictures are kept from one opening to the next and taken again each time;
  one that hasn't come yet has its place kept empty, as wide as an icon's, so nothing changes colour
  when it comes. Each picture is trimmed to what is drawn (`Ink.drawn`) and has 7 pt either side, as an
  app's icon or a symbol has, so they are spaced alike, whatever room each app took on the bar. Only an item the picture finds empty shows its app's icon, in grey. Until
  2026-12-21 it opened with the apps' icons in colour and swapped them for pictures, at another width,
  every time. Without Screen Recording it is the apps' icons, in colour, as before.

## 6. Stages

1. **Backdrop and pill.** Observer (one bar at a time, inferred elsewhere), Identity,
   Surface (backdrop at 24, pill tile at 26, re-placing, Mission Control), Actuator for
   Battery, Control Center and Notification Center, battery recorder. Background-only
   process. Real third-party items untouched.
   Delivers: themes, the combined pill, the Notification Center button.
   First live run (2026-12-14, Menubar quit, two displays): backdrop and pill drawn on
   both bars over the right items; calendar and battery panels open, close on a click
   elsewhere and leave focus alone; Control Center opens on both displays (by press with
   focus, by forwarded click without); the dot opens and closes Notification Center; the
   right-click theme menu works in the background-only process; all six themes switch
   live; Mission Control hides everything. Idle cost about 0.5% CPU and 20 MB. Fixed
   during the run: Apple items need their inner child pressed; the clock lost its date
   to a template that adds "at"; menus are per display (4.1). Not tried live: Space
   changes, auto-hide, display changes, a light wallpaper under the dark themes.
2. **Arrangement.** Sections and order as wishes, the reveal bar below, hiding by
   covering (a) with the system overflow (d) for what doesn't fit, the "⋯" button that
   collapses the app menus (4.7, after E12), widgets with the blocker solver (LeftBar
   done right).
   Proposed build order, each part tried live before the next:
   - 2a. The "⋯" button (4.7): a cover over the app menus with our own menu from the
     tree. Its live run also covers E12's last question, the cover beside expanded
     overflow. Written and run live 2026-12-15.
   - 2b. Wishes: which items are hidden, per `ItemID`, saved, with a small settings
     window. The process is `accessory` while that window is open.
   - 2c. Hiding by covering: covers over hidden items, drawn as part of the theme so the
     gap they leave reads as intended. The backdrop groups re-form around them.
   - 2d. The reveal bar below: open question. It can show pictures of the hidden items
     (Capture, pulled forward from stage 3, which needs Screen Recording) or uncover them
     in place.
   - 2e. Overflow as a blocker, and the blocker solver with a first widget slot.

   As built (2b–2e written and run live 2026-12-15):
   - **Wishes** are a set of hidden `ItemID`s, saved as JSON under `wishes`. Battery,
     Control Center, Clock (under the pill) and the overflow indicator can't be hidden.
     Settings (from the right-click menu of the pill or any cover) lists the items on the
     bar left to right, then hidden items not on the bar now, so none is lost. Since 2026-12-24 that
     includes a shown item macOS has no room for, as "No room on the bar now" (`Order.crowdedOut`). Its
     closed overflow lists nothing, and takes the leftmost first, so such an item is one no bar lists, whose
     app is running, and whose left neighbours when it was last read in this run are all gone too (macOS's
     warning aside, which stays where it is); for one not read in this run, the order says what sits left of it.
     One gone from among others that stay left on its own. Items of `com.apple.` processes aren't guessed at,
     as they come and go with what they show. It can be hidden but not dragged until it has room. Still missed:
     an item that was in the overflow before the app started and was never put in an order. It also
     offers Screen Recording and the "⋯" switch. Items keyed by ordinal (`#n`) move to
     another item if their app adds or removes one before them (4.1).
   - **Covers** go over each run of hidden neighbours (split at a shown item or a gap
     wider than 24 pt, so never across the notch) and meet a shown neighbour halfway
     through the 1–2 pt overlap of their frames. They are plain bar on a theme with an
     opaque bar and a pill on Classic, with a small chevron (since 2026-12-16 a stretch of the
     icons' own shape with a dot where each hidden icon is, and then like the bar itself with one
     small arrow); backdrop shapes keep a gap
     clear of them, as of the pill. A cover that grows or moves to another run jumps, so
     what it hides never shows while it moves.
   - **The reveal bar** (answering 2d both ways): a click on a cover opens a bar under it
     with every item hidden on that bar, as pictures when Screen Recording is allowed
     (one capture of the bar without our windows, cut into items, 005 E) and as app icons
     otherwise. Apple's own items all belong to one process with a blank icon, so they get a symbol.
     It hangs under the arrow and is drawn like the other panels (`PanelBack`). It closes on a click elsewhere, on a second click on a cover, or after a
     choice. Choosing an item uncovers it in place and presses it (a forwarded click on a
     display without focus), so its menu hangs from the real item (D4); it goes back under
     its cover when a menu has opened and closed, or after 4 s if none opened. What is left of it
     has no arrow meanwhile, so there is one, where it was.
   - **The widget slot** (4.4): `Arrange.freeSpans` takes the menus' end (after "⋯" when
     the menus are under plain bar, after the cover pill on Classic, after the titles when
     they show), windows other apps float over the bar, the notch, every item on the bar
     (the overflow indicator and what expanded overflow shows included, so overflow is a
     blocker like any item), the pill and the recording dot's 28 pt. The widget takes the first gap after the menus that holds it
     and animates to another when that one is taken; with no such gap it hides rather than cover
     anything. Where a bar's menus were never read, it stays hidden. The first widget is
     the microphone and camera lights (SPEC 3.2), shown only while one is in use
     (`MENISCUS_LIGHTS=always` to see where it goes).
   - **Layers.** Covers sit at 25, above the bar and below what other apps float over it (a
     now-playing app's island window was at 26); the pill, the widget and the panels are at
     26. Another app's island at 25 itself, round the notch, has the covers ordered under it
     (`Layout.island`, `Tile.show(under:)`, [research/027](../research/027-under-another-apps-island.md)),
     as the one shown last would be on top. macOS's own windows and the icons aren't islands.
   - Not done in stage 2: order (stage 3); expanding the system's
     overflow ourselves to list what it holds (D3: the system's own indicator stays).
   - Checked without the live bar: `swift test` (40 tests); `--plan` with two items
     wished hidden drew one cover over both, halfway into each neighbour's overlap, with
     the neighbours' shapes re-formed; `--pictures` cut 6 items from one capture in
     140 ms (the 6 others were in Menubar's own reveal bar, off our bar), each picture the
     right item; `--lights` read both devices idle.

   Live run (2026-12-15, Menubar quit, two displays, test apps with short and long menus):
   - **Worked as built:** the "⋯" menu on both bars, with submenus, shortcuts, checkmarks and
     Option alternates; entries ran in the test app, also from the bar without focus, which
     kept focus where it was. "Search Menus…" opened the real Help menu with its field. The
     Control-F2 highlight followed. Hiding two Apple items from Settings gave one cover over
     both on all six themes. The reveal bar opened one item's real menu from under the cover
     and covered it again afterwards, with and without focus on that display; without, the
     choice moved focus to that display, as a click on its bar does. The widget sat after
     "⋯", stepped aside for a window floated over it, and hid when long menus left no gap.
   - **Fixed during the run:** real items covered on a bar without focus, and covers over
     nothing near the notch (each bar's own overflow, and torn reads, 4.1); items coming back
     from overflow noticed after seconds (0.8 s to the cover's first move and 1.1 s to its
     place with the first fix; not timed again after the last one); covers over another app's
     island (layers, above; retried with a stand-in window); Settings handing focus to the wrong app when closed; Apple items
     listed by their raw identifier; pictures carrying the wallpaper's colour, now cut out of
     the bar and drawn in the theme's text colour where they have none (`Cutout`); fn
     shortcuts, which AppKit keeps for its own menu items, now left out of our menu.
   - **Known:** on Classic, switching to an app with longer menus shows its titles for about
     40 ms before the cover grows. Opaque themes don't show them.

   Second live run, the same day (008): Space switches, full screen, both auto-hide modes,
   display changes, and the lights with a real microphone and camera.
   - **Worked as built:** a display going away and coming back, the notched one becoming the
     main one, a resolution change, and the lights.
   - **Fixed during the run:** covers dropped halfway through a Space switch and faded out;
     items missing from the backdrop for up to 10 s after entering full screen or revealing a
     hidden bar; our windows trailing an auto-hidden bar by about 100 ms as it slid out;
     panels closing as the pointer moved into them, because the bar had left; a cover drawn
     first while its bar was hidden ignoring clicks (its button had kept an empty action).
   - **Known:** on Classic, a Space whose app has longer menus shows the rest of its titles
     until the slide lands. Entering full screen shows our windows for one frame before the
     bar is there. The first reveal after launching with the bar hidden takes about 0.7 s to
     draw the backdrop behind other apps' items; later ones have it from the start.
   - **Idle cost:** 0.79 s of CPU in 90 s (0.9%) and 22 MB, on Classic with two items hidden
     and the widget idle.
   - **Not tried live:** widgets moving while a menu bar item grows, and a real unplugged
     display.
   - `swift test`: 51 tests, with the overflow, torn read, floating window, cut-out and Space
     slide cases taken from the two runs.
3. **Order, with the real items (D6).**
   - 3a. Pictures from the bar's own window (4.8), replacing the cut-out of stage 2 (`Cutout`).
     Written 2026-12-15, and seen live that day in the reveal bar and in Settings.
   - 3b. Gathering hidden items and taking them home (4.9). Written 2026-12-15 and run on the
     live bar that day, Menubar quit, with three test icons, Wi-Fi and Now Playing.
   - **Worked live:** hiding three scattered items (all gathered within 3 s); showing them
     again (each back in its place); the same from the notched display, through its overflow;
     hiding from Settings, where icons move once the window closes; opening Wi-Fi from the
     reveal bar; four themes; a hidden item's app quitting and coming back; shown icons
     dragged by hand, also in among the hidden ones. It waited for an open menu to close and
     for a moving pointer to rest.
   - **Fixed after being seen live:** covers on the display without focus staying at the old
     places after a move, then being 16 pt off; moving while the pointer was moving; an
     icon whose app had just restarted staying in the overflow when shown again; and, from
     stage 2, hidden items showing through 3 s after their app hung, or when it restarted
     while the other display had focus.
   - **Idle cost:** 0.64 s of CPU in 60 s (1.1%), nearly all of it reading the bar, as in
     stage 2.
   - **Not tried live:** another app's icon as the hidden one; a real hand on the mouse during
     a drag (only a program jostling the pointer); giving up on an item that won't stay; and
     the first use next to another menu bar manager.
   - `swift test`: 66 tests.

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
| E12 | The "⋯" button: read and open the front app's menus from our tile, keyboard navigation, Help search, the cover beside expanded overflow (4.7) | Answered (007). The cover steps back from expanded overflow (007 K) |
