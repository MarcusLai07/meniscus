# Mail

**Does:** unread in the inboxes: a count on the tile, the newest in the card with account chips, Archive, Bin, Mark all read, one message as plain text with Reply in Mail and Mark unread. A new message opens the tile for 10 s: for nobody, chosen addresses or everyone.
**From:** the Mail app by AppleScript (`osascript`, one at a time, ended after 15 s), only while Mail is open. Every 60 s, 20 s with the card open.
**Needs:** Automation › Meniscus › Mail, asked by the card's button only.
**Limits:** archive and bin mailboxes are found by their usual English and server names; where none is, the button is hidden. A move waits 5 s (or until the card closes) so Undo is certain; turning the widget off or quitting drops it. Opening a message marks it read. Rows show 4; the rest are counted. The first look after starting is never "new".
