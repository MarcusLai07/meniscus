# 019: what the app asked macOS too often, and two things that never worked

2026-12-16 and 17, macOS 27.2.1, about 120 running processes.

**Question.** The app took 1.2 to 2.7% of a core with nothing happening, and 3.1% on average over five hours. Which of its
questions to macOS cost that, and which are needed?

## A. Who runs

The observer asked all running apps for their kind and bundle ID every 2 s, to know which of them can have items.

| Asked | Time | Of it, CPU |
| --- | --- | --- |
| Kind and bundle ID of every app, every 2 s | 15 to 17 ms | 8 to 10 ms |
| The same again at once (a tight loop) | 0.9 ms | |
| Only their process IDs | 0.02 ms | |

macOS keeps the answers for a moment only, so measuring in a loop hides the cost. An app's bundle ID never changes. Its kind
can, mostly just after its start, so a no is asked again for ten seconds and then once a minute (`Kept`), and at once when the
app comes to the front.

## B. Core Audio's listeners can't be taken away

`AudioObjectAddPropertyListenerBlock` and its remover match by the block. Swift makes a new block at each call, so the remover
finds none and still returns 0. After adding and removing one 20 times, one change of the property called us **21 times**.

So `HAL.Runs` listens to a device once, for good, and who is told stays the same; whoever no longer cares ignores it.

## C. Tooltips in an app that is never in front

macOS shows none in an app that isn't active, and this one never is. `allowsToolTipsWhenApplicationIsInactive` on the window
changes that. With a test app in the background and the pointer held still on a button for 3.5 s, the number of its windows:

| | Before | After |
| --- | --- | --- |
| As the app was | 1 | 1 |
| With the window's permission | 1 | 2 |

The first try of this proved nothing: the test app was active, and then tooltips come by themselves.

On the real bar the "⋯", Control Center and the icons in the reveal bar then show theirs.

SwiftUI's `onHover` does work there, in a panel that never takes the keyboard, with the app in the background.

## What it costs now

The packed app on both displays, with nothing playing, in six rounds of 10 s each, minutes apart and with the Mac in use:

| | Share of a core | Mean |
| --- | --- | --- |
| Before | 2.8 3.0 2.8 2.1 1.4 1.2% | 2.2% |
| After | 1.6 0.8 1.3 0.9 1.0 1.5% | 1.2% |

**Not known:** the average over hours, which was higher than at rest before too, and the cost on battery.
