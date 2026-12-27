# Themes: design

Status: approved 2026-12-17, with both picks and the calls below. The first of the two releases is 0.3.0: the bar, its panels, the
Timeline, the player, and the switch to Liquid. The second is written and is to be 0.4.0: Settings, the sound panel, signing in,
and Tide. `MENISCUS_LOOK` tries it without saving anything ([DEVELOPING](DEVELOPING.md#try-it)).

**What and why.** The whole app gets a cooler look. **Liquid** becomes the main design. **Instrument** and **Blocks** become
themes beside it, and the five styles of today stay. The draft has them all:
Meniscus, a cooler look.

**How, as you chose: shared parts.** Each theme brings its own pieces, panels, buttons, sliders and gauges, and every screen is
built from those. A theme replaces a whole screen only where it really differs, like Instrument's day ruler. It takes more
work up front, and then a new widget works in every theme.

```
Settings › Look        colours  ×  theme
                                     │
the screens            clock · battery · hidden icons · Timeline · player · sound · Settings
                                     │  say what to show, never how it looks
the parts              piece · panel · button · switch · slider · gauge · row · …
                                     │  each drawn once for every theme
the drawing            today's five styles │ Liquid │ Instrument │ Blocks
```

**How it's proven**, by three means this repo already has: tests in `BarModel`, the pictures of `--panels`, and a run on the
real bar.

**Verdict: Go.** Both questions below are answered.

## Decided 2026-12-17

**1. What does the update do to the look you have now?** You have chosen a style, and an update normally leaves a choice alone.

- [x] **It switches to Liquid and keeps your colours and opacity** (my pick). The clock's face becomes the Liquid one too. You
      see the new design at once, and the way back is one click in Settings › Look.
- [ ] It changes nothing, and you choose Liquid yourself. No surprise, but the main design stays out of sight until you do.
- [ ] Other:

**2. When do you get Liquid?** It's the largest change since the first version.

- [x] **In two releases** (my pick): first the bar, its panels, the Timeline and the player, then Settings, the sound panel and
      Tide, the Visualizer's new light. Faults on the real bar show earlier. Until the second, Settings looks as it does now.
- [ ] In one, when all of it is done. Nothing is ever half new, but you wait longer and more can go wrong at once.
- [ ] Other:

## The designer's calls

Approved with the page, not decided one by one. Most came up in the code, or when a fresh reader checked this page, and the draft
doesn't show them.

- **Order:** Liquid, then Instrument, then Blocks, each with a release of its own.
- **The five styles keep drawing exactly what they draw now**, to the pixel. This held until they became one, Classic
  (2026-12-23), and for Settings until it got one look for every style (2026-12-28, see below).
- **The liquid moves only when something changes**, to save battery. So the bubbles the draft shows while charging rise for a
  few seconds when the charger goes in and at each new percent, and not all the time.
- **The draft decides how things look, the app what they say.** The battery's temperature and health become two cards side by side,
  as drawn. But the draft's shorter labels, and its "in 3 h 51" before an event that is hours away, stay out. One exception came
  up in building it: under "Up next" an event of today doesn't say "Today", as drawn, since there was no room for its time beside it.
- **Hours nobody measured are a guess**, in the battery's tank as in its curve: the Mac slept, or the app wasn't running. The liquid's
  surface is dashed there. It can't simply be fainter, as the words in it wouldn't read.
- **What fills up behind words is as strong as they can stand.** An event's row and the week are filled at about a third. Where a
  theme's text wouldn't reach 4.5 on that, with a yellow calendar for one, they're filled more faintly.
- **What a panel pours from turns solid while it's open**, the icons' piece with the pill, as they're one body. At your opacity
  they're see-through and the panel isn't, so there would be a line between them. Both turn solid together as the liquid runs out;
  in 0.3.0 the pieces did at once, which looked like a jump.
- **A panel lets go when its bar leaves.** With a bar that hides itself, an open panel stays behind. It then closes over at the
  top, like a drop that has come loose.
- **The desktop that shows has a light around its icons** (2026-12-17, your call). As drawn it hung 6 pt below the bar with a line at
  its foot, which took room from the desktop. Now nothing of the bar goes below it.
- **The battery fills from the left** (2026-12-17, your call), not from the bottom as drawn, so its length is the charge,
  down to a sliver below 15%.
- **Pieces side by side have one straight lower edge** (2026-12-17, your call), without the small notch between them that was
  drawn. The desktops are one piece too.
- **The player opens as it does now**, without a neck: it has a window of its own kind, with a web page in it. Its card on the desktop
  is as drawn, 372 × 120 for 300 × 126, plus the two buttons the draft leaves out: Search, and the one that unfolds it.
- **The Timeline keeps its order**, the hours at the screen's edge and the events on the inside, where the draft has them the other way
  round. An event is then right beside its card. Its bar has a rim, as it may have the liquid's own colour: light for what is on or
  under the pointer.
- **On a background of one's own that text only just reads on**, liquid behind text gets darker under light text, or lighter under dark
  text. As faint as its own colour would have to be there, nobody would see it.
- **Around the card's neck the tube isn't see-through**, for the reason the pill isn't while a panel hangs from it.
- **Tide**, the Visualizer's new light, is a sea at the foot of the desktop. It stands higher the fuller the music is, with long
  swells for the bass and ripples for the treble. After the music it lies still and low, as one picture, as Aurora does.

---

<details>
<summary><b>Goals, and what this isn't</b></summary>

**Goals**

- Liquid on every surface the draft shows, at the real sizes: the bar, the clock, the battery, the hidden icons, the
  Timeline, the player, the sound and Settings.
- Every theme works in every colour set, two colours of your own included, see-through or solid.
- A new widget is written once and looks right in every theme.

**Not part of it**

- Themes made by the person, or loaded from files.
- YouTube Music's own pages, which keep getting the colours only, and the right-click menus, which stay macOS's.
- A light version of its own. All fourteen palettes are dark, and a pale background of your own goes on working.
- New things to do. The same buttons do the same as before.

**What would make it a failure**

- A real icon that is hidden, or can't be clicked, because of a shape.
- One of the five styles looking different by accident.
- A bar that goes on drawing itself while nothing changes.
- A theme whose text only reads in its own colours.

</details>

<details>
<summary><b>Constraints from the app as it is</b></summary>

- The bar is several small windows: one behind the real icons, covers over what is hidden, and the pill, the widgets and the
  panels above ([ENGINE 4.2](ENGINE.md)). No window may cover a real icon, so a shape that runs from the icons into the pill can't be
  drawn in one window.
- The pill is exactly as wide as the real Battery, Control Center and Clock under it. On the built-in display that's 210 pt, with 4 pt
  between it and the icons. Width to spare goes between its parts, not to its ends, and the date is as long as fits (2026-12-25).
- Covers hide what is under them with macOS's glass when they're see-through, and the window behind has a hole there.
- When a window is behind the bar, macOS fills the bar itself. Nothing is drawn behind the real icons then.
- One panel is open at a time.
- Everything on the bar ticks once a second at most. A clock hand that glided took a fifth of a core.
- macOS 15 is the oldest version it runs on. Only its glass differs there.

</details>

<details>
<summary><b>Approaches</b></summary>

| | What it is | For | Against |
| --- | --- | --- | --- |
| **Shared parts** (your choice) | Screens are built from parts, and each theme draws the parts | A new widget works in every theme. A difference has one place. | All of today's screens have to be taken apart first, with nothing to see for it. |
| Shapes only | Themes change the outline, font and colours of today's drawing | Quick | Liquid would lose what makes it liquid: the tank, the tube, the filling rows and the pour. |
| Every theme has its own screens | Nothing shared | Total freedom | Seven screens for each theme, and every later change made again in each. Ruled out. |

</details>

<details>
<summary><b>The parts</b></summary>

A part is told what to show and what to do: a value, a name, an action. It isn't told which screen it's on, and the screen doesn't
ask which theme is chosen. Names are working names.

| Part | Today | Liquid |
| --- | --- | --- |
| **On the bar** | | |
| Piece | Rounded box, with or without a glow | Hangs from the screen's edge and runs into its neighbours |
| Light on the desktop that shows | Accent-coloured box that slides | The same in the liquid's colours, inside the one piece all desktops lie on |
| Battery | Outline with a level | Capsule that liquid fills from the left, and a number in two tones |
| Microphone and camera | Dots | Drops, in the same orange and green |
| Song in the bar | Title and Play | The same, with the song filling the pill's foot |
| **Panels** | | |
| Panel | Box with a glowing edge, fades in | Poured from the pill or the arrow |
| Button, wide and small | Grey box, glowing capsule | Soft capsule, liquid capsule |
| Event row | Coloured bar beside it | Fills up in its calendar's colour as the event goes by |
| Week and day in the calendar | Glowing capsule on today | This week is a tube, filled up to today |
| Line for now | Glowing line | Surface of the liquid |
| **Gauges** | | |
| Charge and where the power goes | Number, curve, three boxes and lines | Tank, three vessels and pipes |
| Level over time | Filled curve | Filled curve with a liquid surface |
| Reading with a name, like the temperature | A line | A card with a small gauge, two side by side |
| Progress of a song | Line | Tube |
| **Controls** | | |
| Switch, slider, choice of a few, pop-up | The player's own | Small vessels and tubes |
| Equalizer's ten bands | Ten sliders | One surface with ten floats (see below) |
| **Timeline** | | |
| Ruler | Glass with marks | Tube that drains as the day goes by |
| Event card | Box beside it | Joined to the tube by a neck |
| **Settings**, in every style | | |
| Group, line, list row, footnote | As in Liquid | Cards |
| Style and widget to choose | As in Liquid | Their names with a small picture of each |
| The app's name and version | As in Liquid | A vessel with both in its liquid |
| **Everywhere** | | |
| Text | macOS's font | Its rounded font, heavier (or not, see below) |
| Measures | Today's | Larger rows and corners |

Rules for every part, in every theme:

- VoiceOver says the same as today, and what the keyboard reaches today it still reaches. Settings is where this takes work:
  macOS's controls bring it along, and our own have to be given it. `--panels` compares what Classic and Liquid say in the sound
  panel and signing in, and warns. It did so for Settings too while that had macOS's form, the last time on 2026-12-28 without
  a difference: a new line there has to be listened to.
- **Settings looks the same in every style** (the owner's choice, 2026-12-28): Liquid, in Meniscus's own colours, solid and
  with large bold words (`Theme.settings`). What is chosen shows in the small bar in it, in the pictures of the styles, in the
  first of the clock's faces, and on the real bar and dock. Until then the window was drawn in the style it was opened with, in
  three quite different ways. It also compared only the kits, so that among the six cut styles it changed with the choice, and
  changed back with the size of the text. `--panels` keeps the window open on General, Icons, Widgets, Dock and a widget's page
  while it tries other styles, and warns if anything there changes. It is 712 pt high, or as high as a lower display has room
  for, and scrolls.
- With Reduce motion everything goes to its place at once, as now.
- The words are drawn large, and may be made medium or small in Settings › Look, in every theme (`TextLook`, 2026-12-17). Large
  figures shrink more than words do, and nothing below 9.5 pt is made. Bold text makes every style a step heavier than it was
  drawn (2026-12-28; before, it did so only in Liquid, which without it is a step lighter). Pieces keep their places and the
  panels their widths. The clock's faces follow it too, and the liquid face is lighter without it only in Liquid. In Classic
  the sound and signing in keep the sizes they had.
- Text on liquid is black or white, as on today's glowing buttons, and reads at 4.5 or better on all three glow colours. The
  fourteen palettes pass that now. Two colours of your own may not: from pure blue the liquid gets so dark in one place and so
  bright in another that neither reads (2.4 at best). Liquid then lightens its own glow until black does.
- A theme that lacks a part doesn't compile, so none can be forgotten. That is why Instrument and Blocks only join the list
  once they're built.

**The same in every theme:** which things are where, the words, the icons, the six clock faces, and the Visualizer's lights. The
new clock face (Liquid, the seventh) and the new light (Tide) can be chosen with any theme.

**Whole screens a theme replaces:** for Liquid none. For Instrument the Timeline, perhaps, as a ruler under the bar. That's
decided when it's built. For Blocks none so far.

**Not in the draft:** the player's search and browse strip, and signing in. They have the same buttons and rows.

**The equalizer's surface** goes through every float and never swings past the two beside it, so what is seen is what was set. A pull
stays with the band it began on, and a double-click puts that one back to 0. The older drawing has a figure over every band; here the
float that is pulled or pointed at shows its own. Off, the surface lies level and faint, and the floats stay where they will be again.
The tank is 150 pt high as drawn, and 194 while there is nothing to say under it. The strip with the song stays
above the panel, as in every theme.

</details>

<details>
<summary><b>Liquid on the bar</b></summary>

Nothing moves: every piece keeps the place and width it has today, so what is worked out about hiding and covering icons stays
as it is. Only the outline changes.

- **A piece hangs from the screen's top edge** and ends 3 pt above the bar's lower edge, so 30 of 33 pt on the built-in
  display. The lower corners are 13 pt round. Text stays centred on the bar, level with the real icons.
- **Its sides** depend on what is beside it:

| Beside it | The side |
| --- | --- |
| Nothing for 20 pt | Flares out into the screen's edge, 10 pt wide, like water climbing glass |
| A real icon with no piece behind it, nearer than 10 pt | Goes straight up. A flare never reaches over an icon. |
| Another piece, nearer than 20 pt | They run together, with one straight lower edge |
| The camera notch or the screen's end, nearer than 10 pt | Runs straight into it |

  So the icons and the pill, 4 pt apart, are one body of water, and so are widgets that sit side by side.
- **When macOS has filled the bar**, the real icons have no piece. The pill's side towards them goes straight up, and the hidden
  icons open without a neck, as there is nothing for them to pour from.
- **One outline, several windows.** The outline of everything that runs together is worked out once, for the bar as a whole,
  and each window draws the stretch that lies in it. The gap between the icons and the pill is drawn behind the icons: a window
  takes the clicks even where it's clear, and the last icon may end a point before the pill begins. While a piece moves to another place it's on its own, and it joins its
  neighbour when it arrives: windows and what is drawn in them don't move in quite the same way.

**The pour.** A click on the battery or the clock lets the pill run down into the panel, which is right-aligned to it and stands where
panels stand today, 6 pt under the bar. The arrow runs down into the hidden icons in the same way. The content comes in as
the liquid arrives. Closing is quicker. Clicks, Escape and opening another panel work as now: the one that was open runs back while the
next one comes. Where several arrows are on the bar, the icons stay with the one that was clicked. On a display that isn't high enough
the clock's list gets shorter. What is clear in a panel's window, beside its neck and round its corners, leaves the clicks to what is under it.

**At rest** it's a still picture. What sets it moving: a panel that opens or closes, a switch of desktop, a switch or slider
that is used, a new battery percent, the charger. Once a minute the Timeline and the rows that fill up take a step.

</details>

<details>
<summary><b>What is saved</b></summary>

Only in the app's own preferences. Nothing in here links to anything else.

| Key | Holds | Change |
| --- | --- | --- |
| `barStyle` | The style, by name | New value `liquid`, later `instrument` and `blocks`. An older version that meets one falls back to the colours' own style. |
| `theme` | The colours, by name | New value `meniscus`: the colours of the app's icon. |
| `clockFace` | The clock's face | New value `liquid`. |
| `visualizer` | The light on the desktop | New value `tide`. |
| `opacity`, `customBase`, `customAccent` | | None. |
| `textSize` | How large the words are: `small`, `medium` or `large` | New (2026-12-17). Without it they are large, as drawn. |
| `textBold` | Whether the words are a step heavier, in every style since 2026-12-28 | New (2026-12-17). Without it they are. |
| `metLiquid` (my name) | Yes, once the switch to Liquid has been made, so that it happens only once | New, only with the first answer to question 1. |

The switch is made when the app starts on the bar (`meetLiquid`), and not while `MENISCUS_LOOK` is set. Who never chose colours or a style
can't be told from a new install, so both get the Meniscus colours.

A new install starts in Liquid with the Meniscus colours, and both are saved at the first start. Otherwise the first click on
other colours would leave Liquid, since every palette has a style of its own until one is chosen.

The contrast of the Meniscus colours, worked out today: text 16.8 and second text 8.7 on the pieces, where 4.5 is asked, and
black on the glow's darkest colour 6.1.

In the code the five styles become six with Liquid, beside the fourteen palettes, which become fifteen. Any palette goes with any
style, as now.

</details>

<details>
<summary><b>How it's tested</b></summary>

| Where | What it catches | What it misses |
| --- | --- | --- |
| **`BarModel` tests** (there already) | An outline that leaves a piece or a real icon uncovered, crosses the notch, or joins what should be apart. Text that doesn't read, in every palette and theme. A saved look that gets lost, or switched twice. | How it looks |
| **Pictures from `--panels`** (there already) | Any change to what the five styles draw, byte for byte, while today's screens are taken apart. Liquid in every palette, looked at by eye. | macOS's glass, which isn't drawn off screen, and movement |
| **The real bar**, by hand, as the repo's instructions say | Joins between windows, see-through on real wallpaper, the pour, clicks near the flares, the cost at rest | A second display or macOS 15, unless they're at hand |

**Byte for byte needed three things first**, before any part was moved, and has had them since 0.3.0:

- *A fixed moment.* Two runs a minute apart gave 45 of 116 pictures identical. The other 71 all show the present moment.
- *What is missing.* The player, the sound panel, the song in the bar, the desktops and the microphone and camera lights have no
  picture yet, and nothing is drawn see-through.
- *A picture for each style.* Some show all the styles or every choice in Settings together, and would change with each new one.

**Cost at rest.** A still picture should cost nothing, so what is counted is how often our pieces draw themselves while nothing
changes: in Liquid no more often than in Neon. The share of a core is measured too, in turns with Neon on the same day. But
it swung between 0.8 and 1.6% within one build ([research/019](../research/019-what-the-app-asks-too-often.md)), so it only shows a large
difference.

</details>

<details>
<summary><b>On the real bar</b></summary>

Liquid ran in place of the released app on 2026-12-17, on a built-in display with a notch and an external one, while the Mac was in use.

| Looked at | Seen |
| --- | --- |
| Joins, flares and the drop under the desktop that shows (both joins and drop have changed since, see above), see-through and solid | As drawn, with no seam where the pill runs into the icons |
| Which window a click would reach, asked from macOS | The real icons' places are theirs up to the pill, and under the drop it's the window there |
| Draws in a quiet minute | 6 in Liquid and 6 in Neon: battery, clock and pill, twice each |
| Share of a core over four minutes | 0.8 to 1.7% in Liquid (four turns), 1.3 and 2.4% in Neon (two). No difference to be seen. |

The finished first release ran for a quarter of a minute later that day, on the external display, see-through at 40%:

| Looked at | Seen |
| --- | --- |
| Clock, battery and hidden icons, opened one after the other | Each pours from its piece, with one neck and no seam, and the pieces it hangs from turn solid |
| Which window a click would reach beside an open panel | Between the bar and the panel only the neck is ours |

The fix for what shone through it ran twice for half a minute on the same day, see-through at 5%
([research/024](../research/024-a-see-through-bar-on-film.md)):

| Looked at | Seen |
| --- | --- |
| Four changes of desktop | The next bar comes in with ours on it, once its desktop has been seen. After the landing it was drawn twice: for up to a second at first, for 0.10 to 0.15 s the second time. What was left has been fixed since (4 to 11 ms on a made-up bar) and not looked at again |
| The hidden icons, opened | The pieces and the panel turn solid together |

The second release ran twice, on both displays, with the person's own settings
([VISUALIZER.md](VISUALIZER.md#4-on-the-real-desktop)):

| Looked at | Seen |
| --- | --- |
| Tide alone, 41 s on 2026-12-17, with a made-up tune at a fiftieth | It rose with the tune and lay still again about six seconds after it. 0.0% of a core at rest, about 5% while it moved |
| The whole packed app with Tide, 27 s on 2026-12-18 | Settings, opened from the pill's menu, came in front in Liquid at 600 × 712, and closing it gave the front back to the app that had it. 1.0% of a core at rest in its first seconds, 7.4% with the tune |

**Not tried in the second release:** Settings by hand (the keyboard, dragging an icon, the pages other than Look), the sound panel
and signing in on a real desktop, the equalizer with real music, Tide with real music.

**Not tried in the first:** the Timeline, its card and the player on a real desktop (only in pictures and in windows nobody sees), a panel as it closes
(the desktop was switched meanwhile), the switch in an installed copy (only with preferences that were thrown away), clicks and hovering
by hand, the light sliding to another desktop, pieces moving past each other on the real bar (only in a made-up one), the bubbles, a
pale wallpaper, macOS 15.

</details>

<details>
<summary><b>To find out first, by experiment</b></summary>

Both are written down in `research/`, and use made-up pieces in windows of our own, before anything depends on them.

1. **Do the windows keep together while the liquid moves?** The neck starts in the pill's window and goes on in the panel's, and a
   piece that arrives joins one in another window. If they're a frame apart, a line flickers between them. *If so:* the
   panel's window reaches up behind the pill and draws the moving edge alone, and the pill only its content.
   **Answer** ([research/021](../research/021-liquid-joins.md)): they don't always. In 37 of 120 pours one picture was wrong; with the panel's
   window drawing all of it, in none of 117. So it does, and the pill keeps its own piece on top.
2. **Do a see-through piece and the bar's window meet without a seam** where they run together, on a pale and a dark wallpaper?
   *If not:* a notch between them, so that they touch only at the screen's edge.
   **Answer:** yes, wherever macOS's items lie under the pill, as they always do: at most 3 of 255 apart, and no line.

</details>

<details>
<summary><b>The order of the work</b></summary>

The plan cuts these into tasks.

1. The two experiments.
2. The pictures take a fixed moment, and show what they leave out today. Then today's screens are taken apart into parts,
   with every picture unchanged.
3. Liquid on the bar, then its panels with the clock's new face and the pour, then the Timeline and the player. *The first
   release, if you choose two.*
4. Settings, the sound panel and Tide. *The second.*
5. Instrument, then Blocks. Their desktop and battery panel are drawn again first: the draft still shows those at made-up
   sizes, without the notch.

</details>

<details>
<summary><b>Left to the builder</b></summary>

- Names, files, and how a part picks its drawing, as long as a missing one doesn't compile.
- Exact curves, the length of the pour, and the soft shadow the draft shows under pieces and panels.
- How much of the 20 pt rule survives on a lower bar without a notch.
- How Settings shows the styles to choose from, as long as each has a small picture, as in the draft.

</details>

## Colours by level

What has a good end and a bad one is green, yellow and red, in every theme, unless it is turned off under Settings › Look. Then it is
in the theme's own colours, as before. `Look.levels` says so, `BarModel/Levels.swift` where each begins and ends, and
`App/LevelViews.swift` draws it.

| What | Green to | Red from |
| --- | --- | --- |
| The charge | 70% and more | 15% and less |
| The battery's health | 88% and more | 65% and less |
| CPU, graphics | 45% | 95% |
| A disk | 75% full | 97% full |
| The chip, the battery | 60°, 30° C | 100°, 42° C |
| What the Mac draws | 45% of its highest lately, or of 40 W | 95% of it |

- A graph has each moment in the colour of its own value. A bar or a vessel runs up to the colour it stands at.
- Memory follows macOS's own pressure, normal, warning or critical, and not how full it is: a Mac at ease fills most of it.
- The adapter is green until the battery has to help it. What charges the battery is green.
- The network has no bad end and keeps the theme's colours. The number beside each says the same as its colour.

## Six more styles, and one Classic (2026-12-23)

**Go.** Drawn on Meniscus, new styles. You chose all six, built in turn, and that
Islands, Neon, Solid, Outline and Flat become one style, **Classic**, without a choice of edge. That replaces what is said above of the
five keeping what they draw, and Instrument and Blocks are built as drawn there, not as in the first draft.

| Style | The bar | Typeface | A panel | A title | A level |
| --- | --- | --- | --- | --- | --- |
| Console | One strip | SF Mono | Square, a line set in | Set into the line | Cells |
| Instrument | One strip, its lower edge the day as a ruler with a needle | SF, condensed | 12 pt round | Small capitals | Scales and dials |
| Matrix | Capsules | SF Mono, large figures of dots | 30 pt round, black by its colours | Small capitals | Dots |
| Blocks | One strip of colour fields that touch | SF, compressed, heavy | Square, fields that touch | On its field | The field fills |
| Sticker | Pieces with a thick line and a hard shadow | SF, expanded, heavy | The same | A tab of its own on the top edge | A thick bar |
| Broadsheet | One strip, thin rules between | New York | Square | Under a double rule | A thin line |

**How.** The six share one new set of parts, the kit `cut`. A `Cut` (`BarModel/Cut.swift`) describes a style, and the parts in
`App/CutParts.swift` draw what it says; only what one style alone has, as a dial, is a drawing of its own. Where the words and their
places are Liquid's, its parts are used and only what they are made of differs.

**Calls of the designer**

- **Classic is what Islands was.** Whoever had one of the five gets it, with their colours. A stored name of the five is read as Classic.
- **Every style works in every colour set.** The canvas shows each in one.
- **No font files.** All six typefaces come with macOS 15. Matrix' dots are drawn.
- **Words keep their case,** except Console's titles, buttons and names of its own, which are small, and Instrument's and Matrix' titles,
  which are capitals. A song, an event, a city, an album or the app beside a title is never changed.
- **macOS's icons stay macOS's.** Only what is behind them is ours.
- **The Timeline stays on the desktop's edge** in all six. Instrument's ruler of the day on the bar is besides it.
  The pieces on the bar end above the ruler. Where macOS fills the bar itself, as with a window right behind it, there is none.
- **The settings window** is Liquid's in all six (2026-12-28). Before, it was made of each style's parts.
