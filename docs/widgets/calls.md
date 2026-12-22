# Calls

The time in a call, mute, and what is next with Join.

- **A call** is a known call app or a browser using the microphone, after 3 s; it ends after 10 s without. More apps can be added in Settings. Voice memos, dictation and games don't count.
- **Its name** is the calendar meeting that is on (from 5 min early) with a link of the same service (any service for a browser), else the app, or "Call in Safari". It keeps that meeting while running over, and moves on only after a pause, or by Join.
- **Needs** nothing to see calls and mute; Calendar, as the clock, for names and what is next. Only events with a video link count as meetings.
- **Mute** is the Mac's own input switch, so the app still shows you unmuted. Some microphones have none. Muted here, it is turned on again when the call ends (can be turned off) or Calls stops.
- **Show app** brings the app forward, not a particular window or tab.
- **Can't tell apart:** FaceTime and phone calls on the Mac both record in macOS's own `avconferenced` or `TelephonyUtilities`, and so may other things that use them; not tried on a live call. Safari records as WebKit's process, as does any app's web page. A browser's voice search, or a voice message in Slack or WhatsApp over 3 s, looks like a call.
- **Left out:** the drawn microphone level. It would need the Microphone permission to hear you.
