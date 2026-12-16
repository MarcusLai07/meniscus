# 018: hearing what the Mac plays

2026-12-16, macOS 27.2.1, built-in speakers. `menubar-fluid --visualizer aurora|curtain` in the packed app, with a made-up
tune at a fiftieth of full loudness (`afplay`), and throwaway tools. Counts and loudness only; no sound was kept.

**Questions.** Can one tap hear every app? What does macOS show meanwhile? Does it let go when nothing plays?

| Tried | Seen |
| --- | --- |
| A mono tap of everything, in a device of its own without the output | Works. With the output in it, a headset's own microphone could come along, so it stays out. |
| The app was allowed "System Audio Recording" for the equalizer | macOS didn't ask again |
| Core Audio's "is running somewhere" of the output | Tells when the first app starts and, without our tap, when the last one stops |
| "Is running output" of each process, once a second | Tells who plays while we listen ourselves |
| An app that plays only silence | Counts as playing. Nothing heard for 30 s, so the tap was let go, and taken up at once when another app began |
| An ordinary window over the whole display, 4 s | The light and the tap stopped within a second and came back within a second |
| macOS's recording dot, looked for in the window list (`StatusIndicator`, 28 pt), 12 s each | **None**, with the output in the device or without. A screenshot lights it within a second, for about three. |
| Our own microphone light, while the tap was read | Lit, with no microphone in use: the tap's device counts as one with an input that runs. `PrivacyWatch` leaves out joined devices now, and it stays dark. |

So the dot that [013](013-shaping-the-sound.md) saw was most likely from the screenshots it was looked for with. A tap is
not shown to the person at all, which makes it the app's own job to listen no more than it must.

**Cost**, with the Mac left alone, each once: the display chip's load and the window server's share of a core.

| | Chip | Window server |
| --- | --- | --- |
| Nothing moving | 14% | 27% |
| Aurora, a pixel a point, 30 a second | 30% | 39% |
| Aurora, half of that | 26% | 38% |
| Aurora, half, 20 a second | 22% | 32% |

The app's own share is 1.2 to 1.5% of a core, and 0.0% at rest. Most of the cost is the window server blending the light with
everything that lies over it, so drawing less helps little and drawing less often helps more. The Curtain covers a third of the
display: 20% and 31% in a shorter run.

**Not tried:** headphones, switching outputs while it plays, a second display, a call, locking the screen, Low Power Mode,
Reduce motion, and answering macOS's question with no.
