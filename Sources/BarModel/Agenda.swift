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
    /// Opens Calendar at it.
    public var page: URL?

    public init(id: String, title: String, start: Date, end: Date, allDay: Bool = false, color: RGBA, place: String? = nil, link: MeetingLink? = nil,
                page: URL? = nil) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.allDay = allDay
        self.color = color
        self.place = place
        self.link = link
        self.page = page
    }

    /// What Calendar's own kind of link says. One that repeats has the same identifier every time, so its start
    /// goes with it: in UTC, and a whole day's as it is where the person is.
    public static func page(of identifier: String, start: Date, repeats: Bool, allDay: Bool = false, in zone: TimeZone = .current) -> URL? {
        guard let name = identifier.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_.:"))) else { return nil }
        let moment = allDay ? start.addingTimeInterval(Double(zone.secondsFromGMT(for: start))) : start
        let day = repeats ? moment.formatted(Date.ISO8601FormatStyle(dateSeparator: .omitted, timeSeparator: .omitted)) + "/" : ""
        return URL(string: "ical://ekevent/\(day)\(name)?method=show&options=more")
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

    /// How much of it is over, 0 to 1. A whole-day event never is.
    public func gone(_ event: AgendaEvent, now: Date) -> Double {
        if event.allDay { return 0 }
        if event.end <= now { return 1 }
        return max(now.timeIntervalSince(event.start) / event.end.timeIntervalSince(event.start), 0)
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

    /// Whether the day is said: not where the list is of one day, nor where today goes without saying.
    public enum SaysDay: Sendable { case always, unlessToday, never }

    /// When it is: the day unless it is already said, then the time. Longer than a day, it says which day it ends.
    public func when(_ event: AgendaEvent, now: Date, day says: SaysDay = .always) -> String {
        let today = calendar.startOfDay(for: now), long = event.end.timeIntervalSince(event.start) > 86400
        let time: String
        if event.allDay {
            // It ends at midnight, or a second before.
            let last = event.end.addingTimeInterval(-1)
            time = long && calendar.startOfDay(for: last) != today ? "All day until \(brief(last, now: now))" : "All day"
        } else if event.start < today, event.end > now {
            time = "until \(calendar.isDate(event.end, inSameDayAs: now) ? "" : brief(event.end, now: now) + " ")\(clock(event.end))"
        } else if long {
            time = "\(clock(event.start)) – \(brief(event.end, now: now)) \(clock(event.end))"
        } else {
            time = event.end > event.start ? "\(clock(event.start)) – \(clock(event.end))" : clock(event.start)
        }
        // One that began earlier is today's.
        let first = max(event.start, today), silent = says == .never || (says == .unlessToday && calendar.isDate(first, inSameDayAs: now))
        return silent ? time : "\(day(first, now: now)) · \(time)"
    }

    /// A day inside a sentence, as short as it can be.
    private func brief(_ date: Date, now: Date) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        switch days {
        case 0: return "today"
        case 1: return "tomorrow"
        case 2 ... 6: return date.formatted(style.weekday(.abbreviated))
        default: return date.formatted(style.day().month(.abbreviated))
        }
    }

    private var style: Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }

    private func clock(_ date: Date) -> String { date.formatted(style.hour().minute()) }
}
