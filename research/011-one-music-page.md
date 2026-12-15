# 011: one YouTube Music page that plays and is browsed

2026-12-15, macOS 27.2.1. `lab music DIR` and `lab music DIR look` (`Sources/lab/Music.swift`).
Signed out, in a web session that is thrown away, with the sound held at zero. The tool is a
background-only process, as the app is.

**Question.** Can a single music.youtube.com page be both the player and the thing you browse,
so that the widget needs no second, hidden page and no data requests of its own?

| Tried | Seen |
| --- | --- |
| Home in a borderless panel 420, 520 and 720 pt wide | Fits each. The side guide shows at 720 and folds behind a ☰ at 420 and 520. |
| A song started by opening its watch address | Plays without a click. Standard media events and the media session give play state, position, length, title, artist and one cover. No album for the one song tried. |
| Panel on screen, 6 s | Played 6.2 s |
| Panel taken off the screen, 15 s | Played 15.6 s |
| Panel 1×1 and clear, 10 s | Played 10.1 s |
| Pause from a script | Paused |
| Panel back at 420 pt | The site's own now-playing page, with Up next, Lyrics and Related |
| Typing in the site's search, with key events given to our own window | "jazz" arrived and suggestions came. Our panel had the keyboard; the app in front stayed in front. |
| The theme's colours, set over the site's own colour variables | Background, bars and search follow. The picture behind the top of Home and the white Sign in button don't. |
| Memory of the page's process, about 10 s after Home loaded | 299, 315 and 337 MB in three runs |

Found while building on it:

- Hiding `.background-gradient` hides the songs too: one of those elements holds the shelves.
  Take its background away instead.
- Opened straight at 420 pt, the watch page first showed the side guide over an empty page.
  After the panel had been resized it showed the player. It didn't come back in the widget, whose page
  has loaded Home at 420 pt or plays while parked.
- The picture at the top of Home is an image of its own; the site fades it with the gradient's
  background. Fade it into the theme's colour instead of taking the gradient away.
- Signed out, a song can start with up to 46 s of ads. The media session then describes the ad, so its
  title must not be taken for the song's, and a place to return to has to wait.
- Now and then the site leaves its bottom bar empty: 2 of 18 runs that opened Home, then a song. Its
  Next button is then missing there, but the one on the player page works. Pressing whichever is visible
  worked 12 times out of 12, once with the bar empty.
- A web view spends the first click on getting the keyboard unless it says it takes the first mouse click.

**Not tried:** signing in (Google may refuse a web view, or offer a passkey the app can't use),
the queue, a real keyboard, hours of playing, and memory over time. The
older widget's page grew past 1 GB while paused, so unloading still matters.
