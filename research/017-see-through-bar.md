# 017: a see-through bar

2026-12-16, macOS 27.2.1, the laptop's display, a blue stretch of wallpaper behind the bar.

**Question.** Can every piece of the bar be see-through, when some of them sit on real items they have to hide?

## A. Glass under the piece: yes

The two sheets of glass from 016, with their colour put right, hide what is under a piece and look like the
bar. The theme's colour goes over them, as strong as the person wants. Pictured at 100, 80, 60, 40, 20, 5 and
0 %: no title, clock or hidden icon shows through, and a piece over real items looks the same as one that only
lies behind them.

On a bar with a colour of its own the glass can't lie over that colour: it came out clearly lighter than the
bar beside it. So the backdrop has a hole under every cover, of exactly the cover's size, and the cover draws
the bar's colour over its glass. A cover with fractions of a point left a hairline, since its window has whole
points.

## B. macOS sometimes fills its bar itself

With an ordinary window behind the bar (one of ours at layer 0, 120 to 300 points wide, reaching 13 points or
more under it), the system's bar window, pictured alone, goes from clear to solid within a second, and back
once the window has gone. What we draw at level 24 is then hidden, so the real icons lost their piece while the
arrow beside them, on a cover, kept its half of it.

`WindowWatch` looks for such a window. When one has stayed half a second, the bar leaves out everything that
would lie behind the real items. Compared with pictures of the system's bar for seven minutes of ordinary use:
they agreed, apart from the second it takes macOS to fade.

**Not known.** Which windows end up there in daily use (one seen live was taller than the screen), other
wallpapers, Reduce Transparency, and a second display.
