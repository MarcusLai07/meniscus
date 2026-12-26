# Contributing

Thank you for wanting to help. There are two ways: a pull request, or [a sponsorship](https://github.com/sponsors/MarcusLai07).

## A pull request

Only the owner can push to this repository. You work in a copy of your own:

1. Press **Fork** on GitHub, clone your fork, and make a branch there.
2. Change what you want, and commit it to that branch.
3. Push the branch to your fork, and open a pull request to `main` here.

GitHub then builds it and runs the tests, on macOS 15 and on macOS 27. Until one of your pull requests has been merged, that waits
until the owner allows it.

For anything larger than a fix, open an issue first and say what you have in mind. It may be planned already, or not fit.
The owner reads each pull request and decides what goes in.

## Building it

You need a Mac with macOS 15.6 or later and Xcode 26 or later. There is nothing to install besides.

```sh
swift build
swift test
swift run meniscus --panels DIR   # pictures of everything, made up; nothing is drawn on the screen
```

Only one app can have the menu bar. Quit Meniscus and any other menu bar manager before you run your own copy with
`scripts/app.sh` and `open .build/app/Meniscus.app`.

- What can be worked out without macOS goes in `BarModel`, with a test. `Engine` talks to macOS, and `App` draws.
- No packages from others, please.
- A person's sign-in stays on their Mac. Its cookies, keys and tokens are never printed, written to a file, put in code or a test, or
  sent anywhere but to the service they belong to.
- Use made-up names in tests and pictures: no real people, window titles or events.

## The clean-room rule

Read [the clean-room rule](docs/DEVELOPING.md#clean-room-rule-read-before-touching-the-engine) before you touch the engine. If you have
read PlatformRuntimeKit's code or taken it apart, please don't work on the engine.

## The licence

Meniscus is under [GPL-3.0](LICENSE), and so is what you send in. You keep the copyright on it.

## Something that isn't safe

Don't write it in an issue. Use **Report a vulnerability** under the repository's Security tab, which only the owner can read.
