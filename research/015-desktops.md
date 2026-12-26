# 015: which desktop shows, what is on each, and how to switch

2026-12-16, macOS 27.2.1, two displays with separate Spaces (three desktops and one), Stage Manager on. Small tools that
read the settings file and the window list, then the widget itself (`--workspaces`) with real clicks on its tiles. Only
official means were used: no calls into the private parts of the window server.

**Questions.** Can the desktops and their apps be known, and switched, with what macOS offers everyone?

**Where it is written**

- `com.apple.spaces`, `SpacesDisplayConfiguration`: every display's desktops in order, the one that shows, and the numbers of
  the windows on each. Minimised and hidden windows are left out. A display is "Main" or its UUID; ones that aren't
  connected are there too, without desktops.
- The window list gives each number's app, place and whether it is on screen, without Screen Recording.
- `com.apple.symbolichotkeys` has the person's shortcuts: 118 to 133 are "Switch to Desktop 1" to 16, 79 and 81 are "Move
  left / right a space". The numbers count across displays.

| Tried | Seen |
| --- | --- |
| The person's own "Switch to Desktop N", posted as key events | Switches |
| The notice (`activeSpaceDidChangeNotification`) | 0.1 to 0.3 s after the shortcut with a number, about 1.1 s after one with an arrow |
| "Current Space" in the file | Right only **3.3 s** after the notice, and never when the person was back within a second |
| Which desktop's windows are on screen | Right at the notice. Every desktop has at least one window of its own behind everything, also an empty one. While one slides in, both desktops' are on screen. |
| Places of windows during a slide | **They slide along**, over the next display. Read then, desktop 1's app seemed to be on the other display. |
| A new window, inactive, with Stage Manager on | In the strip, and listed at 86 × 101 points. Others there were 66 × 82 to 92 × 107. |
| A window closed but kept by its app | Stays in the list, off screen |
| Bar-high windows of ordinary apps (30 and 33 points) | Dozens, off screen and on no desktop |
| The window list, read ten times a second for minutes | Came back empty **once**, for a single reading |
| Two desktops further with the arrows | 2.2 s: the next press waits for the notice |

**So** (`DesktopsState`):

- The desktop that shows is the one whose own windows, behind everything, are on screen.
- What is on it is what is on screen on its display, once all windows stood still for a quarter second.
- What is on the others is what was last seen there, or what the file says when it changes.
- Windows under 40 points wide or high don't count, and none is gone until all have stood still.

**Cost.** One reading takes about 4 ms. Following the desktops for a minute, with a check every 3 s for what nothing
announces, took 0.07 to 0.08 s of CPU with the windows left alone.

A full-screen app's desktop is in the file some seconds after it enters and leaves, at the end of its display's row, without
a number (seen on the real bar the same day). **An app that ends in full screen can stay there much longer**: after a test ended that way on
2026-12-17 the file listed its desktop for about an hour, while Mission Control had none. So such a desktop counts only while one of the
windows it had is left. Not seen live, only in tests: a hidden full-screen app, whose window the file leaves out, and one whose app
keeps its closed window off screen. The first keeps its tile, the second too, until the file is written.

**With the second screen unplugged** (the same day, one display left):

- The file stayed as it was for hours, through a wake and a dozen changes of desktop: "Main" with three desktops, and the laptop's
  display by its UUID with the one it had as a second screen. The laptop really had the three.
- Every desktop had new windows behind it, which the file doesn't know, so the rule above found nothing. Each still has one or
  more that are on screen only with it.
- A window from the desktop that went was on one of the three, which the file doesn't say.

So the main display's desktops are the ones under "Main". Without the file's help, the one that shows is the one seen before with what
is behind now; else the one most apps' windows on screen belong to; else the only one never seen and not known to have windows.
Two empty desktops that were never seen can't be told apart: the last one known stays lit until one is.

**With the strip put away** (2026-12-27, macOS 27.3, the second display left of the main one). Two apps each filled desktop 3, and its
tile had only one of them. Where a window fills the display, Stage Manager moves the strip past the edge: the other app's window was
listed at 205 × 161 points, 102 points left of the main display. That is on the second display, so by its middle it was that one's. The
file had it on desktop 3 all along. Of ten apps' windows on both displays it was the only one told wrongly.

So a window that small and that near past an edge is where the file says; if the file doesn't have it yet, where it stood before. An
ordinary small window can be there too: dragged there from the other display, it stays on its old tile until the file is written.

**Not tried:** Stage Manager off, switching on a second display that has several desktops, and one set of desktops for all displays.
