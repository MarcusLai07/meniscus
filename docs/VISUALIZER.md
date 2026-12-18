# Visualizer: design

Status: written, and run on the real desktop on 2026-12-16 (§4). Tide was added on 2026-12-17.

Chosen 2026-12-16 from three sketches: **Aurora** and **Curtain**, for the person to pick from, moving to anything the Mac plays.
**Tide** came with the second release of Liquid ([THEMES.md](THEMES.md)), which drew it.
Menubar's Aurora was only a reference for what it does; the drawing and the listening are new.

## 1. The light

- It lies on the wallpaper of every display, under the desktop's icons, the Timeline and all windows, and clicks go through it.
- **Aurora** fills the desktop with three ribbons, for bass, middle and treble, in the theme's three neon colours. They have a
  bright lower edge that folds and drifts, and rays that fade upwards. They swell with the music and sink slowly.
- **Curtain** hangs from the menu bar over the upper third: bass spreads from the notch, or the middle without one, treble is at
  the sides. Each stripe is as long as its part of the sound is loud.
- **Tide** is a sea at the foot of the desktop, in the same three colours from left to right: a far layer and a nearer, lower one,
  each with a pale line on its surface. It stands at 0.07 of the display's height at rest and rises to 0.30 the fuller the music
  is, measured against its own loudest moments, so quiet music lifts it too. Bass makes the long swells taller, treble the
  ripples on the near layer. With its waves it never gets past a third.
- All keep clear of the menu bar, whose covers take on the colour of what is behind them.
- After the music the movement eases to a stop. Aurora stays as a faint glow and Tide lies low, each as one still picture;
  Curtain goes.
- With macOS's Reduce motion it stays still and nothing is listened to. Turned on while music plays, it first settles in a few
  seconds, as when the music ends.

Settings › Widgets has the choice (`visualizer`: off, aurora, curtain, tide). It is off until the person turns it on.
A version from before Tide that finds `tide` saved keeps it off.
When it can't move, the same place says why: Reduce motion, a program that isn't packed, or nothing but silence since it was
started, which is also what a no to macOS's question looks like.

## 2. The sound

`SoundEar` takes the sound of every app with one Core Audio tap ([research/018](../research/018-hearing-the-mac.md)), keeps the
last 43 ms of it, and gives out how loud 32 bands from 40 Hz to 14 kHz are. Nothing else is done with it: it isn't played,
changed, saved or sent.

macOS asks once, for "System Audio Recording", and **shows no dot for it**. So the app listens only while all of these hold:

- some app plays something; Core Audio says when that starts, so nothing is done while the Mac is quiet;
- the light can be seen: not behind a full window, and not with the display asleep;
- something was heard in the last 30 s. An app can hold the sound open and play nothing. Then it listens again when another app
  starts, or for two seconds every 30 s.

`Spectrum` makes the bands smooth, with the loudest part of the last moments as full, so quiet music moves it as much as loud.
Its `sea` is how high Tide stands: half from the bass, the rest from middle and treble, and slow, so that it swells with a song
and not with each beat.

It needs the packed app (`scripts/app.sh`), as the equalizer does.

## 3. The drawing

`VisualizerPainter` draws with Metal, from source compiled when the light is first turned on (0.0% and no memory before that).
Thirty pictures a second, twenty in Low Power Mode; a pixel a point for Curtain and Tide and half that for the Aurora, as it
is all soft. The light covers as much of the wallpaper as it is strong, so it also shows on a pale one. Tide is paint and not
light, the far layer at 0.3 and the near one at 0.5. Curtain's window is the upper 0.36 of the display, Tide's the lower.

`meniscus --panels DIR` draws them with made-up sound, and `--visualizer [aurora|curtain|tide]` runs only the light and prints what
it hears, as loudness.

## 4. On the real desktop

Aurora and Curtain, run on 2026-12-16 on the laptop's display, with a quiet made-up tune and with what was playing anyway:
both follow the sound, rest at 0.0% of a core when it ends, stop behind a window that covers the display, and come back. What it
costs is in research/018.

Tide, run alone on 2026-12-17 for forty seconds on two displays, with a made-up tune at a fiftieth of full loudness: it stands at
the foot of both, rose with the tune, and lay still again six seconds after it. At rest the app took 0.0% of a core, and about 5%
while it moved on both displays. On 2026-12-18 the whole packed app ran with it for half a minute, with the person's own
settings: Tide at the foot of both displays, 1.0% of a core at rest in its first seconds and 7.4% with the tune. Not tried: real
music, choosing Tide by hand in Settings, a Dock that stays in view (it covers much of the sea at rest), and the window server's
share.
