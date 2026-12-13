# 004: two drawing layers on the bar

Date: 2026-12-13. macOS 27.2.1, Menubar running. Tool: `probe backdrop [level]`.

An opaque rounded pill (green, 420 × 33 pt, `ignoresMouseEvents`) was shown for 4 s
over the right-hand items, at two window levels, and the top of the screen was
captured each time.

| Level | Result |
| --- | --- |
| 24 (`mainMenu`, the menu bar's own level) | The pill is drawn **behind** the real items. Every item stays visible on top of it, and the bar looks like one themed pill. |
| 25 (`statusBar`) | The pill is drawn **over** the real items and hides them completely. |

At both levels the screen-recording dot is still drawn above our window.

Why it matters: this is the mechanism behind two different things the spec wants.

- **Backdrop (level 24):** themes, shapes, pills and gaps behind the real items, with
  the real items untouched. This is the first delivery stage, and needs no copies of
  items. It is also consistent with the window list in 001 (Menubar's own tint panel is a
  level-24 window, 38 pt tall, and the items still show above it).
- **Cover (level 25):** anything that must hide or replace what's underneath: the
  combined pill over Battery, Control Center and Clock, and later drawn copies of
  other items.

Not tested: whether level-24 panels can sit *between* items (only the whole run
was behind them), ordering against other apps' level-24 windows (such as Menubar's own),
and what happens in full-screen Spaces (003 G: our level-25 cover did not show there).
