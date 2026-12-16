import BarModel
import Foundation
import Testing

@Suite struct DayRulerTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func event(_ title: String, _ start: Date, _ end: Date, allDay: Bool = false) -> AgendaEvent {
        AgendaEvent(id: title, title: title, start: start, end: end, allDay: allDay, color: RGBA(0xFF0000))
    }

    func ruler(_ events: [AgendaEvent] = [], now: Date, height: CGFloat = 720) -> DayRuler {
        DayRuler(events, now: now, height: height, calendar: calendar)
    }

    @Test func coversTheDaysHours() {
        let plain = ruler(now: at(16, 12))
        #expect(plain.start == at(16, 8) && plain.end == at(16, 20))
        #expect(plain.hour == 60)
        #expect(plain.y(at(16, 9, 30)) == 90)
        #expect(plain.y(at(16, 7)) == 0 && plain.y(at(16, 22)) == 720)
        #expect(plain.marks().count == 13 && plain.marks(quarters: true).count == 49)
    }

    @Test func growsForEarlyAndLateOnes() {
        let events = [event("run", at(16, 6, 30), at(16, 7)), event("film", at(16, 21), at(16, 22, 30)), event("trip", at(15), at(18), allDay: true)]
        let long = ruler(events, now: at(16, 12))
        #expect(long.start == at(16, 6) && long.end == at(16, 23))
        // One that ends on the hour needs no more than that.
        #expect(ruler([event("film", at(16, 21), at(16, 22))], now: at(16, 12)).end == at(16, 22))
        // Now is always on it.
        #expect(ruler(now: at(16, 5, 10)).start == at(16, 5))
        #expect(ruler(now: at(16, 23, 10)).end == at(17))
        // And it never leaves the day.
        let night = ruler([event("night", at(15, 22), at(17, 3))], now: at(16, 12))
        #expect(night.start == at(16) && night.end == at(17))
        // Yesterday's and tomorrow's don't count.
        #expect(ruler([event("a", at(15, 1), at(15, 2)), event("b", at(17, 23), at(18))], now: at(16, 12)).start == at(16, 8))
    }

    @Test func aDayWithAChangeOfTheClockKeepsItsHours() {
        // The clocks go back on 25 October 2026 at 2:00.
        let day = calendar.date(from: DateComponents(year: 2026, month: 10, day: 25, hour: 12))!, early = calendar.startOfDay(for: day)
        let long = ruler([event("night", early, day)], now: day)
        #expect(long.end.timeIntervalSince(long.start) == 21 * 3600)
        #expect(long.marks().count == 22)
        #expect(long.marks().last == long.end)
    }

    @Test func overlappingOnesShareTheWidth() {
        let events = [event("a", at(16, 9), at(16, 11)), event("b", at(16, 10), at(16, 12)), event("c", at(16, 11), at(16, 13)),
                      event("alone", at(16, 14), at(16, 15)), event("day", at(16), at(17), allDay: true)]
        let blocks = ruler(now: at(16, 12)).blocks(events)
        #expect(blocks.map(\.event.title) == ["a", "b", "c", "alone"])
        #expect(blocks.map(\.lane) == [0, 1, 0, 0])
        #expect(blocks.map(\.lanes) == [2, 2, 2, 1])
        #expect(blocks[0].top == 60 && blocks[0].bottom == 180)
    }

    @Test func shortOnesCanStillBeSeen() {
        let blocks = ruler(now: at(16, 12)).blocks([event("call", at(16, 9), at(16, 9, 5)), event("mark", at(16, 20), at(16, 20))])
        #expect(blocks.map { $0.bottom - $0.top } == [DayRuler.least, DayRuler.least])
        #expect(blocks[1].bottom <= 720)
    }

    @Test func findsWhatThePointerIsOn() {
        let blocks = ruler(now: at(16, 12)).blocks([event("a", at(16, 9), at(16, 11)), event("b", at(16, 10), at(16, 12)), event("c", at(16, 15), at(16, 16))])
        func titles(_ y: CGFloat) -> [String] { DayRuler.hit(blocks, at: y).map(\.event.title) }
        #expect(titles(150) == ["a", "b"])
        #expect(titles(80) == ["a"])
        #expect(titles(52) == ["a"])
        #expect(titles(300).isEmpty)
        #expect(titles(415) == ["c"])
        #expect(DayRuler.hit([], at: 10).isEmpty)
    }

    @Test func marksSwellNearThePointer() {
        #expect(DayRuler.swell(0) == 1)
        #expect(abs(DayRuler.swell(24) - 0.5) < 0.001 && DayRuler.swell(-24) == DayRuler.swell(24))
        #expect(DayRuler.swell(48) == 0 && DayRuler.swell(300) == 0)
    }
}

@Suite struct MeetingLinkTests {
    func service(_ texts: String?...) -> String? { MeetingLink.find(in: texts)?.service }

    @Test func findsACall() {
        #expect(service("https://zoom.us/j/123?pwd=abc") == "Zoom")
        #expect(service(nil, "Room 4", "Join: https://us02web.zoom.us/j/123.") == "Zoom")
        #expect(service("<https://meet.google.com/abc-defg-hij>") == "Google Meet")
        #expect(service("https://teams.microsoft.com/l/meetup-join/19%3ameeting") == "Teams")
        #expect(service("https://acme.webex.com/meet/sam") == "Webex")
        #expect(service("https://facetime.apple.com/join#v=1&p=abc") == "FaceTime")
        #expect(MeetingLink.find(in: ["(https://us02web.zoom.us/j/123?a=1&amp;b=2), bring notes"])?.url.absoluteString == "https://us02web.zoom.us/j/123?a=1&b=2")
        // The first text counts first.
        #expect(service("https://whereby.com/room", "https://zoom.us/j/1") == "Whereby")
        #expect(service("see https://example.com/a and https://zoom.us/j/1") == "Zoom")
    }

    @Test func leavesOtherLinksAlone() {
        #expect(service("https://example.com/j/123", "https://zoom.us/download", "https://zoom.us", nil, "") == nil)
        #expect(service("https://zoom.us.example.com/j/1") == nil)
        #expect(service("https://notzoom.us/j/1") == nil)
        #expect(service("https://zoom.us@example.com/j/1") == nil)
        #expect(service("https://zoom.us:x@example.com/j/1") == nil)
        #expect(service("http://zoom.us/j/1", "file:///j/1") == nil)
    }
}
