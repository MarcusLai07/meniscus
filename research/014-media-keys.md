# 014: who gets the media keys

2026-12-16, macOS 27.2.1. `menubar-fluid --music check-keys` in a packed copy with a name of its own, too quiet to
hear; real key events; and a small second player that only says it plays. Who holds the keys was read from what
`mediaremoted` writes to the system log ("ActiveNowPlayingClient changed").

**Questions.** Do the media keys reach the player? What happens once its page is unloaded?

| Tried | Seen |
| --- | --- |
| A song in the page, nothing done for it | WebKit registers it with Now Playing, as `menubar-fluid` in the packed app |
| Next, Previous, Play/Pause with the song there | All three work, through WebKit and the site |
| Paused for 11 minutes, page kept | WebKit stays registered until the page is unloaded |
| Page unloaded, nothing done for it | The keys go to the app that played before, here the browser |
| Our own entry (`MPNowPlayingInfoCenter`), paused, added when the page is gone or at launch | Passed over. A paused entry that never played takes the keys from nobody, and isn't next in line either. |
| The same, with our `playbackState` also following the music while WebKit shows it | WebKit keeps the keys while the page is there. Unloaded, they come to us. |
| Play then | The page loads and the song goes on where it was |
| Another player plays and pauses after ours paused; then our page is unloaded | The other one keeps the keys; ours is next when it quits |

So macOS goes by who played last, and counts WebKit's helper apart from the app. Our entry is empty while WebKit
shows the song; it only passes on when the music plays.

**Not tried:** straight after logging in with no other player around, headphone buttons, and how the two entries look in
Control Center while a song is paused.
