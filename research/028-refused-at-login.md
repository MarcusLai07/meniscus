# 028: refused at login

2026-12-28, macOS 27.3, 0.10.2 opened at login after a restart of the Mac.

**Question.** The dock came up and the bar stayed macOS's own, for as long as Meniscus ran. Started by hand it's well. Why?

**How.** The copy with the fault was left running and only read from outside: its windows, and what macOS had logged about it. A second
program read the same bar at the same time. Then a throwaway program that made macOS refuse it on purpose, and last a test copy of the app.

| | Answer |
| --- | --- |
| The bar as another program read it | Whole: every icon and the pill's three |
| Icons the faulty copy knew | Only those of the two apps that had started after it |
| `AXIsProcessTrusted()` in it | True |
| What the apps logged that it asked in its first 23 seconds | `decision=denied`, `denialCached=1`: 37 of 38, macOS's bar process too |
| What the apps logged that it asked later | `decision=allowed`, all 7 |
| macOS's permission service (`tccd`) meanwhile | `Too many open files`, 641 times in 31 seconds: it couldn't read our signature, so it said no |
| Others it said no about | One other app that opens at login |

So each app asks macOS once about a process that reads it, and keeps the answer for as long as that process runs. At login macOS couldn't
answer for half a minute, with gaps of a few seconds, and that is when we read the bar for the first time.

**On purpose.** A program whose own file is deleted while it runs can't have its signature read either:

| | Refused by the bar's process | `AXIsProcessTrusted()` |
| --- | --- | --- |
| File there | No | True |
| File gone, and only then asked either | Yes, -25211 | False |
| File gone, `AXIsProcessTrusted()` asked before | Yes, -25211 | True, as at that login |
| File gone, the bar's process asked before | No, for the 10 s it was asked, while another app refused | |
| File back after one of the two refusals, for 9 s | Still | As it was |
| File back, in a second process of the same program | **No**, after 0.13 s | True |

- -25211 (`apiDisabled`) is the refusal alone. With the permission none of 48 apps gave it: they gave -25212, -25205 or -25204.
- Either answer is kept. Asking again didn't help, here or in the ten minutes after that login. A new process is asked about anew.
- One that starts during the bad spell is told it has no permission, and hadn't heard otherwise after those 9 s.

**So** a second process of ours asks the apps that refused, and once they'd answer it twice in a row, five seconds apart, Meniscus starts
anew ([ENGINE](../docs/ENGINE.md) 4.1).

**On the real bar.** The test copy's file was taken away while another app started, which then refused it, and was put back. Three times a
new Meniscus ran within 7 to 14 seconds, with its pill, and the app in front stayed the same. With the clock's panel open it hadn't started
anew after 14 seconds; 5 seconds after the panel closed it had.

Not known: what used up the service's files, and how often it happens, as the log had only this one login. Not tried: a real login with the
fix, the app told at its start that it has no permission, and a microphone in use.
