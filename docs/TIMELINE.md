# Timeline: design

Status: written, and run on the real desktop on 2026-12-16 with made-up events (§4).

Chosen 2026-12-16 from three sketches: a ruler down an edge of the screen is the widget, and the pill with the next event
became part of the clock. New code and a new look; Menubar's Timeline was only a reference for what it does.

## 1. The ruler

- Today from top to bottom, between the menu bar and the Dock, on the desktop: above its icons, below every window.
- It covers 8 to 20 o'clock, and more when an event or now is earlier or later, but never another day.
- It is clear glass with the theme's colour over it, so the desktop shows through. How much colour is the opacity of the
  whole look (`opacity`, 0 to 1 in twentieths): a slider in Settings › Look, or a few steps in its right-click menu. At 1
  there is no glass either. The clearer it is, the stronger the shadow behind the hours and marks. macOS's Reduce
  transparency makes it solid whatever is set.
- A mark at every quarter of an hour, the hour's number beside the long ones, and a line for now, moved each minute. Hours
  that are over are dimmer.
- An event is a bar in its calendar's colour. Those at the same time share the width. One that is on glows, one that is over
  fades. Whole days are dots at the top.
- Near the pointer the marks grow and take the theme's colours. On an event, or within 10 pt of one, a card opens beside the
  ruler: title, time, how long until it starts, place, and **Join** for a video call. Time to get from the ruler to the card
  is 0.25 s.
- A click opens Calendar, at the event under the pointer if there is one. A right-click moves it to the other edge, makes it solid, hides it, or opens Settings.
- It shows the calendars chosen in Settings › Clock, and says so when it isn't allowed to read them.

In Liquid ([THEMES](THEMES.md)) the ruler is a tube: what is left of the day is liquid, its surface is the line for now, and the card
hangs on the tube by a neck (`Neck`).

Settings › Widgets has the edge (`timeline`: off, left, right; left by default) and, with more than one display, which
(`timelineDisplay`; else the main one).

## 2. The clock

- From ten minutes before an event until two minutes after it begins, the clock in the bar shows its calendar's colour and the
  minutes left in place of the date, with a small camera button when there is a call to join. The title is in the tooltip:
  the pill is as wide as the real items under it, so there is no room for one. Settings › Clock turns it off (`clockCue`).
- In the clock's panel an event with a call can be joined from an hour before until it is over. Picking today shows the
  whole day from now on, with what is over dimmed above a line for now. An event of more than a day says which day it
  ends, and a click on any event opens Calendar at it.

## 3. Calls

`MeetingLink` looks for a link in the event's address, place and notes, in that order. Only https links to a call at a
service it knows count (Zoom, Google Meet, Teams, Webex, FaceTime, Slack, Whereby, Jitsi), judged by the host itself, so a
download page or a look-alike address is never a Join button. Joining hands the link to the default browser or the service's
app; nothing is opened by itself.

Today's events are read when the app starts, when a calendar changes, at midnight and after sleep, and not at all while both
the ruler and the countdown are off.

## 4. On the real desktop

Run on 2026-12-16 on the laptop's display, with made-up events (`MENISCUS_EVENTS=sample`) and a moving pointer:

- The ruler stands at x 6, 58 pt wide, from under the menu bar to the bottom, with the line at the right time.
- The card opens on an event and stays away between them, lists both of two at the same time, stays while the pointer goes
  over to it, and closes when the pointer leaves.
- The clock's panel has its Join buttons, and picking today opens the list at now.
- **See-through**, at 0, 20, 40, 70 and 100 %: it reads on a dark wallpaper at all of them, and on a pale test window put
  behind it from 20 % up; with no colour at all the hours are faint there.
- **Stage Manager's strip** of recent apps is at the left edge too and covers part of the ruler, as any window would. The
  right edge is clear of it.
- **Cost:** 0.8% of one core at rest for the whole app.

A link to an event that doesn't exist opens Calendar without a complaint (2026-12-17).

Looked at only in pictures: the right edge and the countdown on the bar. Not tried: the person's own events, which need
Meniscus opened as an app of its own, joining a call, and a second display.
