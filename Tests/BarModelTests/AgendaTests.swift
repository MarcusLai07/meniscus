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
        #expect(agenda.when(event("a", at(14), at(18), allDay: true), now: at(16, 8)) == "Today · All day")
        #expect(agenda.when(event("a", at(17, 10), at(17, 11)), now: at(16, 8), withDay: false) == "10:00 – 11:00")
    }
}
