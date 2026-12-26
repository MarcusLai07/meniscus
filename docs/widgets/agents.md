# Developer and agents

Claude Code's questions, answered on the card (**Allow once** or **Deny**, never "always"), its sessions and usage; today's Xcode builds; long commands; pull requests that wait on you.

**What needs you.** The tile opens for a question ("Claude asks"), and for a session that waits in Claude Code itself for a choice, a plan's
approval or a question left to it ("Claude waits", with the project's name). A hidden dock comes up for each once. After an hour a waiting
session no longer counts. With sessions off in Settings, only the questions do.

**From where.** Claude Code's hooks and status line, a zsh file and each script's message come over a socket in `~/Library/Application Support/Meniscus/agents/` (this user only, only while the widget is on). Builds come from DerivedData, read only. GitHub comes through `gh`, off until switched on.

**Usage** has two sources, and the newest change counts. Claude Code's status line gives it, but only in a terminal: tried on 2026-12-26 with
Claude Code 2.1.357, a session without one (`claude -p`; Claude's own app starts its sessions without a terminal too) runs the hooks and never the status line. What
`Stop` is told has no usage in it, nor have the fields documented for every hook. So while connected the widget also reads `~/.claude/state/rate-limits.json`, if a mod of Claude Code's keeps it:
`{"at": ms, "limits": [{"kind": "five_hour" or "seven_day", "percentUsed": 0–100, "resetsAt": ISO 8601}]}`. It is looked at every 30
seconds, every 5 while the card is open. Meniscus writes no such file and brings no such mod.

**Needs.** Your click on **Write these lines** before `~/.claude/settings.json` changes; one `source` line you paste into `.zshrc` yourself; a recent `gh`, signed in.

**Safety.** The hook script prints only the card's own two answers. Anything else, Meniscus gone or hung included, is silence, so Claude Code asks as always. Allow works after half a second in sight. A question too long to show whole, or one that is not yes or no, is left to Claude Code. Prompts and tool results pass through and are thrown away.

**Measured** (2026-12-22, Claude Code 2.1.351, a real session). Claude Code shows its own question at the moment the hook starts, so
nothing waits for the card. Escape there ends the hook within 0.2 s, tells the widget by `Interrupt`, and leaves no process. Not
tried: a question allowed or denied from the card in a real session.

**Limits.**
- A question answered in Claude Code goes from the card when the tool has run, the turn ends or is interrupted, or the script is ended; until then it may linger.
- A command shows only once finished. The word after the program is told only for programs with subcommands (`swift test`).
- `CLAUDE_CONFIG_DIR` isn't followed. The `Interrupt` hook needs Claude Code 2.1.335.
- Codex and Linear couldn't be tried, so they are left out. No keys are kept.
