// What the clock's panel says about events: which days have some, which come next, and when, in
// words. Pure; `CalendarReader` fetches them.

import Foundation

public struct AgendaEvent: Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var allDay: Bool
    /// Its calendar's colour.
    public var color: RGBA
    public var place: String?
    /// Its video call.
    public var link: MeetingLink?

    public init(id: String, title: String, start: Date, end: Date, allDay: Bool = false, color: RGBA, place: String? = nil, link: MeetingLink? = nil) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.allDay = allDay
        self.color = color
        self.place = place
        self.link = link
    }

    /// The place, unless it only says where the call is.
    public var whereabouts: String? { place.flatMap { $0.isEmpty || $0.contains("https://") ? nil : $0 } }
}

public struct Agenda: Sendable {
    public var calendar: Calendar
    public var locale: Locale

    public init(calendar: Calendar = .current, locale: Locale = .current) {
        self.calendar = calendar
        self.locale = locale
    }

    /// Six weeks around a month, so that the panel keeps its height from month to month.
    public func weeks(of month: Date) -> [Date] {
        guard let first = calendar.dateInterval(of: .month, for: month)?.start else { return [] }
        let lead = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        return (0 ..< 42).compactMap { calendar.date(byAdding: .day, value: $0 - lead, to: first) }
    }

    public func events(on day: Date, _ events: [AgendaEvent]) -> [AgendaEvent] {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        // One that ends as the day starts isn't on it; one without length is on the day it starts.
        return sorted(events.filter { $0.start < end && ($0.end > start || $0.start == start) })
    }

    /// Up to three calendars' colours for a day's marks, each once.
    public func marks(on day: Date, _ events: [AgendaEvent]) -> [RGBA] {
        self.events(on: day, events).reduce(into: []) { if $0.count < 3, !$0.contains($1.color) { $0.append($1.color) } }
    }

    /// What isn't over yet. Something with a time comes before a whole day that began earlier.
    public func upcoming(_ events: [AgendaEvent], now: Date, limit: Int) -> [AgendaEvent] {
        let left = events.filter { $0.end > now }
        let today = calendar.startOfDay(for: now)
        func rank(_ event: AgendaEvent) -> Date { max(calendar.startOfDay(for: event.start), today) }
        return Array(left.sorted {
            (rank($0), $0.allDay ? 1 : 0, $0.start, $0.title) < (rank($1), $1.allDay ? 1 : 0, $1.start, $1.title)
        }.prefix(limit))
    }

    /// The event the clock in the bar counts down to: the next one to start, from ten minutes before
    /// until two after. Whole days don't count.
    public func cue(_ events: [AgendaEvent], now: Date) -> (event: AgendaEvent, minutes: Int)? {
        events.filter { !$0.allDay }.map { (event: $0, minutes: Int(($0.start.timeIntervalSince(now) / 60).rounded(.up))) }
            .filter { (-1 ... 10).contains($0.minutes) && $0.event.end > now }
            .min { (abs($0.minutes), $0.event.start, $0.event.title) < (abs($1.minutes), $1.event.start, $1.event.title) }
            .map { ($0.event, max($0.minutes, 0)) }
    }

    private func sorted(_ events: [AgendaEvent]) -> [AgendaEvent] {
        events.sorted { ($0.allDay ? 0 : 1, $0.start, $0.title) < ($1.allDay ? 0 : 1, $1.start, $1.title) }
    }

    // MARK: In words

    public enum Distance: Equatable, Sendable {
        case now
        /// Minutes to go, within the hour.
        case soon(Int)
        case later
    }

    public func distance(_ event: AgendaEvent, now: Date) -> Distance {
        if event.allDay { return .later }
        if event.start <= now, event.end > now { return .now }
        let minutes = Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
        return (1 ... 60).contains(minutes) ? .soon(minutes) : .later
    }

    /// "Today", "Tomorrow", a weekday within the coming week, or a date.
    public func day(_ date: Date, now: Date) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        switch days {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case 2 ... 6: return date.formatted(style.weekday(.wide))
        default: return date.formatted(style.weekday(.abbreviated).day().month(.abbreviated))
        }
    }

    /// When it is: the day unless it is already said, then the time.
    public func when(_ event: AgendaEvent, now: Date, withDay: Bool = true) -> String {
        let time = event.allDay ? "All day" : event.end > event.start
            ? "\(clock(event.start)) – \(clock(event.end))" : clock(event.start)
        // One that began earlier is today's.
        return withDay ? "\(day(max(event.start, calendar.startOfDay(for: now)), now: now)) · \(time)" : time
    }

    private var style: Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }

    private func clock(_ date: Date) -> String { date.formatted(style.hour().minute()) }
}
