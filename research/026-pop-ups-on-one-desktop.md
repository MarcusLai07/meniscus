# 026: pop-ups on one desktop only

2026-12-24, macOS 27.3, two displays, three desktops on the larger one.

**Question.** On some desktops a widget's card, a folder of the dock or the player didn't show when it was pressed. Why?

**How.** A program that only reads listed our own windows and the desktops the window server has each on. Then invisible windows of
its own, and last a test copy of the app that lost its pop-ups' desktops on purpose, with the fix and without. Private calls, for the
experiment only: the app has none of them.

| | Answer |
| --- | --- |
| Our windows that showed | On all three desktops |
| Our pop-ups that were hidden, eight hours after the start | Most on the first desktop alone |
| Such a card, pressed on the second desktop | Open for the app, not on screen for macOS |
| A new window, hidden and shown again, also after a change of desktop | Stays on all three |
| One that lost the window server's mark for all desktops, shown again | On one desktop |
| The same, given the `collectionBehavior` it has already | On one desktop: AppKit sees no change |
| The same, with `.canJoinAllSpaces` taken away and put back | On all three |
| The app's card, lost on desktop 2 and pressed on 3 | Without the fix it doesn't show, with it it does |

- So a window that shows again is put on all desktops anew (`NSWindow.rejoinDesktops`). *It wasn't enough: see below.*
- One that moves to another display and back is on all of them again. That is why the clock's panel, which is one window for both
  displays, seemed to be well.
- Not known for certain: when macOS takes the mark away. The Mac had slept in between and its displays had come back, which is the
  likely moment. A change of desktop isn't it. It wasn't tried, as it needs a display unplugged.

## Again, 2026-12-27

macOS 27.3, two displays, three desktops on the larger one. **Pop-ups again opened on one desktop only, until the app was started anew**,
in 0.10.1, which has the fix above. No crash report.

The window server keeps two things: a mark that a window belongs to all desktops, and the desktops it is on. The first experiment only
took the mark away. A window can also keep the mark and be on one desktop. Invisible windows, each tried four times or more:

| Shown again by | Mark gone | Mark kept |
| --- | --- | --- |
| Nothing but ordering it in front | On one | On one |
| `.canJoinAllSpaces` taken away and put back at once (the fix above) | On all | **On one** |
| The same, with a turn of the run loop between | On all | On all |
| `.moveToActiveSpace` in between, or closing it first, at once | On all | On one |
| A new window | On all | On all |
| Taken away when it hides, put back when it shows | On all | On all |
| The same, hidden and shown at once | On all | On one |

- Off and on at once is no change, so nothing is worked out anew. **A window of ours is therefore on every desktop only while it shows**:
  it leaves them when it hides and joins them right before it shows (`joinDesktops`, `leaveDesktops`).
- The app's own classes, with nothing in them, lost both ways: a card, the clock's panel, a piece under another and the player's window
  came back on all desktops 72 times of 72, within 60 ms. With the code of 0.10.1 none came back that had kept the mark.
- Moving, showing and hiding a window on both displays 472 times didn't lose it once. What does is still not known, nor which of the two
  ways the real ones were lost: the first time their marks weren't read, the second time the app had been started anew.
