# Tools widget

A grid of small tools on one card, each with its own page. The tile opens up while the microphone is off or a memo records.

| Tool | Where from | Needs, and limits |
| --- | --- | --- |
| Microphone | CoreAudio's mute, shared with Calls | Nothing. Some microphones have no switch. A call app still shows you as unmuted. |
| Colour | `NSColorSampler` | Nothing. The last seven are kept. |
| Screenshot | `/usr/sbin/screencapture`, into macOS's own screenshot folder | Screen Recording. Screen takes the main display. Choosing is given up after 2 minutes. |
| Convert | Exact factors; money from frankfurter.dev (`providers=ECB`) | The internet for money, asked once a day, only while Money shows. |
| Voice memo | `AVAudioRecorder`, to `~/Music/Meniscus` | Microphone, asked by Record. |
| Sounds | Noise made in code | Nothing. Stops after 25 minutes, an hour, or when told. |
| Habits | Kept in the app's settings | Up to five; only the last seven days are kept. |

The memo's level is read eight times a second, only while its page shows and records; otherwise the time once a second.
