# YouTube Music: design

Status: round 1 (§4) is written. It was tried signed out, beside Menubar and on the real bar. Signing
in by copying the browser's sign-in is written too, and was tried in a throwaway session.

Decided 2026-12-15: widgets are designed fresh, with new code and new looks. Menubar's are a
reference for what they do and what went wrong, and no code is copied from them, which leaves
this repo's licence open. YouTube Music comes first.

## 1. One page, two faces

The older widget has a hidden page for the sound, its own requests to YouTube Music's web API,
and its own drawing of every list: about 5,900 lines, much of it tied to the site's internals.

Here there is one page ([research/011](../research/011-one-music-page.md)):

- **The player is ours**: cover, title, artist, progress, play, next and previous, drawn in the
  theme and moving with the shared spring.
- **Browsing is the site itself**, in the theme's colours: Home, search, library, Up next and
  lyrics. It is the same page that plays, shown in a panel when asked for.

What that costs: the lists look like YouTube Music's, recoloured, and not like ours. What it
saves: the API client, the parsers, the menus, the queue commands and most of the breakage when
the site changes.

## 2. Parts

| Part | Where | Does |
| --- | --- | --- |
| `Playback`, `Resume`, `MusicSleep`, `MusicSite`, `CardPlace` | `BarModel/Music.swift` | Where the song is between reports, what to come back to, when to unload, which addresses stay inside, where the card sits. Pure, tested. |
| `Arrange.place(widgets:)` | `BarModel` | Several widgets on the bar, each with the widths it can take. Pure, tested. |
| `MusicPage` | `App` | The one web view: loads it, unloads it, passes commands, listens to standard media events, lays the theme over the site. |
| `MusicView`, `MusicPillView` | `App/MusicViews.swift` | Our drawing: the card, the strip above the site, the pill. |
| `Music`, `MusicWindow` | `App/Music.swift` | Runs it: one window that is the card on the desktop, or the panel under the pill. |
| `BrowserCookies` | `BarModel` | Opens a Chromium browser's cookie values, and knows which ones are the sign-in. Pure, tested. |
| `SignInBrowser` | `Engine` | Reads the default browser's profiles, cookies and key. Never writes there. |
| `MusicSignIn`, `SignInView` | `App/MusicSignIn.swift` | The choice, the copy, taking over renewals, signing out. |
| `Equalizer`, `Biquad` | `BarModel` | Ten bands, the presets, and the filters they make, turned down so nothing gets louder than it was. Pure, tested. |
| `SoundShaper` | `Engine` | Takes the sound of our own WebKit helper, filters it and plays it. |
| `MusicSound`, `SoundView` | `App/MusicSound.swift` | The volume, the equalizer, and their panel. |
| `PlayerPanel`, `EqualizerBands`, `SignInRow`, … | `App/PlayerPanels.swift`, `App/LiquidSound.swift` | What the sound panel and signing in are built from, drawn for each style; Liquid's equalizer is one surface with ten floats ([THEMES.md](THEMES.md)). |
| `MusicKeys` | `App` | Now Playing and the Play key while the page is unloaded. |
| `MusicAlone` | `App` | `--music`, and the self-checks. |

How it behaves:

- **Nothing loads until it is needed.** The last song, its cover and its place are remembered, so the
  card is there at launch; the page loads at the first Play or Browse.
- The page unloads after ten minutes with nothing playing and nobody browsing. Play loads it again and
  returns to the same place, after any ad.
- While nobody browses, the page waits at full size in a 1×1 clear window, so it isn't laid out again.
- The progress line steps once a second, only while the song plays where it can be seen.
- Covers are decoded at the size they are drawn.
- Opening the player to search takes the keyboard, and so does clicking in the site. Our own buttons
  don't. The app in front stays in front, and closing the player gives the keyboard back.
- During an ad the player says "Ad" and keeps showing the song. Ads are left alone.
- Links to anywhere but YouTube Music and Google's sign-in open in the person's browser.
- Off stops the music and drops the page; the sign-in stays.

The site's own markup is used for three things only: next and previous, the search box, and the playing
song's id. All are in `Script` in `MusicPage.swift`.

**Sign-in** is copied from the person's default browser, decided by Marcus 2026-12-15. A plain
redirect can't do it: signing in over there signs in only that browser, and macOS shares no web session
with an app's own page. The site's Sign in button, or the right-click menu, shows the profiles that are signed
in to YouTube. Choosing one copies it. "Use another account" opens Google's page in the browser, and the list here
follows. Only Ardia is known so far (`SignInBrowser.known`); with any other default browser, or by choice,
Google's page opens in the player and the person types there. Google may refuse that, and passkeys don't work in it.

