# 003: experiments on the live bar

Date: 2026-12-13. macOS 27.2.1, one notched display, the current Menubar (a Thaw fork)
running and managing the bar. Marcus allowed a few minutes of control for tests.
Tools: `watch --frames`, `probe item | cover | press | click [cover]`, plus read-only
shell and API probes. Everything was undone afterwards. Third-party app names left out.

## Results

### A. A status item of our own: not tested (blocked)

`probe item` creates an `NSStatusItem`, widens it, and removes it, while
`watch --frames` logs every item's frame every 100 ms.

- As a bare command-line binary: the item never appeared in the bar or in
  Accessibility.
- As a small ad-hoc-signed `.app` in `~/Applications`: the same.
- The project notes say macOS 27 only treats a status item as the app's when the
  app is in `/Applications`. We did not install a test app there (it would put a
  program in a system folder and the running Menubar might file the new item in its
  saved layout), so **item add/remove behaviour is still unmeasured.**

Side finding: while a screenshot is being taken, macOS draws a recording dot at the
top right and the Clock moves 4 pt left (x 1336–1450 → 1332–1446), then back. The
dot's windows are the two 28 pt `StatusIndicator` windows seen in 001. A drawn bar
must leave room for this dot; it is drawn above everything.

### B. Covering an Apple item with our own window: works

An opaque borderless panel at `statusBar + 1` placed over the Clock's frame hid the
Clock completely (checked in a screenshot). With `ignoresMouseEvents = true` a mouse
click went **through** it to the real Clock.

### C. Opening Notification Center

- `AXPress` on the Clock (offered actions: `AXShowMenu`, `AXPress`) returned success
  and highlighted the Clock, but **Notification Center did not open** (checked at
  1.4 s and 2.5 s, by window list and screenshot).
- `AXShowMenu`: success result, nothing visible.
- A **real synthetic click** (mouse move, down, up through `CGEvent`) on the Clock's
  centre opened it: a "Notification Center" window at layer 23 covering the whole
  display (1470×956) appeared within 1.5 s. A second click closed it.
- The same click, with our click-through cover drawn over the Clock, opened it too.

So the corner button can work by forwarding a click to the Clock's position, even
while the Clock is covered. Posting the click moves the pointer, so the tool puts it
back; a button of ours should save and restore it too. Not tested: whether the click
works if the Clock is not at a fixed spot (it moves when items change), and posting
without moving the visible pointer.

### D. Apple's items: how macOS describes them (read-only)

`defaults read com.apple.controlcenter` shows, for Battery, BentoBox-0 (Control
Center), Clock, FocusModes, Sound and WiFi, an `NSStatusItem VisibleCC <name>`
flag (all 1 here) and `NSStatusItem Preferred Position <name>` numbers (Battery 162,
BentoBox-0 130, Sound 244, FocusModes 5497, WiFi 10675). Only Battery, Control Center
and Clock were on the bar, so on this Mac the large positions go with items that are
not showing. That state was written by Menubar's current engine, so it does not tell
us what macOS does on its own. We wrote nothing.

### E. Battery and system controls (public APIs)

- `ioreg -rn AppleSmartBattery`: Voltage (mV), InstantAmperage (mA, a negative
  value arrives as an unsigned 64-bit number), CurrentCapacity, CycleCount, plus
  `PowerTelemetryData`. Power draw = V × I: 6.9 W in one sample, 16.0 W in another.
  Six samples one second apart were identical, so the gauge updates slower than
  once a second.
- IOPS (`IOPSCopyPowerSourcesInfo`) gives capacity, charging, time to empty and a
  "Current" key, without parsing `ioreg`.
- macOS keeps no battery history we can read. `pmset -g log` has charge % only at
  sleep and wake events (57k lines, sparse). **The consumption curve means recording
  our own samples.**
- Wi-Fi: `CWWiFiClient` reads power state (SSID would need Location permission).
- Volume: CoreAudio reads the default output's volume and it is settable.
- Focus: `~/Library/DoNotDisturb/DB/Assertions.json` was readable here (top-level
  keys `data`, `header`), but the tool may have Full Disk Access, so this needs
  rechecking from a fresh app.
- Not tested: brightness (private APIs), Bluetooth, now playing, a Control Center
  panel of our own.

## What it answers in the spec (§5)

