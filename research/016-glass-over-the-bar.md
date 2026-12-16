# 016: covering a title without showing a cover

2026-12-16, macOS 27.2.1, main display, a blue stretch of wallpaper behind the bar.

**Question.** The app's real titles and hidden icons can't be taken off the bar, only covered. On a
style that lets the real bar show, the cover was a long dark piece with nothing on it. Can a cover look
like the bar itself, without taking pictures of the screen (every capture lights the recording dot)?

**How.** A window of ours at level 24 with made-up white words on an empty part of the bar, and a second
one at level 25 over it with the thing to try. Colours are means over 220 points in the middle of the bar.

## A. The desktop picture, drawn again: no

The file `desktopImageURL` names isn't what shows. At one place the bar was 81 128 195 and the file
140 143 164.

## B. macOS's blurred materials

| Cover | Inside | Largest difference within | The bar beside it |
| --- | --- | --- | --- |
| none, words showing | 140 170 213 | 84 | 82 127 193 |
| `NSVisualEffectView`, `.fullScreenUI`, dark | 65 100 151 | 3 | same |
| `NSGlassEffectView`, `.clear`, one sheet | 92 128 180 | 11 | same |
| `.clear`, two sheets | **86 119 169** | **6** | same |
| `.clear`, three sheets | 84 116 163 | 4 | same |
| `.clear` with the light appearance | 136 167 214 | 10 | same |

- The other materials hide the words too, but as a dark or light slab.
- Two sheets can be in **one window**, one above the other: the upper one blurs what the lower one shows.
- A layer mask works on it, so the ends can fade out over 8 points.
- The window server draws it live. Nothing is captured and the recording dot stays off.

## C. Putting the glass's colour right

On the real bar two sheets showed as a duller stripe. The same experiment on the laptop's display (33 points
high), with SwiftUI's blend modes and effects on the glass in the same window:

| On top of two sheets | Inside | Largest difference within | The bar beside it |
| --- | --- | --- | --- |
| nothing | 96 125 173 | 1 | 96 134 194 |
| `.saturation(1.4)` | 84 124 190 | 2 | same |
| `.contrast(1.3)` | 78 115 178 | 3 | same |
| grey 0.15, `.colorDodge` | 111 143 198 | 1 | same |
| grey 0.06, `.difference`, then grey 0.23, `.colorDodge` | **100 137 197** | **2** | same |

- Glass alone darkens the bar by 11%, and white words under it wash the colour out. The difference takes a
  little off every colour, and the dodge raises what is left.
- These work on the live glass, also in a mask and in a button. Still no capture and no recording dot.
- Over the real hidden icons: 66 101 157 before, 69 113 189 after, with the bar beside it at 68 112 184.
- Dark pieces of our own under or near the glass show in it as a dark smear, so the backdrop leaves out what
  a cover draws itself, and the glass ends under the arrow's piece.

**Used for** what covers show where there is nothing on them (`Stretch`). On a bar of one colour the
cover is that colour, as before.

**Not known.** How it looks with Reduce Transparency on (macOS then draws glass as a plain surface), on
another wallpaper than this blue one, or before macOS 26, where `.fullScreenUI` stands in.