- **Only YouTube's own sign-in is read**: about 15 cookies. None of Google's, which open the whole account,
  and none of other sites.
- **macOS asks before it gives out the key** to the browser's cookies, and only after a profile was chosen.
  The key stays in memory. Values are never printed, and end up only in the player's own web store.
- **The browser stays in charge.** It renews its sign-in every ten minutes or so while YouTube is open in it,
  and the older copy stops working within a minute ([research/012](../research/012-copied-sign-in.md)). So the
  player watches the browser's cookie file while its page is loaded, and takes each renewal over.
- **The copy never renews or ends itself.** It is the same session as the browser's: renewing could push
  the browser out, and the site's "Sign out" would. Both addresses are blocked, and signing out here only forgets the copy.
- **When something is wrong** the player and the pill say what and what to do: no connection, YouTube Music can't be
  reached, a song that won't start, or signed out. A page that failed to load is loaded again on the next
  Play or browse, and opening the player signed out shows the list of profiles.
- After a restart the key comes without a question only if the person chose Always Allow. That holds for one
  build: an app signed the same way each time keeps it. Otherwise the player asks to choose the profile again,
  once the old copy has run out.

**Sound**, asked for by Marcus 2026-12-16. The speaker button, or "Volume and Equalizer…" in the right-click menu,
opens a panel; by itself it doesn't load the site.

- **The volume is the site's own**, kept here and set again for each song. Until it is touched here, the site's stays.
  The small speaker mutes, and brings back the last volume that stayed for a second.
- **The equalizer** has ten bands and five presets. WebKit lets no page shape streamed sound, so the app takes the
  sound of its own player with a Core Audio tap ([research/013](../research/013-shaping-the-sound.md)). macOS asks
  once, for "System Audio Recording". Nothing but our own helper is tapped, and nothing is kept.
- It is only active while music plays and a band is off the middle. macOS most likely shows no recording
  dot for it: one was seen here at first, but a screenshot lights it too ([research/018](../research/018-hearing-the-mac.md)).
- If macOS says no, or the output can't be used, the music plays as it is and the panel says so.
- **It needs the packed app** (`scripts/app.sh`). Started from a terminal, the player's sound and permissions
  count as the terminal's, which is why a sound controller didn't list it. It lists the packed app (Marcus, 2026-12-16). The packed app has a web
  store of its own, so it needs signing in once.

**Media keys and Now Playing.** With a song loaded WebKit does both, and the keys work through the site. Unloaded, the player
shows its last song there itself, paused, and Play brings it back ([research/014](../research/014-media-keys.md)).
macOS gives the keys to whoever played last, so a video paused after the music keeps them, and right after launch
they may still be another app's.

## 3. Where it lives

Decided 2026-12-15: both, and the person picks one in Settings or from a right-click.

- **Desktop card.** On the desktop above its icons. Drag it anywhere; it unfolds in place, as an
  ordinary window until it is folded again. Its size goes with the style: Liquid's is wider, with a larger cover.
- **Menu bar pill.** In the first free gap on each display's bar, after the microphone and camera lights.
  It shows the title where that fits, else the cover and Play, and waits when there is no room. The
  player opens below it, goes along when the pill makes way, and closes on a click elsewhere. On a
  display whose menus haven't been read yet, the pill waits until that display has been used. "YouTube Music" in the right-click menus on the bar
  opens it too.

One at a time: there is one page, so one place to browse it.

A strip along the bottom edge was the third idea; it would compete with the Dock.

## 4. Rounds

1. The page, both looks, the choice, unloading, and `--music`. **Written.**
2. Signing in (§2). **Written.** A place per set of displays.
3. Volume and the equalizer (§2). **Written.**
4. Media keys (§2). **Written.** What daily use shows is missing: lyrics of our own.

Tried 2026-12-15 with `--music check` and with real clicks, silent and signed out: browsing, themes,
search, a song from its address with an ad first, resuming at 1:00, pause, play, seek, next, unloading and
waking to the same song, both looks, dragging, and playing a song with one click on it.

On the real bar the same day, with Menubar quit: the pill on both displays, short and very long app
menus, four themes, closing on a click elsewhere, its right-click menu, "YouTube Music" in the status pill's
menu, the choice in Settings, and a full-screen app. Fixed there, for the lights widget as well:

- A display whose menus were only guessed from the other one got the pill on top of "Window" and "Help".
- Menus long enough to carry on past the notch got the pill on top of them.
- A display kept the menu width of an app that had quit.

Not tried then: signing in, display changes, media keys, hours of playing.
