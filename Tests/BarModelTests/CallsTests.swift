import Foundation
import Testing
@testable import BarModel

@Suite struct CallsTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    private let zoom = CallApps.app("us.zoom.xos")!, browser = CallApps.app("com.google.Chrome.helper")!, slack = CallApps.app("com.tinyspeck.slackmacgap.helper")!

    private func meeting(_ id: String, _ from: Double, _ to: Double, _ link: String = "https://zoom.us/j/0") -> AgendaEvent {
        AgendaEvent(id: id, title: id, start: at(from), end: at(to), color: RGBA(0), link: MeetingLink.find(in: [link]))
    }

    @Test func callAppsAndTheirHelpers() {
        #expect(browser.id == "com.google.Chrome" && browser.isBrowser)
        #expect(CallApps.app("com.apple.WebKit.GPU")?.name == "Safari")
        #expect(CallApps.app("com.apple.avconferenced")?.name == "FaceTime")
        #expect(CallApps.app("com.microsoft.teams2.modulehost")?.id == "com.microsoft.teams2")
        #expect(CallApps.app("com.apple.CoreSpeech") == nil)
        #expect(CallApps.app("com.apple.VoiceMemos") == nil)
        #expect(CallApps.app("us.zoomer") == nil)
        #expect(CallApps.app("example.talk.helper", extra: ["example.talk": "Talk"])?.name == "Talk")
        let among = CallApps.among(["com.google.Chrome.helper", "com.google.Chrome.helper.renderer", "us.zoom.xos", "com.apple.replayd"])
        #expect(among == [zoom, browser])
    }

    @Test func aCallNeedsThreeSecondsAndEndsAfterTen() {
        var watch = CallWatch()
        watch.update([zoom], at: at(0))
        #expect(watch.call == nil && watch.due == at(3))
        watch.update([zoom], at: at(3))
        #expect(watch.call?.app == zoom && watch.call?.since == at(0) && watch.due == nil)
        watch.update([], at: at(60))
        #expect(watch.call != nil && watch.due == at(70))
        watch.update([], at: at(70))
        #expect(watch.call == nil && watch.due == nil)
    }

    @Test func flappingNeitherStartsNorEnds() {
        var watch = CallWatch()
        for second in stride(from: 0.0, to: 12, by: 2) {
            watch.update([zoom], at: at(second))
            watch.update([], at: at(second + 1))
        }
        #expect(watch.call == nil)
        watch.update([zoom], at: at(20))
        watch.update([zoom], at: at(23))
        for second in stride(from: 30.0, to: 90, by: 12) {
            watch.update([], at: at(second))
            watch.update([zoom], at: at(second + 9))
        }
        #expect(watch.call?.since == at(20) && watch.call?.resumed == at(87))
    }

    @Test func aLateLookFindsTheCallOverAndStartsAnew() {
        var watch = CallWatch()
        watch.update([zoom], at: at(0))
        watch.update([zoom], at: at(3))
        watch.update([], at: at(5))
        watch.update([zoom], at: at(100))
        #expect(watch.call == nil && watch.due == at(103))
    }

    @Test func theFirstOfTwoAppsStaysUntilItEnds() {
        var watch = CallWatch()
        watch.update([browser], at: at(0))
        watch.update([browser], at: at(3))
        watch.update([zoom, browser], at: at(10))
        watch.update([zoom, browser], at: at(20))
        #expect(watch.call?.app == browser)
        watch.update([zoom], at: at(30))
        watch.update([zoom], at: at(40))
        #expect(watch.call?.app == zoom && watch.call?.since == at(10))
    }

    @Test func ofTwoAtOnceADedicatedAppGoesBeforeABrowser() {
        var watch = CallWatch()
        watch.update([browser], at: at(0))
        watch.update([zoom, browser], at: at(1))
        watch.update([zoom, browser], at: at(4))
        #expect(watch.call?.app == zoom)
    }

    @Test func aLongSleepEndsACallAndAShortOneDoesNot() {
        var watch = CallWatch()
        watch.update([zoom], at: at(0))
        watch.update([zoom], at: at(3))
        watch.sleep(at: at(10))
        watch.wake(at: at(14))
        #expect(watch.call != nil)
        watch.sleep(at: at(20))
        watch.wake(at: at(4000))
        #expect(watch.call == nil)
        watch.update([zoom], at: at(4000))
        #expect(watch.call == nil)
        watch.update([zoom], at: at(4003))
        #expect(watch.call?.since == at(4000))
    }

    @Test func theMeetingThatIsOnAndOfTheSameService() {
        let events = [meeting("meet", 0, 1800, "https://meet.google.com/abc"), meeting("zoom", 0, 1800)]
        #expect(CallMeetings.pick(for: zoom, events: events, now: at(60))?.id == "zoom")
        #expect(CallMeetings.pick(for: slack, events: events, now: at(60)) == nil)
        #expect(CallMeetings.pick(for: browser, events: [events[0]], now: at(60))?.id == "meet")
        #expect(CallMeetings.pick(for: zoom, events: events, now: at(-400)) == nil)
        #expect(CallMeetings.pick(for: zoom, events: events, now: at(1800)) == nil)
    }

    @Test func nearItsEndTheNextOneGoesFirst() {
        let events = [meeting("one", 0, 1200), meeting("two", 1320, 2400)]
        #expect(CallMeetings.pick(for: zoom, events: events, now: at(600))?.id == "one")
        #expect(CallMeetings.pick(for: zoom, events: events, now: at(1100))?.id == "two")
    }

    @Test func aCallPassesFromOneMeetingToTheNextOnlyAfterAPause() {
        let events = [meeting("one", 0, 1200), meeting("two", 1320, 2400)]
        let over = CallMeetings.follow("one", app: zoom, since: at(0), resumed: nil, events: events, now: at(1450))
        #expect(over.event?.id == "one" && over.restart == nil)
        let early = CallMeetings.follow("one", app: zoom, since: at(0), resumed: at(600), events: events, now: at(1450))
        #expect(early.event?.id == "one")
        let next = CallMeetings.follow("one", app: zoom, since: at(0), resumed: at(1330), events: events, now: at(1450))
        #expect(next.event?.id == "two" && next.restart == at(1330))
    }

    @Test func aMeetingOverBeforeTheCallBeganIsNotKept() {
        let events = [meeting("one", 0, 1200)]
        #expect(CallMeetings.follow("one", app: zoom, since: at(5000), resumed: nil, events: events, now: at(5003)).event == nil)
        #expect(CallMeetings.follow("one", app: slack, since: at(0), resumed: nil, events: events, now: at(3)).event == nil)
    }

    @Test func words() {
        #expect(CallWords.timer(761) == "12:41")
        #expect(CallWords.timer(3723) == "1:02:03")
        #expect(CallWords.timer(-4) == "0:00")
        #expect(CallWords.length(5400) == "1 h 30 min")
        #expect(CallWords.scheduled(start: at(0), end: at(1200), now: at(761)) == "of 20 min")
        #expect(CallWords.scheduled(start: at(0), end: at(1200), now: at(1466)) == "4 min over")
        #expect(CallWords.gone(start: at(0), end: at(1200), now: at(600)) == 0.5)
        #expect(CallWords.gone(start: at(0), end: at(0), now: at(1)) == 1)
        #expect(CallWords.short("Google Meet") == "Meet")
        let zone = TimeZone(identifier: "UTC")!, locale = Locale(identifier: "en_GB"), eight = Date(timeIntervalSince1970: 8 * 3600)
        func row(_ now: Double) -> String { CallWords.row(start: eight, end: eight.addingTimeInterval(2700), now: eight.addingTimeInterval(now), locale: locale, zone: zone) }
        #expect(row(-540) == "08:00, in 9 min")
        #expect(row(-7200) == "08:00 to 08:45")
        #expect(row(30) == "08:00, starting now")
        #expect(row(125) == "08:00, started 2 min ago")
    }

    @Test func theNextMeetingAndJoin() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = calendar.startOfDay(for: start).addingTimeInterval(10 * 3600)
        func event(_ from: Double) -> AgendaEvent {
            AgendaEvent(id: "\(from)", title: "", start: now.addingTimeInterval(from), end: now.addingTimeInterval(from + 1800), color: RGBA(0),
                        link: MeetingLink.find(in: ["https://zoom.us/j/0"]))
        }
        func next(_ events: [AgendaEvent]) -> CallWords.Next { CallWords.next(events, now: now, calendar: calendar) }
        #expect(next([event(710)]) == .minutes(12))
        #expect(next([event(7200)]) == .at(now.addingTimeInterval(7200)))
        #expect(next([event(-120)]) == .now(now.addingTimeInterval(-120)))
        #expect(next([event(-900), event(86400)]) == .none)
        #expect(CallWords.coming([event(-7200), event(-900), event(3600), event(86400)], now: now, calendar: calendar).count == 2)
        #expect(!CallWords.canJoin(start: now.addingTimeInterval(601), end: now.addingTimeInterval(900), now: now))
        #expect(CallWords.canJoin(start: now.addingTimeInterval(600), end: now.addingTimeInterval(900), now: now))
    }

    @Test func onlyTimedEventsWithALinkAreMeetings() {
        var whole = meeting("day", 0, 86400), bare = meeting("bare", 0, 600)
        (whole.allDay, bare.link) = (true, nil)
        #expect(CallMeetings.meetings([whole, bare, meeting("b", 60, 90), meeting("a", 0, 90)]).map(\.id) == ["a", "b"])
    }
}