| # | Question | Now |
| --- | --- | --- |
| 8 | Can Notification Center be opened from our button? | **Yes**, by forwarding a real click to the Clock, even under a cover. Accessibility press does not do it. |
| 9 | Battery data and history | Live draw from IORegistry/IOPS; **history is ours to record**. |
| 10 | Which Control Center controls with public APIs | Wi-Fi, volume readable/settable; Focus readable (to recheck); brightness, Bluetooth, now playing untested. |
| 11 | Cost of a covering bar | Basic cover and click-through work. Untested: full-screen apps, auto-hide, Mission Control, Stage Manager, second display, the notch. The recording dot sits above any cover. |
| 7 | Can Apple's items be hidden | Still open. The `VisibleCC` flags are the likely lever; writing them is the next experiment. |

## Round 2 (same day, with Marcus's go-ahead)

### F. Status item from `/Applications`: still never appeared

The probe, signed ad hoc and installed as `/Applications/FluidProbe.app`, ran its
add, widen and remove cycle (the log says each step happened), and `watch --frames`
scanned for new apps every 0.5 s. No item showed in the bar, and no extras bar ever
appeared for the probe in Accessibility. So being in `/Applications` is not enough
here. Candidates, none tested: the running Menubar hides items it doesn't know; macOS
asks for approval of a new app's item (System Settings › Menu Bar); the item needs a
proper Developer ID or development signature rather than ad hoc.
Cleanup: the app was removed; Menubar's and Control Center's saved settings had no
trace of it (checked by diffing an export before and after). Item add/remove
behaviour remains unmeasured.

### G. Full-screen Spaces

With the display setting on this Mac, the menu bar **stays visible in a full-screen
Space** (screenshot), and the Window Server's "Menubar" window did not move: three
windows at y 0, h 33, one on screen before, during and after. So that window can't
be used to tell whether the bar is showing.
Our cover (a panel placed over the Clock) did **not** appear in the full-screen Space
with any of: `.fullScreenNone`, `.fullScreenAuxiliary`, and `.fullScreenAuxiliary`
at the shielding window level, even though the panel's occlusion state said
"visible" (so that flag is misleading). The cause isn't isolated. A covering bar may
not be able to cover the system bar in full-screen Spaces, so there it would have to
step aside or let the real bar show. Auto-hide was not changed or tested.

### H. Apple item visibility flag

Writing `NSStatusItem VisibleCC Battery` = false in `com.apple.controlcenter`, then
reading Accessibility every 100 ms and taking a screenshot 2.5 s and 8 s later,
changed nothing: Battery stayed on the bar and in the item list. The flag was put back
(true) and checked. So that key alone does not hide an Apple item live. Not tried:
logging out or restarting the Control Center process, or the matching `-currentHost`
key (the only Control Center key in that domain was `BatteryShowPercentage`).
Related read-only finding: the Clock's own settings are in
`com.apple.menuextra.clock` (`ShowAMPM`, `ShowDate`, `ShowDayOfWeek`).

### I. Where macOS keeps "allowed in the menu bar", and what it did with our probe

