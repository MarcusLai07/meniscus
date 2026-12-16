# 013: an equalizer for the YouTube Music page, and whose sound it is

2026-12-16, macOS 27.2.1. `menubar-fluid --music check-sound DIR` in the packed app
(`scripts/app.sh`), and throwaway tools. Signed out, in a web session that is thrown away, at a
fiftieth of the loudness or less.

**Questions.** Why does a sound controller not list the player? Can the player shape its own sound?

| Tried | Seen |
| --- | --- |
| Core Audio's list of processes, with the player started by `swift run` | The sound is played by `com.apple.WebKit.GPU`, a helper. macOS holds the app whose terminal started the player responsible for it, not the player. |
| The same from a packed app | The helper belongs to `menubar-fluid` |
| Web Audio in the page: `createMediaElementSource` on the site's `<video>` | Runs, and hears nothing: loudest sample 0.0000, through an ad and over 20 s. The site streams through Media Source Extensions. |
| The same with an ordinary sound file in the same page | 0.4883, so the test itself works |
| A Core Audio tap on our helper, played back on the same output | Works, once macOS allows "System Audio Recording" |
| First time that tap is set up | The call doesn't return until the person has answered: 62 s here, with the app standing still. It needs a thread of its own. |
| A new build, signed the same way | Still allowed |
| Every band at -12 dB; the lower six; nearly flat | -15.9 dB, -5.1 dB and 0.0 dB on the loudest sample |
| The bar while the tap is read | macOS's purple recording dot beside the clock. It wasn't there before. **Later:** most likely lit by the screenshots themselves ([018](018-hearing-the-mac.md)). |
| Core Audio's list while the equalizer works | `menubar-fluid` itself plays too |
| The sound controller that didn't list the player before, with the packed app playing | Lists it |

So the equalizer takes the sound over only while music plays and a band is off the middle. Until
something has come through the tap, the music keeps playing the ordinary way, so a "no" from macOS costs the
equalizer and not the sound.

**Not tried:** other outputs than the built-in speakers, switching outputs or a headset's microphone while it
plays, hours of playing, and what it costs in power.
