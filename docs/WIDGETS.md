# Widgets

Status: **built, 2026-12-22, in 0.8.0**. Drawn on New widgets for Meniscus, where
you liked all of the designs and took out smart home, the pet and business. The rest goes by the picks written there, look A for
every tile, unless you say otherwise.

**What it does.** Each new widget is one tile, as large as an app icon. The tiles share one capsule right of the dock, *the tray*.
A click opens a widget's card above its tile, one card at a time. A tile opens up only while something is live (a call, a question
from an agent), and only the most urgent one does: first what waits on you, then the rest. It opens where it stands. A widget can be on the menu bar instead, as a small piece with the same card
under it.

| Widget | What it shows | Where from | What it needs |
| --- | --- | --- | --- |
| **System** ([025](../research/025-heat-and-the-microphone.md)) | CPU, graphics, memory, disk, network, heat, the busiest apps | The Mac | Nothing |
| **[Tools](widgets/tools.md)** | Microphone off, colour picker, screenshots, converter, voice memo, sounds; habits | The Mac; money rates from the internet | Microphone for a memo, Screen Recording for a screenshot |
| **[Developer and agents](widgets/agents.md)** | Claude Code's questions and usage, Xcode builds, long commands, GitHub | Claude Code's hooks, Xcode's build log, a line for your shell, the GitHub CLI | Your yes before a file of yours is changed |
| **[Calls](widgets/calls.md)** | The time in a call, mute, what is next with Join | Which app uses the microphone; the clock's calendars | Calendar, as the clock |
| **[Weather](widgets/weather.md)** | Now, today, the week | Open-Meteo, for a city you type | The internet |
| **[Reminders](widgets/reminders.md)** | Today's, ticked off here; add one | Reminders | Reminders |
| **[Notes](widgets/notes.md)** | One pinned, the latest; a new one | The Notes app, while it is open | Automation |
| **[Photos](widgets/photos.md)** | One album, turning | Photos | Photos |
| **[Mail](widgets/mail.md)** | Unread with a preview; read, archive, bin | The Mail app, while it is open | Automation |
| **[Windows](widgets/windows.md)** | A switcher of windows, layouts, saved sets, dragging to an edge | The dock's own window reading | Accessibility and Screen Recording, as the dock |

**Rules they all keep**

- A widget that is off reads nothing. It starts when it is put somewhere, and stops when it is taken away.
- macOS is asked for a permission only by a click on the card's own button, never by a widget starting.
- An app is never opened to be read: Mail and Notes are asked only while they are open.
- Nothing is sent anywhere but where the table says. A key would be kept in the Keychain; none is needed so far.
- Without its permission, its app or the internet, a card says so in a sentence, with the button that helps.
- What it can't know it doesn't guess: no reading, no number.

**Settings › Widgets** lists every widget the same way, Music, Workspaces, the Timeline and the Visualizer too (2026-12-23): a symbol
that never changes and is lit while the widget is on, its name, a few words, and where it shows. They are in three groups by what they
are for: Desktop and music, Your day, and Your Mac (`WidgetEntry` in `BarModel`). A click on a name opens the widget's own page, with
everything else there is to choose. Before, ten small cards in two columns stood over four large ones with long notes, and
little told which were on.

**What a tile shows** is chosen on the widget's own page in Settings, and the menu bar says the same. The first is the one that
shows until you choose.

| Widget | The tile can show | Also on its page |
| --- | --- | --- |
| System | four columns, several side by side, CPU, graphics, memory, free disk, network, heat | degrees |
| Weather | temperature, feels like, high and low, chance of rain in the next 12 hours | the city, degrees |
| Developer and agents | 5-hour usage, weekly usage, icon only | Claude Code, parts of the card, GitHub |
| Calls | the next meeting, icon only | which apps count, unmuting after a call |
| Mail | unread, icon only | which accounts count, whose messages open it up |
| Reminders | due today, overdue, all open, icon only | which lists, where new ones go |
| Photos | the photo, icon only | the album, how often it turns |
| Tools | all tools, or one, which a click then opens | which tools, copying screenshots |
| Notes | icon only | begin a new note on opening |
| Windows | icon only | ⌥Tab, the gap, dragging to an edge |

**Several side by side** shows two to six of CPU, heat, graphics, memory, disk and network, each with its name, its figure and a
bar; CPU, heat, graphics and memory until you choose. The tile is then as wide as they need. Without room for that the row makes it a
square with the four columns, before any tile goes. No sensor is named as the graphics processor's on an M5, so the heat is the chip's.

**Degrees** are one choice for System, Weather and the battery: as macOS is set, °C or °F. With heat on the tile the sensors are read
every 15 s; without it, and with the card closed, never.

**The microphone** is muted for the whole Mac, by Calls or Tools, so what Meniscus muted it also unmutes: when neither widget is on
any more, when it quits, and on the old microphone when another takes over. A mute that was lifted elsewhere is no longer its own.
After a crash the mute stays, as a call may be going on: the widgets show it again, and without them it is lifted at the start.

**Room.** Without room, the row gives way in this order: the song becomes its cover, the desktops become dots, the tray loses tiles
from its right end, the last one never, and then the icons get smaller. A live tile keeps its place (2026-12-25; it used to come first,
so the others jumped aside).

**What needs you.** Agents and Reminders say what waits on the person (`Widget.waits`), each thing under a name it keeps. Such a tile has
a border, and a hidden dock comes up for it ([DOCK](DOCK.md), "Hiding"). News doesn't count: mail, rain, a hot Mac, a call.

**Checked on this Mac, 2026-12-22** (macOS 27.3). 47 heat sensors answer in 52 ms, 14 of them in the chip, at 41 to 45°; they are
undocumented, so without them the card shows Apple's four levels. The built-in microphone's mute can be set. macOS says which
processes use a microphone, with their bundle identifiers.

**On the real dock, 2026-12-22.** All ten tiles on two displays, each card opened and closed; no other app lost the front. With all on
and no card open the app used 1.9% of one core, against 1.4% for 0.7.0. Not tried live: anything that waits for a permission
(Reminders, Photos, Mail, Notes, a memo), a call, a city, moving windows, ⌥Tab, dragging, and answering Claude Code from the card.

**Try one without the bar.** `meniscus --check weather` starts nothing on the bar, asks for no permission and prints counts;
`meniscus --panels DIR --only weather` draws its pictures.

**Left out, and why.** Codex and Linear, as they couldn't be tried. The ChatGPT app shares nothing that was found. Wallpaper and GIF: macOS
changes wallpapers itself, and a GIF is one more thing that moves.
