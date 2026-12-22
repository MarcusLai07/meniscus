# 025: heat, and the microphone, without a permission

2026-12-22, macOS 27.3, Apple silicon, ten cores. For the widgets in [WIDGETS.md](../docs/WIDGETS.md).

**Question.** Can the app read how warm the Mac is, mute the microphone for every app, and tell which apps use it, with no
permission and no helper?

**How.** A program that only reads, and prints counts. Muting itself was not tried here: only whether macOS says it can be set.

| | Answer |
| --- | --- |
| Heat sensors, through IOKit's HID services | 47, all read in 52 ms: slow enough for a queue of its own |
| Of these, the chip's (`PMU tdie`) | 14, at 41 to 45° with little to do |
| Sensors that aren't there but answer | Some say −22°: anything outside 0 to 120 is left out |
| The battery's | 27 to 28° |
| `ProcessInfo.thermalState` | Answers on every Mac, in four levels: what is shown where the sensors say nothing |
| The built-in microphone's mute, and its volume | Can both be set, on the main element |
| Processes known to CoreAudio | 32, of which 28 have a bundle identifier |
| Which of them record now | Said for each, by `kAudioProcessPropertyIsRunningInput` |

- The sensors have no public interface. If a macOS takes it away, Heat falls back to the four levels.
- Another user's processes say nothing about their CPU time or memory (703 of 1054 did): the list of the busiest is of the
  person's own apps.
- Not known yet: how a microphone without a mute switch answers.
