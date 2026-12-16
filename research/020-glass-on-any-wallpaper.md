# 020: the glass's colour, taken back on any wallpaper

2026-12-16 and 17, macOS 27.2.1, main display. Follows [016](016-glass-over-the-bar.md), where the covers' colour was put right on one
blue wallpaper.

**Question.** On a dark wallpaper the covers were a pale slab: up to 44 of 255 too light. Can one correction fit every
wallpaper, still without taking pictures of the screen?

**How.** Windows of ours at the desktop's level: plain colours or the wallpaper, made-up white words (black on a light colour) over
them, and the cover over both. Each 240 by 30 points. Pictures only of the wallpaper and these windows.

## A. What two sheets of clear glass do

| Under it | Comes out | Under it | Comes out |
| --- | --- | --- | --- |
| 0 0 0 | 42 42 42 | 77 121 194 | 66 106 172 |
| 64 64 64 | 75 75 75 | 7 24 54 | 36 55 82 |
| 128 128 128 | 108 108 108 | 200 120 60 | 171 99 44 |
| 192 192 192 | 141 141 141 | 160 50 50 | 158 59 59 |
| 255 255 255 | 174 174 174 | 230 200 210 | 169 143 151 |

It is one rule for every colour, to within 0.6 on average over 18 of them: **brightness comes out as 42 + 0.518 times what
it was, and how far each colour is from its own brightness stays at 0.91.** The width of the cover makes no difference (24 to 1100
points).

So 016's fix, which only raised everything a little, fitted the blue it was tuned on and no other. A straight rule can be undone:
make the colour as weak as the brightness (`saturation`), shift, and raise both (`contrast`). All 18 colours came back to within 2.

## B. What is under the cover

Undoing the squeeze also doubles what is left of the words. Blurring the glass first, 16 points, spreads them evenly, and the
shift takes off what a row of them adds: 7% white.

How far off the cover is, green of 255, in 16 pieces along it, at three places of the wallpaper (blue; dark water; nearly black):

| Cover | Over words | Over icons |
| --- | --- | --- |
| 016's fix | 3 to 8; 34 to 43; 39 to 45 | 1 to 9; 31 to 46; 35 to 49 |
| Undone, no blur, 4.5% | 4 to 11; 6 to 16; 7 to 16 | not tried |
| Undone, blur, 4.5% | 5 to 11; 10 to 18; 10 to 19 | 1 to 13; 4 to 23; 4 to 24 |
| **Undone, blur, 7%** | **1 to 9; 4 to 13; 4 to 13** | **-4 to 8; -2 to 18; -2 to 19** |
| Undone, blur, 8% | 0 to 6; 2 to 10; 2 to 11 | -2 to 7; -4 to 16; -4 to 16 |

8% is a little closer over full rows, but darker wherever nothing is under the cover.

## C. On the real bar

- The laptop's wallpaper has one dark row of pixels at the very top, and the glass smeared it down to 10 levels too dark.
  No title reaches that row, so the glass starts a point lower: 5 levels, over the upper half.
- Pictures of only our own windows show the covers a little too dark, as the titles they allow for aren't in them.
- The blur makes `--panels` draw a whole picture with a cover in it at half the resolution. On the laptop's Retina display the
  logo, the arrow and the battery are as sharp as without it.

**Still not known.** How it looks with Reduce Transparency on, or on a light wallpaper with macOS's black titles beyond the plain
colours of A, where a cover over words came out up to 20 too dark.