Control Center's group preferences file
(`~/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist`,
the one Thaw's source says its Native hiding method asks the user to pick) was
readable from the tool. It holds `showSpotlight` and `trackedApplications`, a
binary plist inside the plist. That is a Swift dictionary written out flat, as
alternating entries: a key `{bundle: {_0: <bundle id>}}`, then a value
`{isAllowed: Bool, location: {bundle: …}, menuItemLocations: [{bundle: …}]}`.
28 apps were tracked, all `isAllowed = true`. Read only; nothing was written.

**macOS did register our probe.** `com.marcuslai.fluidprobe` is in the table with
`isAllowed = true` and a `menuItemLocations` entry of the form
`adhocBinary: relative file:///…/FluidProbe.app/Contents/MacOS/probe`. So the system
accepted the item and its owner; it just never showed in the bar or in Accessibility.
(The entry is still in the file: it is macOS's own record, so it will probably show
as FluidProbe in System Settings › Menu Bar. We did not edit that file.)

Why it isn't visible is open. Menubar (the running Thaw fork) has a "Hidden" divider
at x 1038, and new items normally land left of it, which hides them; items that are
hidden also aren't in the Accessibility list. That fits what we saw, but we could not
confirm it: Menubar kept no record of the probe in its settings or support folder
(grepped), and the unified log had no message mentioning it.

### J. Menubar's reveal bar

A real click on Menubar's icon (x 1227) opened a floating bar of its own below the menu
bar, to the right, holding about eight hidden items (Wi-Fi, volume and others) as
icons. It closed on its own a few seconds later, before the next test could use it,
so we could not look for the probe in it. The click did not change the Accessibility
item list at all: the reveal bar is Menubar's own window, not items sliding back onto
the bar. That is the "bar below" pattern from the spec, working today.

### K. Why our own item still doesn't surface: what's ruled out

Each of these was tried with the item held for up to 25 s and `watch --frames`
scanning for it, and none produced an item in the bar or in Accessibility:

- bare command-line binary; ad-hoc-signed `.app` in `~/Applications`; the same in
  `/Applications`;
- the same `.app` signed with the Apple Development certificate in the keychain
  (Team ID present);
- with Menubar's reveal bar open while the item was alive: the bar showed eight
  icons and none was ours (so it is not sitting in Menubar's hidden section, at
  least not one that bar lists).

macOS did accept it (section I). Not ruled out: Menubar's per-app hiding catching
a new app; an approval step in System Settings › Menu Bar; something about how
`NSStatusItem` must be created on macOS 27 (for example a scene or an activation
step we skip). That was then settled by running the test with Menubar not running: see M.

### L. Battery and controls, more detail

- Battery numbers from `ioreg` were **constant for 42 s** sampled every 2 s
  (V 11665 mV, I −698 mA, 8.14 W), and the `PowerTelemetryData` counters did not move in
  6 s. Across the session, spot readings did differ (6.9 W, 16.0 W, 8.1 W). So the
  gauge refreshes slowly, on the order of a minute. A consumption curve built this way
  has about one point a minute; a faster curve would need another source.
- Brightness: readable (0.875) through the private `DisplayServices` framework with
  `dlopen`/`dlsym`. Private, so it may change between releases.
- Now playing: the private `MediaRemote` call returned nothing in 2 s (either nothing
  was playing or it is restricted to entitled callers).
- Bluetooth: `system_profiler SPBluetoothDataType` reports state On, without
  any permission prompt.

### M. Answer: macOS 27 has its own overflow, and our item was in it

Marcus quit Menubar for the test. Findings, with the probe (Apple Development signed,
`/Applications`) held for 25 s and `watch --frames` running:

- Without Menubar, Accessibility lists **13 items**, including a new one from
  MenuBarAgent: title "Show Hidden Menu Bar Items", identifier
  `menu-bar-overflow-indicator`, 18 pt wide at x 868.5, drawn as « at the left end of the
  status items. The right-hand area (notch edge 824.5 to 1470) was full, so macOS had
  collapsed what didn't fit behind it. With Menubar running this indicator did not
  appear in the list.
- The probe's item did not show on the bar or in the list while the indicator read «.
- A real click on the indicator turned it into » (identifier
  `menu-bar-overflow-indicator-expanded`, title "Hide Menu Bar Items"). The list grew
  to **17–18 items** and the probe's item appeared: "◆ widened 12345", 132 pt wide, at
  **x 349–481**, which is in the area where the app menus are. So expanded overflow
  items are drawn **over the left side of the bar**, where the front app's menus sit,
  and hidden-by-overflow items are **not in Accessibility until expanded**.
- Clicking again collapsed it (13 items). The test app was removed.

So the earlier failures were not about signing or location: a new item on a full bar
goes to the overflow. This also explains why Menubar's own hidden items could not be
told apart from "never created".

Consequences for the design:
- The bar's capacity is a hard limit (about 645 pt right of the notch on this display).
  The engine must know it, and know that adding an item can push another into overflow.
- The LeftBar must also deal with expanded overflow drawing items over the app menus.
- A drawn bar of our own (spec §2b) sidesteps this only if it takes over drawing; with
  real items it has to live with it.
- Reading all items means expanding the overflow (a click on the indicator) or finding
  another way to list them; the state it leaves behind has to be restored.

### Not done

Auto-hide (the setting's values weren't verified, and changing it moves the whole bar),
Mission Control, Stage Manager, and a second display (only one is connected).

## Next

1. Find out why a new app's status item doesn't surface. Look for the probe in System
   Settings › Menu Bar; sign it with the Apple Development certificate (there is one in
   the keychain, "Apple Development: …(8N4ZG9QC9Z)") and retry; and try with Menubar's
   hiding off or its Hidden divider moved, to rule it in or out.
2. Find what actually hides an Apple item, starting by toggling it in System Settings
   by hand while `watch --frames` and a `defaults` diff run, to see what changes.
3. Isolate why our cover doesn't show in full-screen Spaces (own window level and
   behaviour matrix, with the app a regular, signed, activated app).
4. Cover tests on a second display and in Mission Control.
