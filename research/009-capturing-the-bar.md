# 009: Capturing the bar for drawn copies

Date: 2026-12-15. macOS 27.2.1, the external (scale 1) and the built-in (scale 2), today's
Menubar running. Captures only: nothing on the bar was clicked, moved or changed. Tools:
`lab capture`, `lab changes`, and small throwaway tools.

## A. The bar's own window, alone

Each bar is a Window Server window at layer 24 that ScreenCaptureKit can capture by itself
(`SCContentFilter(desktopIndependentWindow:)`).

- The items come on a **clear background** (91% of the picture is fully clear), with exact
  edges. No wallpaper to cut out, and no windows above the bar, ours or others'.
- One picture takes 33–62 ms, about the same as capturing the display's strip (54–61 ms).
- A bar without focus is the same picture at about half strength: its strongest pixels are
  about 60% solid.

## B. Every capture lights the recording dot

| Capture | Dot at the far right |
| --- | --- |
| One picture, of the display or of the bar's window | on after ~0.3 s, gone by 3 s |
| A picture a second | on until ~1.3 s after the last one |
| A stream, of either | on for as long as it runs, and ~1.5 s more |

- The clock moves 3 pt left to make room for the dot.
- In the live runs of the same day (008), filming the display also put a purple sharing item
  on the bar, left of the other apps' items. It didn't show with Menubar running, so whether a
  stream of the bar's window alone brings it is **not known**.
- `CGWindowListCreateImage`, unavailable for building since macOS 15 but still in the system,
  returns pictures of the right size that are **empty**. It lights no dot because it shows
  nothing. Other ways around the dot weren't looked for: it is the person's privacy signal,
  and a dot that is always on can't tell them about another app recording.

## C. How often items change by themselves

The bar's window streamed for 600 s. Of the 12 other apps' items listed, 7 were hidden by
Menubar and say nothing. The 5 that showed:

| Item | Changed | Told by Accessibility |
| --- | --- | --- |
| Text with two numbers | once | yes, its title |
| Meter | 3 times | **no** |
| The other 3 | never | |

A stream delivers a frame now and then with nothing changed (331 frames), so frames have to be
compared. A short sample on one Mac: an item that animates would change far more often.

## What it means

- Pictures for the reveal bar and Settings now come from the bar's window (ENGINE 4.8).
- **Drawn copies that are always right need a stream, so the dot is always on.** Copies made
  from single pictures blink the dot at each refresh, and can be out of date without any sign
  of it, as the meter would have been.
- Moving the real items instead (macOS's own Command-drag) would need no pictures. Doing that
  from our engine is untested. See ENGINE D6.
