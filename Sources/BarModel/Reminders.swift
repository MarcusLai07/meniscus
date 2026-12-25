// What the Reminders widget works out (docs/widgets/reminders.md): what a typed line means, what is due, in which order, and
// which one is due just now. Pure.

import Foundation

/// An incomplete reminder, as much of it as is shown.
public struct ReminderItem: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var due: Date?
    /// Due at a time, not only on a day.
    public var timed: Bool
    public var list: String
    public var color: RGBA

    public init(id: String, title: String, due: Date? = nil, timed: Bool = false, list: String = "", color: RGBA = RGBA(0x8E8E93)) {
        (self.id, self.title, self.due, self.timed, self.list, self.color) = (id, title, due, timed, list, color)
    }

    /// A time that has passed, or a day before today.
    public func isOverdue(at now: Date, _ calendar: Calendar) -> Bool {
        guard let due else { return false }
        return timed ? due < now : due < calendar.startOfDay(for: now)
    }

    /// Due today, or overdue.
    public func isForToday(at now: Date, _ calendar: Calendar) -> Bool {
        guard let due, let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return false }
        return due < tomorrow
    }
}

public enum ReminderRules {
    /// How long a tile says that one is due.
    public static let saysFor: TimeInterval = 5 * 60

    /// Overdue first, then by when; a day without a time comes after that day's times, and those without a day last.
    public static func sorted(_ items: [ReminderItem], at now: Date, _ calendar: Calendar) -> [ReminderItem] {
        func key(_ item: ReminderItem) -> (Int, Date, Int, String, String) {
            let day = item.due.map(calendar.startOfDay) ?? .distantFuture
            return (item.isOverdue(at: now, calendar) ? 0 : 1, day, item.timed ? 0 : 1, item.title.lowercased(), item.id)
        }
        return items.sorted {
            let one = key($0), other = key($1)
            if (one.0, one.1, one.2) != (other.0, other.1, other.2) { return (one.0, one.1, one.2) < (other.0, other.1, other.2) }
            if $0.timed, $0.due != $1.due { return ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
            return (one.3, one.4) < (other.3, other.4)
        }
    }

    /// The timed ones that came due within the last few minutes, the latest first.
    public static func justDue(_ items: [ReminderItem], at now: Date) -> [ReminderItem] {
        items.filter { item in item.timed && item.due.map { $0 <= now && now.timeIntervalSince($0) < saysFor } == true }
            .sorted { ($1.due ?? .distantPast, $0.id) < ($0.due ?? .distantPast, $1.id) }
    }

    /// When what is shown changes by itself: one comes due, stops being said, or the day ends.
    public static func nextChange(_ items: [ReminderItem], after now: Date, _ calendar: Calendar) -> Date {
        var next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86400)
        for item in items where item.timed {
            guard let due = item.due else { continue }
            for moment in [due, due.addingTimeInterval(saysFor)] where moment > now && moment < next { next = moment }
        }
        return next
    }

    /// The day in words, from where `now` is: "Today", "Tomorrow", "Yesterday", a weekday within a week, or "3 Jan".
    public static func day(_ date: Date, at now: Date, _ calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        switch days {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        default:
            let month = calendar.component(.month, from: date) - 1
            if 2 ..< 7 ~= days { return Self.weekdays[calendar.component(.weekday, from: date) - 1] }
            let year = calendar.component(.year, from: date)
            return "\(calendar.component(.day, from: date)) \(Self.months[min(max(month, 0), 11)])" + (year == calendar.component(.year, from: now) ? "" : " \(year)")
        }
    }

    static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
}

/// What a typed line means: "Buy milk tomorrow 9am". Only the end of it is read, and what isn't understood stays in the title.
public struct ReminderText: Equatable, Sendable {
    public var title: String
    public var due: Date?
    public var timed: Bool

    public init(title: String, due: Date? = nil, timed: Bool = false) { (self.title, self.due, self.timed) = (title, due, timed) }

    private enum Day: Equatable { case today, tomorrow, weekday(Int) }

    public static func parse(_ text: String, now: Date, calendar: Calendar) -> ReminderText {
        let whole = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var words = whole.split(separator: " ").map(String.init)
        var day: Day?, time: (hour: Int, minute: Int, sure: Bool)?
        // From the end, a day and a time in either order.
        while let last = words.last?.lowercased() {
            let before = words.count > 1 ? words[words.count - 2].lowercased() : ""
            if day == nil, let found = Self.day(last, after: before) {
                // "next friday" could be either of two: left as it is.
                if before == "next" { break }
                day = found
                words.removeLast()
                if words.last?.lowercased() == "on" { words.removeLast() }
            } else if time == nil, let found = Self.time(last) {
                // A bare number is a time only after "at" or a day: "Chapter 9" isn't.
                guard found.sure || before == "at" || Self.day(before, after: "") != nil else { break }
                time = found
                words.removeLast()
                if words.last?.lowercased() == "at" { words.removeLast() }
            } else {
                break
            }
        }
        // Nothing left to remind of.
        guard !words.isEmpty, day != nil || time != nil else { return ReminderText(title: whole) }

        let today = calendar.startOfDay(for: now)
        func moment(_ days: Int) -> Date? {
            guard let date = calendar.date(byAdding: .day, value: days, to: today) else { return nil }
            guard var time else { return date }
            // A bare hour from one to seven is in the afternoon, as people say it.
            if !time.sure, 1 ... 7 ~= time.hour, day == nil || day == .today { time.hour += 12 }
            return calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: date)
        }
        let due: Date?
        switch day {
        case .today: due = moment(0)
        case .tomorrow: due = moment(1)
        case let .weekday(weekday):
            let ahead = (weekday - calendar.component(.weekday, from: now) + 7) % 7
            // Said on that day, it is today's time if that is still to come, and else next week's.
            if ahead == 0, time != nil, let soon = moment(0), soon > now { due = soon } else { due = moment(ahead == 0 ? 7 : ahead) }
        case nil: if let soon = moment(0), soon > now { due = soon } else { due = moment(1) }
        }
        return ReminderText(title: words.joined(separator: " "), due: due, timed: due != nil && time != nil)
    }

    private static func day(_ word: String, after before: String) -> Day? {
        if word == "today" { return .today }
        if word == "tomorrow" { return .tomorrow }
        if let index = ReminderRules.weekdays.firstIndex(where: { $0.lowercased() == word }) { return .weekday(index + 1) }
        // Short ones only after "on": "sat" and "sun" are words too.
        let short = ["sun": 1, "mon": 2, "tue": 3, "tues": 3, "wed": 4, "thu": 5, "thur": 5, "thurs": 5, "fri": 6, "sat": 7]
        return before == "on" ? short[word].map(Day.weekday) : nil
    }

    /// "9", "9am", "9:30pm", "14:30". `sure`: it can't be an ordinary number.
    private static func time(_ word: String) -> (hour: Int, minute: Int, sure: Bool)? {
        guard let match = word.wholeMatch(of: #/([0-9]{1,2})(?:[:.]([0-9]{2}))?(am|pm)?/#), let hour = Int(match.1) else { return nil }
        let minute = match.2.flatMap { Int($0) } ?? 0, half = match.3.map(String.init)
        // "2.50" is more likely a price.
        if word.contains("."), half == nil { return nil }
        guard minute < 60 else { return nil }
        if let half {
            guard 1 ... 12 ~= hour else { return nil }
            return (hour % 12 + (half == "pm" ? 12 : 0), minute, true)
        }
        guard hour < 24 else { return nil }
        return (hour, minute, match.2 != nil)
    }
}
