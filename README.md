# menubar-fluid

A from-scratch macOS menu bar manager: minimal, smooth and fluid, with its own
engine. A successor to [menubar](../menubar), which is a fork of Thaw. The
current Menubar stays the daily driver until this one is ready; test builds of
this one go on the live bar only when a step needs it.

Status: just started, nothing built yet.

## Goals

- One process and one observable state store. No helper processes.
- Per-item hide, reveal and order, done by our own engine.
- Fluid motion: reveal and hide animate, and widgets move out of the way of
  what blocks them (the LeftBar problem in menubar).
- Small: aim for roughly 15–20k lines, most of it widgets.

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
swift run observe           # displays, top windows, status items, front app's menus
swift run observe --attrs   # plus every Accessibility attribute of each item
swift run watch 60 --frames # log Accessibility events and item frame changes
swift run probe cover       # small, reversible experiments on the live bar:
                            #   item | cover | press | click [cover] | fullscreen [aux] [shield]
```

`observe` and `watch` are read-only. `probe` draws a panel, presses the Clock or
clicks it, and always undoes it before exiting. Allow the app you run it from under System Settings › Privacy &
Security › Accessibility to see the items; without it, it says so and stops
after the windows. Findings are in [research/](research/).

## Plan

1. Observer: a read-only tool that lists items, owners, positions and the
   app menus' extent. Safe to run next to the current Menubar.
2. Engine research: what hide, reveal and order can do without PRK, one
   experiment at a time. These are the only steps that touch the live bar.
3. Shell and widgets: a new single-process shell, then the widgets from
   menubar that don't depend on Thaw (Encore, Desk, wallpaper, visualizer).
4. LeftBar that follows what blocks it, using the observer's live view.
