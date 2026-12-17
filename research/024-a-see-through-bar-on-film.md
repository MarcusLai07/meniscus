# 024: a see-through bar, on film

2026-12-17, macOS 27.2.1, two displays with separate desktops, the external one (1920 × 1080, bar 30 points) the main one. Follows
[016](016-glass-over-the-bar.md), [017](017-see-through-bar.md) and [020](020-glass-on-any-wallpaper.md).

**Question.** On a recording of the released Liquid at 5% opacity macOS's own bar kept showing: a dark slab where the menus end,
the hidden icons for a moment at every click, all of the bar at every change of desktop. Why, and what can be done?

**How.** The recording, frame by frame. Windows of ours at the desktop's level, pictured with nothing but the wallpaper. For the
desktops no pictures at all: the window list, read every 6 to 10 ms while a desktop slid.

## A. The slab: white taken back where there was none

020 takes 7% of white off everything that comes through a cover, for the row of titles under it. But the cover goes on to where the
longest menus ended, and past the titles that show there is nothing. There it was 7% of 255 too dark, with a hard end: 39 80 139
beside 63 100 155.

How far off a cover of 640 points is, in 32 pieces along it, titles up to 412:

| | Over the titles | Past them |
| --- | --- | --- |
| 7% everywhere | -15 to 10 | **-16 to -12** |
| Nothing taken off | 10 to 23 | -2 to 0 |
| **Taken off where each title is** | **-1 to 5**, 7 at the logo | **-1** |

- A colour with a share *a* of white in it, burnt with a grey of 1 - *a* (`.colorBurn`), is the colour without it, exactly. Laid on
  more weakly it takes off less, so a mask says where and how much.
- A title's words start 10.5 points into it. 8% is right for a plain one, 10% for the bold name, about 14% for the logo, spread over
  20 points. On plain colours (dark blue, two greys, orange) it came out within 3 as well.
- Icons differ: at 8% outlined ones come out within 2, but a solid one 13 too light on a dark bar. They get 9%.
- On a bar without focus macOS draws everything at about 60% (009 A), so there each share is 0.6 of that. Worked out, not measured.
- A dark window right under the bar made no difference.

Pictures drawn off screen have neither the glass nor the blur, so there the correction shows as grey bands.

## B. The hidden icons: the button

Their cover is one button, and SwiftUI's plain style fades its label while the mouse is down. The cover went to 0.75, for the 130 ms
of a click. With a style that does nothing it stays at 1.

## C. Desktops: what is on all of them leaves with the one that goes

With "Switch to Desktop N" a slide takes about 250 ms. The bar of the next desktop comes in beside the old one, 1984 points away.

| A window that is | Goes |
| --- | --- |
| on all desktops, at level 3, 20, 23 to 28, 30 or 101, `stationary` or not | Out with the old desktop, step by step with its bar. Back at its place when the slide lands. |
| on one desktop (no `canJoinAllSpaces`), at 24, 25 or 26 | Out and in with that desktop |

So the bar that came in had nothing of ours on it. 008 saw ours drawn on both, with a slide of 0.9 s from another shortcut; with this
one there are no copies by the Dock in the window list either. One app's window does stay put through a slide, at level 26. None of the
public settings tried does that, and private calls aren't used here.

- `isOnActiveSpace` says whether a window's desktop is the one that shows, on either display, also for one that can't be seen. **It
  turns 40 to 55 ms after the slide has landed** (three slides). `kCGWindowIsOnscreen` in the window list is right at the landing.
- A window goes to the desktop that shows when it is first put on screen, so a desktop can only be given one while it shows.
- Over a full-screen app it goes to that app's desktop, with `fullScreenNone` too, and stays there. So a stand-in is made only where
  the bar never left.
- **When a program ended while its window filled the screen, the released app's bar was gone from that display** until it was started again: its
  windows had been moved during that slide and went with the full-screen desktop. Seen once, after a test that ended badly.
  Whether a full-screen app that crashes does the same isn't known.

### The stand-ins on film

Four slides between two desktops, there and back, with a test copy on the external display (under half a minute, only the wallpaper and
our own windows in the picture):

| Looked at | Seen |
| --- | --- |
| The first slide to a desktop not seen since the start | Comes in bare, as expected, and has its stand-in 40 ms after the landing |
| The other three | The next bar comes in with ours on it, covers and all, from the first step to the last |
| After the landing | **The stand-in stayed over the real bar, for more than 0.9 s in two of the three**, so each cover was drawn twice and took back its haze twice: 18 darker in an 8-bit picture |

The app had asked `isOnActiveSpace`, in the 40 to 55 ms when that still named the old desktop, and nothing made it ask again. Now it asks the
window list, and waits for the last step of the slide, when both bars are still there.

Filmed again with that, the stand-in was gone 105, 148 and 133 ms after the landing. What was left is macOS's order of work: **a window's alpha
reaches the screen only with everything else that is waiting to be drawn**, and the copy for the desktop that was left was being built in the
same turn. On a made-up bar it took 42 to 48 ms, and 4 to 8 with `CATransaction.flush()` in between; 6 to 11 through a whole layout.
The flush itself hasn't been filmed.
