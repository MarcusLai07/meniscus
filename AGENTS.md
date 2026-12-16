## Workflow

This repo follows the owner's workflow from Graphitree: the stations work moves through from an idea to production, what each is for, when work leaves it, and which skill to use there. Before you start a task, run `graphitree workflow` or call Graphitree's MCP tool `get_workflow`, and follow what it says. The repo's own skills come first. Graphitree's skills for the stations they leave empty are linked into `.agents/skills/` and `.claude/skills/` and kept out of git, so don't commit them or copy them in.

## Workflow in this repo

The owner's own menu bar app, built from scratch. It's on trial: Menubar (`../menubar`) is still the daily one. [SPEC.md](SPEC.md) says what it should do, [docs/ENGINE.md](docs/ENGINE.md) how it works, and [README.md](README.md) has every command.

**The clean-room rule comes first** ([README](README.md#clean-room-rule-read-before-touching-the-engine)): nothing from `prk-bin`, or learned from it, comes in here. Widgets are designed fresh, with Menubar's as a reference only, and no code is copied.

**Nothing personal in the repo:** no names of people or of apps seen on the owner's Mac, no window titles or events. Experiments print counts.

### The stations here

- **One session, not a team.** Most work touches `Surface`, `AppController` and `SettingsWindow`, and only one copy can hold the bar. Fresh reviewers are still subagents.
- **Shape:** a widget or a change to the engine gets a page in `docs/`, with two or three looks to pick from. What macOS really does is found out by experiment and written down in `research/`.
- **Plan:** only for work of more than one session, in `plans/`, which git ignores.
- **Build:** what can be worked out without macOS goes in `BarModel`, test first. `Engine` talks to macOS, and `App` draws.
- **Prove:** `swift build`, `swift test`, then `swift run menubar-fluid --panels DIR`: look at the pictures right to their edges, and at its warnings. Then the real bar, as below. There is no linter, formatter or CI.
- **Review:** by a fresh reviewer for anything bigger than a quick fix, against the page in `docs/`.
- **Integrate:** a branch for each task. Commit only when the owner asks. The message reads like those in `git log`: what changed, the number of tests, what was checked on the real bar and what wasn't, and the AI trailer. There is no remote, so no pull request: on the owner's yes, merge into `main` here, though `release` leaves that out. Don't add a remote or push.
- **Ship:** not while it's on trial. When that ends, settle this with the owner.

### Testing on this Mac

The owner allows test copies of this app on their own Mac (2026-12-16). Here this replaces the rules in `house-rules` and `mac-conventions` about asking before a launch, never launching a built copy, and giving it another bundle ID: several faults only showed on the real bar.

- **Check offscreen first:** `swift test`, and `swift run menubar-fluid --panels DIR` for how things look.
- **Fine without asking:** pack it with `scripts/app.sh`, close Menubar and run it on the real bar in its place, and change its own settings for a test, if they're put back. Pictures show only the wallpaper and our own windows.
- **Only while the Mac is idle:** anything that moves the pointer, takes the focus or switches desktops. Put all of it back.
- **Ask first:** quitting any other app, resetting permissions or settings, and experiments that move the real icons or add one. The app gathering its hidden icons as it runs is not an experiment.
- **The owner's alone:** macOS's permission questions, passwords and sign-ins.
- **The copy on trial** runs from `.build/app`, where `scripts/app.sh` packs. You may stop it, whoever started it, and put the new one in its place.
- **Afterwards:** leave one copy running if one was, stop anything else you started by its process ID, and say what wasn't checked live.
