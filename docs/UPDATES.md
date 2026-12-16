# Updates

Meniscus offers its own releases and installs one at a click. The owner chose this on 2026-12-17, over a public page for the
builds and over installing without asking.

## What the person sees

- **In the bar's right-click menu:** "Update to 0.3.0 and Restart", at the top, only while there is one.
- **Settings › General:** the version, what the last look found, "Check Now", and the new version's notes beside its button.
- **Nothing on the bar,** and no notification. If an update fails, Settings opens and says why; the app goes on as it was.

It looks half a minute after it starts, and then once a day. If a look by itself fails, say without a network, it says nothing and
tries again an hour later.

## How it gets a release

The repository is private, so GitHub has to know who asks. The app asks the GitHub CLI for the owner's sign-in
(`gh auth token --user MarcusLai07`), at each look and each download. It isn't kept, written down or printed, and goes only to
`api.github.com`: GitHub answers a download with another address, and the sign-in is taken off before that one is asked. An app
doesn't get the shell's `PATH`, so `gh` is looked for in the few places it is installed to.

The latest release counts if it isn't a draft or a pre-release, its version is higher, and it holds `Meniscus-<version>.zip` with
GitHub's checksum. Anything else counts as a look that failed. A look or a download gives up after ten minutes.

## What is checked before anything is replaced

1. The zip has the size and the SHA-256 that GitHub lists.
2. It holds one `Meniscus.app`, with this bundle ID and the release's version, higher than the running one.
3. Its signature is whole, and meets the running copy's own designated requirement. macOS uses the same test to tell whether
   an app may keep its permissions, so an update that passes keeps them. A copy signed for one build only can't update itself.

Then the two change places in one step of the file system, so there is an app at every moment, and the old one goes to the Trash. A
small helper waits until this process is gone and opens the new one. To go back, quit, and put the copy from the Trash in its place.

A copy macOS runs from a hidden place, as it does with a download opened where it landed, can't replace itself and says so.

## In the code

`BarModel/Release.swift` reads GitHub's answer, compares versions and says when a look is due. `Engine/Updater.swift` fetches, checks and
replaces. `App/Updates.swift` keeps what is known, for the menu and Settings.

`Meniscus.app/Contents/MacOS/Meniscus --update` looks once, says what it found and quits. It changes nothing.

To try the whole way without a release: pack a copy with a lower number in `VERSION`, and update it to the release that is out.

## Tried on 2026-12-17

A copy numbered 0.0.9, in Applications beside the installed one, updated itself to the 0.1.0 on GitHub from its right-click menu:
four seconds from the click to the new one running, with its permissions, the signature whole and the old copy in the Trash. From a
folder inside Documents macOS first asks whether Meniscus may use that folder, and the update waits for the answer.

Not tried: no network, a failed download on the real bar, and whether opening at login outlasts an update.
