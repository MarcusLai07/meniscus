[‹ Meniscus](../README.md)

# Developing Meniscus

Meniscus is written from scratch in Swift, as the successor to menubar, a fork of Thaw. Until 2026-12-17 it was called menubar-fluid, and older commits still say so.

| Read | For |
| --- | --- |
| [SPEC.md](../SPEC.md) | What the app should do, decisions and open questions |
| [docs/ENGINE.md](ENGINE.md) | How the engine works, its stages, and what was tried on the real bar |
| [docs/THEMES.md](THEMES.md) | The styles and how they are built |
| [docs/DOCK.md](DOCK.md) · [docs/WIDGETS.md](WIDGETS.md) | The dock and the ten widgets |
| [Music](MUSIC.md) · [Workspaces](WORKSPACES.md) · [Timeline](TIMELINE.md) · [Visualizer](VISUALIZER.md) | The larger widgets |
| [research/](../research/) | What each experiment on macOS showed |

## Clean-room rule (read before touching the engine)

menubar links PlatformRuntimeKit (`thaw-app/prk-bin`), whose licence limits it
to Thaw Apps. Until each version's Open Date (a year after its release) it
bars using the kit, or anything learned from it, in other software, and bars
reverse engineering it (PlatformRuntimeKit License 1.0 §2, §3).

So in this repo:

- Don't link, open, decompile or disassemble `prk-bin`.
- Design the engine from behaviour you can observe: Accessibility, the window
  list, the position file, and System Settings' menu bar switches.
- Write down what each experiment saw in `research/`, so the engine's design
  can be shown to come from that.
- Thaw's own GPL source (not PRK) may be read and reused. If any is, keep
  Thaw's copyright and licence on those files and license this repo GPL-3.0.

## Try it

```sh
swift run meniscus --plan       # read the bar once and print what would be drawn where
swift test                      # the pure model's tests
swift run meniscus --panels DIR # pictures of everything, made up; nothing is drawn on the screen
scripts/app.sh                  # pack it as a signed app, .build/app/Meniscus.app
scripts/readme-pictures.sh      # draw the README's pictures again; needs ffmpeg and webp
```

<details>
<summary><b>Every command</b></summary>
<br>

