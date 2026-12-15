# 012: a YouTube sign-in copied from the browser

2026-12-15, macOS 27.2.1, with a Chromium 159 browser as the default one. `--music check-sign-in
[minutes]` (`Sources/App/MusicAlone.swift`), in a web session that is thrown away. Only names, counts and
yes or no were printed, never a value.

**Question.** Does YouTube Music take a sign-in copied out of the person's browser, and for how long?

| Tried | Seen |
| --- | --- |
| How the browser keeps cookies | The usual Chromium way: an SQLite file per profile (version 24), values marked `v10`, the password in the Keychain. Readable while the browser runs. |
| 15 YouTube cookies, none of Google's | Signed in, on the first page |
| The same copy 11 minutes later | Signed out. The browser had renewed 5 of the 15 (the two `SIDTS`, the three `SIDCC`) 47 s before. |
| Copied again | Signed in at once |
| A profile that isn't open in the browser | Its cookies had last changed 20 hours before: only a browser in use renews |
| Blocking `RotateCookies` and `/logout` for the copy with a content rule | Blocked; other addresses on the same hosts still load. "a\|b" isn't allowed in a rule's pattern, so each address is a rule. |
| Reading the key with `LAContext.interactionNotAllowed` | macOS asked the person all the same |
| With `SecKeychainSetUserInteractionAllowed(false)` | Fails at once, without a question, on a keychain made for the test |
| A new build | macOS asks again, also after Always Allow: an unsigned build is another program each time |

**With the widget's own sign-in, 45 minutes:** it took over 4 renewals, and the site took it as signed in all
77 times it was asked, every half minute. Signing out in the widget left none of the 15 cookies there, and the
browser stayed signed in.

**Not tried:** a song while signed in (it would go into the person's history), another Chromium browser,
days of use, and what Google does if it ties sign-ins to one browser on one device. Chrome has begun that
on Windows and says macOS follows; a copy would then stop working altogether.
