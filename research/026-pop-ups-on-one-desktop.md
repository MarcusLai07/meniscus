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

- So a window that shows again is put on all desktops anew (`NSWindow.rejoinDesktops`).
- One that moves to another display and back is on all of them again. That is why the clock's panel, which is one window for both
  displays, seemed to be well.
- Not known for certain: when macOS takes the mark away. The Mac had slept in between and its displays had come back, which is the
  likely moment. A change of desktop isn't it. It wasn't tried, as it needs a display unplugged.
