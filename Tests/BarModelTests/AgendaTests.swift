import BarModel
import Foundation
import Testing

@Suite struct AgendaTests {
    let agenda: Agenda = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 1
        return Agenda(calendar: calendar, locale: Locale(identifier: "en_GB"))
    }()
    let red = RGBA(0xFF0000), blue = RGBA(0x0000FF)

    /// A time in December 2026; the 16th is a Wednesday.
    func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        agenda.calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func event(_ title: String, _ start: Date, _ end: Date, allDay: Bool = false, _ color: RGBA? = nil) -> AgendaEvent {
        AgendaEvent(id: title, title: title, start: start, end: end, allDay: allDay, color: color ?? red)
    }

    @Test func anEventIsOverBitByBit() {
        let review = event("Review", at(16, 10), at(16, 11))
        #expect(agenda.gone(review, now: at(16, 9)) == 0)
        #expect(agenda.gone(review, now: at(16, 10, 15)) == 0.25)
        #expect(agenda.gone(review, now: at(16, 11)) == 1 && agenda.gone(review, now: at(17)) == 1)
        // One without length is over once it has begun; a whole day never fills up.
        #expect(agenda.gone(event("Call", at(16, 10), at(16, 10)), now: at(16, 10)) == 1)
        #expect(agenda.gone(event("Holiday", at(16), at(17), allDay: true), now: at(16, 12)) == 0)
    }

    @Test func aMonthIsAlwaysSixWeeks() {
        for month in [at(16), at(60), at(80)] { #expect(agenda.weeks(of: month).count == 42) }
        // December 2026 starts on a Tuesday, so Sunday and Monday are November's.
        #expect(agenda.weeks(of: at(16))[2] == at(1))
        #expect(agenda.weeks(of: at(16)).first == at(-1))
    }

    @Test func findsADaysEvents() {
        let events = [event("late", at(16, 23), at(17, 1)), event("noon", at(16, 12), at(16, 13)), event("day", at(16), at(16, 23, 59), allDay: true),
                      event("before", at(15, 22), at(16)), event("instant", at(16), at(16))]
        #expect(agenda.events(on: at(16, 9), events).map(\.title) == ["day", "instant", "noon", "late"])
        #expect(agenda.events(on: at(17), events).map(\.title) == ["late"])
        #expect(agenda.events(on: at(15), events).map(\.title) == ["before"])
    }

    @Test func marksEachColourOnce() {
        let events = [event("a", at(16, 1), at(16, 2)), event("b", at(16, 3), at(16, 4)), event("c", at(16, 5), at(16, 6), blue)]
        #expect(agenda.marks(on: at(16), events) == [red, blue])
        #expect(agenda.marks(on: at(17), events).isEmpty)
    }

    @Test func whatComesNextComesFirst() {
        let events = [event("tomorrow", at(17, 9), at(17, 10)), event("over", at(16, 8), at(16, 9)), event("trip", at(14), at(18), allDay: true),
                      event("running", at(16, 9), at(16, 11)), event("soon", at(16, 10, 30), at(16, 11))]
        #expect(agenda.upcoming(events, now: at(16, 10), limit: 9).map(\.title) == ["running", "soon", "trip", "tomorrow"])
        #expect(agenda.upcoming(events, now: at(16, 10), limit: 2).map(\.title) == ["running", "soon"])
    }

    @Test func saysHowFarItIs() {
        let call = event("call", at(16, 10), at(16, 11))
        #expect(agenda.distance(call, now: at(16, 9, 35)) == .soon(25))
        #expect(agenda.distance(call, now: at(16, 10)) == .now)
        #expect(agenda.distance(call, now: at(16, 8, 59)) == .later)
        #expect(agenda.distance(event("day", at(16), at(17), allDay: true), now: at(16, 9)) == .later)
    }

    @Test func theClockCountsDown() {
        let events = [event("call", at(16, 10), at(16, 11)), event("next", at(16, 10, 8), at(16, 11)), event("day", at(16), at(17), allDay: true)]
        #expect(agenda.cue(events, now: at(16, 9, 49)) == nil)
        #expect(agenda.cue(events, now: at(16, 9, 50))?.minutes == 10)
        #expect(agenda.cue(events, now: at(16, 10))?.minutes == 0)
        // Begun a minute ago, and then the one after it.
        #expect(agenda.cue(events, now: at(16, 10, 1))?.event.title == "call")
        #expect(agenda.cue(events, now: at(16, 10, 1))?.minutes == 0)
        #expect(agenda.cue(events, now: at(16, 10, 2))?.event.title == "next")
        #expect(agenda.cue(events, now: at(16, 10, 20)) == nil)
    }

    @Test func thePlaceIsNoLink() {
        var call = event("call", at(16, 10), at(16, 11))
        call.place = "https://zoom.us/j/1"
        #expect(call.whereabouts == nil)
        call.place = "Corner café"
        #expect(call.whereabouts == "Corner café")
    }

    @Test func saysWhen() {
        #expect(agenda.when(event("a", at(16, 10), at(16, 11)), now: at(16, 8)) == "Today · 10:00 – 11:00")
        #expect(agenda.when(event("a", at(17, 10), at(17, 10)), now: at(16, 8)) == "Tomorrow · 10:00")
        #expect(agenda.when(event("a", at(18), at(19), allDay: true), now: at(16, 8)) == "Friday · All day")
        #expect(agenda.day(at(28), now: at(16)).contains("28"))
        #expect(agenda.day(at(14), now: at(16)).contains("14"))
        // One that began earlier is today's.
        #expect(agenda.when(event("a", at(14), at(18), allDay: true), now: at(16, 8)) == "Today · All day until tomorrow")
        #expect(agenda.when(event("a", at(17, 10), at(17, 11)), now: at(16, 8), day: .never) == "10:00 – 11:00")
        // Where today goes without saying, the other days are still named.
        #expect(agenda.when(event("a", at(17, 10), at(17, 11)), now: at(17, 8), day: .unlessToday) == "10:00 – 11:00")
        #expect(agenda.when(event("a", at(17, 10), at(17, 11)), now: at(16, 8), day: .unlessToday) == "Tomorrow · 10:00 – 11:00")
        // Into the night is still that evening's.
        #expect(agenda.when(event("a", at(16, 22), at(17, 2)), now: at(16, 8)) == "Today · 22:00 – 02:00")
        // The next morning, only its end is still to come.
        #expect(agenda.when(event("a", at(16, 18), at(17, 16)), now: at(17, 8)) == "Today · until 16:00")
    }

    @Test("Over several days, the day it ends is named")
    func severalDays() {
        let trip = event("a", at(17, 10), at(19, 16))
        #expect(agenda.when(trip, now: at(16, 8)) == "Tomorrow · 10:00 – Sat 16:00")
        #expect(agenda.when(trip, now: at(17, 12)) == "Today · 10:00 – Sat 16:00")
        #expect(agenda.when(trip, now: at(18, 8)) == "Today · until tomorrow 16:00")
        #expect(agenda.when(trip, now: at(19, 8)) == "Today · until 16:00")
        #expect(agenda.when(trip, now: at(19, 18), day: .never) == "10:00 – today 16:00")
        #expect(agenda.when(trip, now: at(21, 18), day: .never) == "10:00 – 19 Dec 16:00")
        let leave = event("a", at(17), at(20), allDay: true)
        #expect(agenda.when(leave, now: at(16, 8)) == "Tomorrow · All day until Sat")
        #expect(agenda.when(leave, now: at(18, 8)) == "Today · All day until tomorrow")
        #expect(agenda.when(leave, now: at(19, 8)) == "Today · All day")
    }

    @Test("Calendar is told which event, and of one that repeats which day")
    func linksToCalendar() {
        #expect(AgendaEvent.page(of: "AB-12", start: at(17, 10, 30), repeats: false)?.absoluteString == "ical://ekevent/AB-12?method=show&options=more")
        #expect(AgendaEvent.page(of: "AB-12", start: at(17, 10, 30), repeats: true)?.absoluteString == "ical://ekevent/20261217T103000Z/AB-12?method=show&options=more")
        // A whole day is told by its date where the person is: in UTC this one would begin the day before.
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!, midnight = at(16, 15)
        #expect(AgendaEvent.page(of: "AB-12", start: midnight, repeats: true, allDay: true, in: tokyo)?.absoluteString == "ical://ekevent/20261217T000000Z/AB-12?method=show&options=more")
        // Nothing in an identifier can end the path early.
        #expect(AgendaEvent.page(of: "a/b?c#d e", start: at(17), repeats: false)?.absoluteString == "ical://ekevent/a%2Fb%3Fc%23d%20e?method=show&options=more")
    }
}
