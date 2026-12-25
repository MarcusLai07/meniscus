# 027: our covers under another app's island

2026-12-25, macOS 27.3, the built-in display with a notch.

**Question.** Another app's island round the notch was drawn over by our covers: our glass blurred both its ends. Can our windows stay
under one of another app's at the same level?

**How.** A program that only reads listed the windows on the bar with their levels, front to back. Then two small programs of ours, each
with a nearly invisible window at level 25: the second ordered its window below the first one's, by its window number.

| | Answer |
| --- | --- |
| The island's window | Level 25, 601 to 868 pt, as our covers: the menus' to 639, the hidden icons' from 843 |
| At the same level | The window shown last is on top, whoever owns it |
| `NSWindow.order(.below, relativeTo:)` with another app's window number | Works. In the window list 0.3 s later, not yet at once |
| Then moved, or moved with an animation | Stays below |
| `orderFrontRegardless()` | On top again |
| Taken out, then ordered in below | Comes in below |
| Below a number that is no window | Shows all the same |

- So a cover is ordered below the island when it comes, and again when it is found in front of it. In between, nothing is asked of macOS.
- Covers at 24 would be under every island, but the menu bar is at 24 itself.
- An island at a higher level was never drawn over.
- Not known: an app that brings its island to the front over and over, or two islands on one bar.