```sh
swift run meniscus --plan  # read the bar once and print what would be drawn where
swift run meniscus --menus [BUNDLE-ID]  # read an app's menus as "⋯" would, as counts
swift run meniscus --pictures [DIR]  # picture the bar's items as the reveal bar would
swift run meniscus --lights  # whether a microphone or camera is in use, for 20 s
.build/app/Meniscus.app/Contents/MacOS/Meniscus --update  # whether a newer release is out, after scripts/app.sh
swift run meniscus         # on the live bar; quit with Ctrl-C or the right-click menu
                                #   of the pill or a cover, which also picks the theme,
                                #   chooses how many app menus show, and opens
                                #   Settings. MENISCUS_LIGHTS=always shows the lights widget.
                                #   MENISCUS_LOOK=liquid, liquid/nord or liquid/nord/0.4 tries a
                                #   style, colours and an opacity, and saves no look meanwhile.
                                #   Without it the first start switches to Liquid, also in the
                                #   settings of an installed version too old to know it (before 0.3).
                                #   MENISCUS_DRAWS=1 prints once a minute how often what is on
                                #   the bar was drawn, and MENISCUS_DOCK_TALKS=1 the dock's counts,
                                #   as --dock does. A packed app gets them with open --env.
swift run meniscus --music [card|pill]  # only the YouTube Music player (docs/MUSIC.md), beside
                                #   another menu bar manager: draws nothing on the bar
swift run meniscus --music check-sign-in 45  # copy the browser's YouTube sign-in into a
                                #   throwaway session, watch it for 45 minutes, sign out there
swift run meniscus --music check-keys 5 12 play  # for 5 minutes, say who answers the media
                                #   keys: plays, pauses, and sleeps after 12 quiet seconds
scripts/app.sh                  # pack it as a signed app, .build/app/Meniscus.app. macOS
                                #   then counts its sound as its own, and the equalizer needs it:
                                #   open .build/app/Meniscus.app --args --music card
swift run meniscus --music check DIR    # it walks through both looks by itself, silent and signed
                                #   out, and saves pictures of its own window
swift run meniscus --panels DIR  # pictures of the panels and the pill in every palette, the bar, its
                                #   widgets and the player in every style, the clocks and Settings, all made up;
                                #   draws nothing on the screen. Warns where Settings, the sound or
                                #   signing in say something else to VoiceOver in Liquid than in the
                                #   other styles
swift run meniscus --panels DIR --only weather,mail  # those widgets' pictures alone
scripts/pictures.sh DIR [NAMES]  # the same pictures in a sixth of the time, or those with these words in their names
swift run meniscus --check weather  # what that widget can read on this Mac, in counts; asks for nothing
swift run meniscus --allowed [PIDS]  # whether macOS and these apps (with commas between) let it read them, in counts;
                                #   the app asks itself this way when some refuse it
scripts/same-pictures.sh OLD NEW  # compares two folders of those, byte for byte: they all show the
                                #   same moment, so only a change to the drawing makes a difference,
                                #   or another main display: draw both sets with the same one
swift run meniscus --workspaces [arrows]  # only the desktops' tiles (docs/WORKSPACES.md), below
                                #   the bar; `arrows` goes one desktop at a time
swift run meniscus --workspaces check DIR  # read the desktops once, as counts, and save pictures
                                #   of the tiles in every theme
swift run meniscus --dock [edge] # only the dock (docs/DOCK.md), at the foot of every display: the
                                #   macOS Dock's apps and the running ones. In the app the switch in Settings ›
                                #   Dock runs it, keeps its apps and hides the macOS Dock. Alone it saves nothing and leaves the real
                                #   Dock as it is, so it runs beside any dock but the app's own: a Dock the app or a
                                #   killed run left hidden, it puts back. Clicks open, bring forward or hide;
                                #   `edge` hides it until the pointer reaches the bottom edge; ⌃⌥⌘D puts it away
                                #   or holds it up; it hides over a full-screen app. Prints counts
swift run meniscus --dock hide  # the same, with the macOS Dock hidden while it runs and put back as it was
                                #   when it stops. A Dock hidden already, by another dock app, is left as it
                                #   is. After a run that was killed, the next `--dock` puts the macOS Dock back
.build/app/Meniscus.app/Contents/MacOS/Meniscus --visualizer [aurora|curtain|tide]  # only the
                                #   light on the desktop (docs/VISUALIZER.md), after scripts/app.sh; prints
                                #   how loud bass, middle and treble are
swift test                      # the pure model's tests
swift run observe           # displays, top windows, status items, front app's menus
swift run observe --attrs   # plus every Accessibility attribute of each item
swift run watch 60 --frames # log Accessibility events and item frame changes
swift run probe cover       # small, reversible experiments on the live bar:
                            #   item | cover | press | click [cover] | clickat X Y |
                            #   pressitem NAME [cover] | capture NAME | backdrop [level] |
                            #   fsdetect | fullscreen [aux] [shield] (SCREEN=n for a display)
swift run lab displays      # rounds 2 and 3: displays | clicktile | menus NAME | menucover NAME |
                            #   relocate N | cost | slowapps | notch | mission | autohide |
                            #   autohidetiming | statusitem S | overflow | appmenus |
                            #   capture DIR | changes S | statusitems LETTER COUNT S | order |
                            #   music DIR [look]
```

`observe`, `watch` and the `meniscus` modes with `--` are read-only. The reveal bar's
pictures need Screen Recording for the app you run it from; without it, it shows app
icons. `probe` and `lab` draw panels, press or click
items, or open Mission Control, and undo it before exiting. Read a mode's comment before
running it: some move the pointer for a moment (put back afterwards) or switch focus. Allow the app you run it from under System Settings › Privacy &
Security › Accessibility to see the items; without it, it says so and stops
after the windows. Findings are in [research/](../research/).

</details>

## The README's pictures

`scripts/readme-pictures.sh` draws them all again, the film too. `docs/images/social.png` is the card a link to the repository
shows; GitHub uses it once it is uploaded under the repository's Settings › General › Social preview.

## Release

```sh
scripts/release.sh 0.2.0 .build/notes.md   # from main, with nothing uncommitted
```

It runs the tests, packs the app, tags the commit, pushes, and puts the zip on GitHub. Without a file the notes list the
commits since the last release; with `--dry-run` it only packs and zips. The version is in `VERSION`, and the icon in
`Icon/AppIcon.icon`, which Xcode's Icon Composer opens.
