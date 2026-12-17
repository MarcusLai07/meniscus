# 021: liquid across two windows

2026-12-17, macOS 27.2.1, a Retina display at 60 pictures a second and an external one, a pixel a point, at up to 100. For
[THEMES](../docs/THEMES.md), where pieces run together and a panel pours out of one.

**Question.** The pill, the icons' piece and a panel are three windows. Can two of them draw one outline, at rest and while it
moves, or does the place where they meet show?

**How.** With a trial that is gone now that Liquid is built: windows of ours below the bar at the levels they have on it (24 for the icons' piece, 26 for
the pill and the panel), Ocean at 40%, over plain paper. Only these windows are filmed, every picture the display shows. Each picture
of a pour is held against the outline it should have by its lowest edge, and is wrong when more than 4 pixels are over one
pixel off. As a check, one window was started 25 ms late on purpose: 23 of 25 such pours had a wrong picture.

## A. Two pieces at rest

The icons' piece is see-through colour on the bar. The pill is the same colour on macOS's glass, which covers macOS's own clock. They
meet in the middle of the gap. The step in colour there, of 255:

| Paper | With words under the pill | With nothing under it |
| --- | --- | --- |
| Dark, 0B1B2B | 1.8 to 2.5 | 10 to 16 |
| Blue, 4E7AC4 | 1.2 to 1.3 | 10 to 11 |
| Light, F1ECE2 | 2.3 to 3.2 | 3.4 to 4.0 |

Never a line between them: 0.6 at most. The larger steps are the glass taking off the white of words that aren't there ([020](020-glass-on-any-wallpaper.md)).
On the bar the pill always lies over macOS's own items, so the first column counts.

**So pieces join as drawn**, with a notch from below (a straight edge since 0.3.2, which changes nothing here), as long as there are items under the glass up to the join.

## B. A piece that arrives

The pill's window moves next to the icons' piece, and both draw their half of the join once it has stopped. 120 times each:

| The pill's window | Pictures with only one half of the join |
| --- | --- |
| Always has room for it | 13, all on the faster display |
| Grows when it joins | 64 |

**So a window has the room for its widest side from the start**, and only what it draws changes. A window's frame and what is in it
don't always reach the screen together. One picture with half a join is a gap of 2 points for 10 ms.

## C. A panel that pours

| Who draws the moving outline | Pours with a wrong picture |
| --- | --- |
| The pill's window down to its lower edge, the panel's window the rest | 37 of 120 |
| **The panel's window alone, reaching up behind the pill** | **0 of 117** |

Mostly one picture, in the first few hundredths of the pour, when the two edges are a frame apart. In three more pours of the
second way somebody was using the Mac, and the whole scene moved with its paper: they aren't counted.

**So the panel's window draws all of it**, and is ordered below the pill's, which keeps its own piece and everything on it.

## Seen on the way

- A spring swings past its end. While closing that lifts the pill's lower edge by a pixel, unless the pill keeps its own piece. While opening
  the outline reaches past the panel, so its window needs some room around it.
- Going from the pill's outline to the panel's point by point looks wrong early on: a box with corners sticks out under the
  pill's round ends. The drop has to start in the flat part of the pill's lower edge and widen from there.
- Once, in the first run, one picture of a shared pour had its lower corners cut off square. Not seen again in over 300
  pours of both kinds, and not explained.

**Still not known.** Whether the icons beside an open panel can still be clicked, now that its window lies over the bar there
(it is clear, but it is there). How the pill's far end looks over a real wallpaper. Both need the real bar.
