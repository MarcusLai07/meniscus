# Visualizer: design

Status: written, and run on the real desktop on 2026-12-16 (§4).

Chosen 2026-12-16 from three sketches: **Aurora** and **Curtain**, for the person to pick from, moving to anything the Mac plays.
Menubar's Aurora was only a reference for what it does; the drawing and the listening are new.

## 1. The light

- It lies on the wallpaper of every display, under the desktop's icons, the Timeline and all windows, and clicks go through it.
- **Aurora** fills the desktop with three ribbons, for bass, middle and treble, in the theme's three neon colours. They have a
  bright lower edge that folds and drifts, and rays that fade upwards. They swell with the music and sink slowly.
- **Curtain** hangs from the menu bar over the upper third: bass spreads from the notch, or the middle without one, treble is at
  the sides. Each stripe is as long as its part of the sound is loud.
- Both keep clear of the menu bar, whose covers take on the colour of what is behind them.
- After the music the movement eases to a stop. Aurora stays as a faint glow, one still picture; Curtain goes.
- With macOS's Reduce motion it stays still and nothing is listened to.

Settings › Widgets has the choice (`visualizer`: off, aurora, curtain). It is off until the person turns it on.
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

It needs the packed app (`scripts/app.sh`), as the equalizer does.

## 3. The drawing

`VisualizerPainter` draws with Metal, from source compiled when the light is first turned on (0.0% and no memory before that).
Thirty pictures a second, twenty in Low Power Mode; a pixel a point for the Curtain and half that for the Aurora, as it is all
soft. The light covers as much of the wallpaper as it is strong, so it also shows on a pale one.

`menubar-fluid --panels DIR` draws both with made-up sound, and `--visualizer [aurora|curtain]` runs only the light and prints what
it hears, as loudness.

## 4. On the real desktop

Run on 2026-12-16 on the laptop's display, with a quiet made-up tune and with what was playing anyway: both follow the sound, rest
at 0.0% of a core when it ends, stop behind a window that covers the display, and come back. What it costs is in research/018.
