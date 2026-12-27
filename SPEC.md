# Meniscus: spec (draft)

Status: draft. Items marked **?** wait on a decision from Marcus. What is
built is in [docs/ENGINE.md](docs/ENGINE.md#6-stages). Update this file as decisions
are made; don't let it drift from the code.

## 1. Purpose

A menu bar app, made for one person's Mac and open to others, rebuilt from zero with its own engine, and
since 2026-12-17 a dock as well (§2c). It
should feel minimal and fluid: few settings, nothing that flickers or jumps, and
motion that follows what the user does.

Not goals: Thaw compatibility, or keeping
Menubar's settings and saved layouts.

## 2. Decided

- A new repo with its own engine. No PlatformRuntimeKit (see the clean-room rule in docs/DEVELOPING.md).
- Per-item hiding is wanted. Note that macOS hides by owning app, so "per item"
  means the best the engine can do; the engine research (§5) says how close it gets.
- **Called Meniscus** since 2026-12-17, and public since 0.9.2: anyone may read the code, send
  a pull request and install the builds. Only the owner pushes ([CONTRIBUTING.md](CONTRIBUTING.md)). Test copies run on the live bar by the rules in [AGENTS.md](AGENTS.md).
- The functionality is being reworked, not ported one for one.
- **The bar manager comes first.** The engine (hide, order, reveal) is the
  product; widgets sit on top of it.
- **Hidden items are revealed in a bar below the menu bar**, as the Menubar Bar
  does today, not by sliding items out along the bar.
- **All the current widgets carry over**: YouTube Music (Encore), Visualizer and
  Aurora, Service Status, Connection, Timeline, Workspaces, Mic & Camera and the
  live wallpaper. They arrive after the engine, one at a time.
- **Widgets are designed fresh** (2026-12-15): new code and new looks, with Menubar's as a
  reference only. No code is copied. The licence is GPL-3.0, chosen freely. **YouTube Music is
  first** ([docs/MUSIC.md](docs/MUSIC.md)).

## 2b. New: a bar of our own (from the StableBar reference)

Menubar today only tints the real bar (its Themes are colour schemes mapped onto
Thaw's appearance settings, about 0.6k lines). The new app should instead draw
its own bar, as StableBar does, and replace Apple's system items with ours.

Wanted, in Marcus's words:

- **Drawn themes** that replace the look of the whole menu bar: shapes, pills,
  gaps and colours, not just a tint. The reference gallery shows Classic,
  Catppuccin, Gruvbox, Léman, Nord, Notch and Phosphor. Since 2026-12-16 a look is colours times a
  style: fifteen palettes or two colours of one's own, drawn in one of eight styles:
  Liquid, Classic, Console, Instrument, Matrix, Blocks, Sticker and Broadsheet (2026-12-23). Each has its own typeface, panels and
  way to show a level, and every part of the bar is drawn the same way. One opacity makes the bar and the Timeline see-through.
  **Liquid is the main design** (2026-12-17, [docs/THEMES.md](docs/THEMES.md)): pieces hang from the screen's edge and run
  together, panels pour out of them, and the battery, the day and a song are levels of liquid. An update switches to it
  once and keeps the colours and opacity. The words come in three sizes, large as drawn, and in every style bold or
  not (2026-12-28). Its second release draws the sound panel and signing in too, and adds Tide, the
  Visualizer's third light: a sea at the foot of the desktop. The settings window is Liquid's in every style, and always in
  the same colours (2026-12-28).
- **Hide every system component and replace it with ours.**
- **One combined status pill** at the right holding battery, date and time, and
  Control Center, in a single piece.
  - Time expands to a clock panel: an analog and a digital clock, the month with a mark on days
    that have events, and what comes next. Its neon colours come from the theme. There are seven
    clocks to choose from, and Settings says whose calendars count. Just before an event the time
    counts down to it, with a button to join its call.
  - The battery shows its percentage inside.
  - Battery expands to a **consumption curve** (power use over time).
  - Control Center's controls live in the same pill.
- **A small bell at the pill's end** that opens Notification Center. It was a dot until
  2026-12-16, which read as one of macOS's indicator lights.

What this changes:

- The engine's job grows from "hide and order items" to "read every item, draw
  our own bar, and forward clicks to the real items".
- Apple's Clock, Battery and Control Center may not be hideable (Thaw treats
  some system items as anchored and non-concealable). If so, we cover them with
  our own bar and press the real item underneath when needed, for example to
  open Notification Center. All of this is unverified until researched (§5).
- Third-party items either stay real, restyled around, or become drawn copies
  that forward clicks. That is a major decision, open in §6.
- The bar below (reveal) becomes part of the theme, not a separate window.

Decided (2026-12-13):

- **Third-party items are drawn copies** in our bar, with clicks forwarded to the
  real items. This is the hardest option: it needs Screen Recording for pictures,
  must keep live items (clock-like text, badges, animated icons) fresh, and must
  never lose an item if capture fails. Delivery order (confirmed):
  first the theme, the combined pill and real items shown through; then drawn
  copies, item by item, with a fallback to the real item whenever a copy can't be
  trusted.
- **Changed 2026-12-15: third-party items stay real**, and the app moves them. Keeping
  drawn copies right takes a permanent recording, and with it macOS's recording dot on all
  day (docs/ENGINE.md D6). Hidden items gather at the left end under one cover. Only the
  reveal bar and Settings show pictures.
- **The app menus collapse behind a button** (a "⋯" at the left) that opens the
  front app's menus. How we read and open them is research item 13.
- **Changed 2026-12-16: the app's name and File stay out**, and the "⋯" has the rest. The Apple logo
  and the titles are drawn in the theme on one piece. Settings › Look also offers only the "⋯", or
  all the real titles. Where a cover has nothing on it, it looks like the bar (research 016, 020).
- **Open at login** (2026-12-17) is a switch in Settings › General, off until the person turns it on. Only the packed app has it.
- **Updates** (2026-12-17): it offers its own releases, in the right-click menu and Settings › General, and installs one at a click
  ([docs/UPDATES.md](docs/UPDATES.md)). It asks GitHub without a sign-in.

## 2c. New: a dock of our own

Approved 2026-12-17 ([docs/DOCK.md](docs/DOCK.md), [research/022](research/022-a-dock-of-our-own.md),
[research/023](research/023-a-dock-on-the-screen.md)). The first of its three releases is built (2026-12-19): the capsule, tiles,
hiding, the right-click menu, the Trash, the real Dock hidden, and Settings › Dock. The second and third came
together in 0.6.0 (2026-12-20): windows kept clear, previews and badges; folders, files and notices.
Other dock apps are the references, as StableBar is for the bar: what they do, never their code.

- **Meniscus draws a dock and hides the macOS Dock while its own is on.** One capsule, lifted off the bottom
  edge, the same on every display. Bottom edge only.
- **It is a switch in Settings › Dock, off until the person turns it on.** No update turns it on.
- **The real Dock's settings are saved first and put back exactly**: when the switch goes off, when the app
  quits, and at the next launch after a crash, so the Mac is left with no dock only between a crash and the next
  launch, and in the case that follows. A Dock found hidden already, by
  another dock app running or one that quit and left it so, is used as it is: nothing is written, kept or put back
  (2026-12-18). If that app shows it again on quitting, it is taken then and put back as usual (2026-12-19).
- **Always shown, with other apps' windows kept clear of it**, or hidden until the pointer reaches the bottom
  edge. Keeping clear means moving other apps' windows through Accessibility, which the app hadn't done before: only
  after the mouse is let go, only when one ends under the capsule, and with its height given back when the dock goes.
- Pinned apps, then running apps that aren't pinned, then folders and the Trash. No magnification.
- Window previews when the pointer rests on a tile, badges read from the real Dock, folders that open as a
  panel, and six notices above the dock.
- **Three settings**: size, which way it hides, and the hotkey that hides and shows it.
- **In three releases**, after the first Liquid release: the capsule, tiles, hiding, the menu, the Trash and
  the real Dock hidden; then windows kept clear, previews and badges; then folders and notices.
- **One process still** (§4): a controller of its own beside the bar's, not a helper app.

- **Widgets at the dock** (2026-12-21, [docs/DOCK.md](docs/DOCK.md#widgets-at-the-dock)): Workspaces and Music can each
  stand in a capsule of their own beside it, left or right, and the Timeline in a tube beneath it, each chosen in
  Settings › Widgets. They hide with it, give way before its icons shrink, and go back to the bar or the left edge
  while the dock is off.

- **Ten small widgets** (2026-12-22, [docs/WIDGETS.md](docs/WIDGETS.md)): one tile each in a tray beside the dock, or a small
  piece on the bar, with a card on a click. All are off at first. Smart home, a pet and business were taken out.

Later pages, not decided here: profiles, an AI
assistant and hiding from screen sharing. The last three go against "few settings, one process".

## 3. Inventory of what Menubar does today

What exists, so each can be kept, reworked, dropped or replaced. Dispositions are
proposals to confirm.

### 3.1 Menu bar engine (from Thaw)

| Feature | Proposed | Notes |
| --- | --- | --- |
| Hide and show items in sections (visible / hidden / always-hidden) | **? Rework** | The core. Rebuilt on our own engine. |
| Reorder items (drag; saved layout restored after changes) | **Rework** | macOS's own ⌘-drag for shown items, and it keeps the order; the app gathers hidden ones (ENGINE 4.9). |
| Item pictures in a bar of hidden items (Menubar Bar) | **? Rework** | Needs Screen Recording. |
| Search items from the keyboard | **? Keep** | |
| Hotkeys, show on hover/click/scroll | **? Decide** | |
| Profiles (layouts per situation) | **? Drop** | Large, rarely needed for one person. |
| Appearance: tint, borders, shadows | **Replace** | By drawn themes, §2b. |
| `thaw://` URLs, CLI, script hooks, Control Center controls | **Drop** | Public-app features. |
| Stand-in apps for Apple items (Focus, AirDrop…) | **? Decide** | Exists because macOS hides by owning bundle. |
| Settings in a child process, XPC capture, AX helper | **Drop** | One process instead. |

### 3.2 Menubar's own features (the fork)

| Feature | Lines | Proposed |
| --- | --- | --- |
| Desktop widgets framework (Desk): placement, edit mode, layouts per display set | 5.0k | **Keep, rework** |
| Service Status, Connection, Timeline widgets | in Desk | **Keep**; Timeline designed fresh ([design](docs/TIMELINE.md)) |
| YouTube Music player (Encore) | 5.9k | **Keep, designed fresh, first** ([design](docs/MUSIC.md)) |
| Visualizer and Aurora (Metal) | 0.6k+ | **Keep**, designed fresh ([design](docs/VISUALIZER.md)) |
| Live wallpaper | 1.5k | **Keep** |
| Workspaces (Spaces strip) and Mic & Camera lights | 1.1k | **Keep, via LeftBar**; Workspaces designed fresh ([design](docs/WORKSPACES.md)) |
| LeftBar (widgets on the left of the bar) | 0.5k | **Rework**: follow what blocks it |
| Make Room (shift items to fit) | 0.3k | **? Replace** by engine behaviour |
| Themes (colour schemes only) | 0.6k | **Replace** by drawn themes, §2b |
| Spacers | 0.1k | **? Decide** |
| Status icon (5-wedge pentagon) | 0.2k | **? Decide** |
| In-app updater | 1.0k | **? Decide**: only needed if there are builds to update |
| Setup, About, Diagnostics, Uninstaller | 1.4k | **? Slim down** |

## 4. Principles for "fluid"

Proposed; edit freely.

1. Every change of state animates, with one shared spring. No sudden jumps.
2. Things that get in each other's way move apart instead of hiding (the LeftBar rule).
3. Nothing waits on a poll: react to events, and read the live bar when needed.
4. One process and one observable store. No helper processes.
5. Few settings. A setting exists only if the right answer differs between people
   or displays; otherwise the app decides.
6. It never loses an item. If the engine can't do something, it leaves the bar alone.

## 5. Engine: open research

Each is an experiment recorded in `research/`, built only from observable
behaviour (Accessibility, the window list, the position file, System Settings'
menu bar switches).

Status after [research/001](research/001-observer.md) and
[002](research/002-watch.md): 1 is answered for reading but not for change
events (items refuse per-item notifications, so we re-read on signals and on a
timer); 4 is answered (read at once on app activation and again at about 150 ms);
7 is not, but Apple's Battery, Control Center and Clock are identifiable as
`com.apple.menuextra.*`. After [003](research/003-live-bar-experiments.md): 8 is
answered (forward a real click to the Clock; Accessibility press doesn't open
Notification Center); 9 is answered (live power draw is readable, history is ours
to record); 10 and 11 are partly answered (a click-through cover works on the
desktop; in full-screen Spaces it did not show). 7 is still open: the
`VisibleCC` flag did not hide Battery on its own, but the real per-app table is
identified (Control Center's group preferences, `trackedApplications`; 003 I). A status
item of our own does work, but on a full bar macOS puts it into its own overflow
(a « indicator; expanded, overflow items are drawn over the app menus and only then
appear in Accessibility): see 003 M. Battery power updates about
once a minute (003 L).

1. Can we list every item with its owner, bounds and order, live, without Screen Recording?
2. What changes when a Control Center switch is toggled, how fast, and can it be done on demand?
3. What does writing the position file do, and which writes are safe?
4. What decides the width of the app menus, and can we read their end live (for the LeftBar)?
5. How are items in a bar's overflow or behind the notch represented? (Answered in
   003 M for overflow: an indicator item, items listed only when expanded, drawn over
   the left side. The notch itself is untested.)
6. What is the smallest honest model of "hidden" that macOS allows?
7. Can Apple's Clock, Battery and Control Center items be hidden, or only covered?
8. Can Notification Center be opened from our own button (for example by pressing
   the real Clock item through Accessibility while it is covered)?
9. Where do battery power draw and charge come from, and how do we keep a history
   for the curve (macOS offers no stored history to read)?
10. Which Control Center controls can we offer ourselves with public APIs (Wi-Fi,
    Bluetooth, volume, Focus, brightness, now playing), and which need the real one?
11. What does a covering bar cost: window level and clicks, full-screen apps,
    auto-hide, the notch, Stage Manager, several displays, Mission Control?
12. How do we draw a third-party item faithfully: captured picture, or hide it and
    re-present it? How fresh can a picture be at low cost, and how do we forward
    left, right and modifier clicks?
13. How do we read the front app's menus (Accessibility menu bar) and open one
    from our button, including keyboard shortcuts and the Help search field?

## 6. Open questions

- Which Control Center controls do you actually use, so the pill offers only those?
- More new functionality beyond §2b?
- What should the bar below do when it opens: which gesture or click reveals it,
  does it hide again on its own, and how does it animate?
- Which engine features from §3.1 stay (search, hotkeys, appearance, stand-ins)?
- What do you most dislike about how Menubar behaves today, besides the LeftBar?
- Should the app be distributable later? (It changes licensing, updater and permissions.)
