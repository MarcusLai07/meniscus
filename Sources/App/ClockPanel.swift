// The panel under the time: an analog and a digital clock, the month, and what comes next.

import AppKit
import BarModel
import Engine
import SwiftUI

/// What the panel shows and how: the events, read while it is open, whose calendars, and the clock.
/// Today's events are kept as well, for the Timeline and the countdown on the bar.
final class ClockModel: ObservableObject {
    @Published private(set) var access: CalendarReader.Access
    @Published private(set) var events: [AgendaEvent]
    /// From this morning until tomorrow night: what is on just after midnight is counted down to as well.
    @Published private(set) var today: [AgendaEvent] = []
    @Published private(set) var calendars: [CalendarChoice] = []
    /// Calendars left out, by identifier: a new one shows until it is turned off.
    @Published private(set) var off: Set<String>
    /// The clock on the bar counts down to the next event.
    @Published var countsDown: Bool {
        didSet {
            guard countsDown != oldValue else { return }
            defaults?.set(countsDown, forKey: "clockCue")
            followsToday(countsDown, for: "clock")
        }
    }
    @Published var face: ClockFace { didSet { if face != oldValue { defaults?.set(face.rawValue, forKey: "clockFace") } } }
    private let reader: CalendarReader?
    private let defaults: UserDefaults?
    private var range: DateInterval?
    /// Who wants to know about today.
    private var followers: Set<String> = []
    private var observers: [NSObjectProtocol] = []
    /// Made-up events instead of the person's, to try things: MENISCUS_EVENTS=sample.
    private let trial = ProcessInfo.processInfo.environment["MENISCUS_EVENTS"] == "sample"

    init(defaults: UserDefaults) {
        let reader = CalendarReader()
        self.reader = reader
        self.defaults = defaults
        access = reader.access
        events = []
        off = Set(defaults.stringArray(forKey: "calendarsOff") ?? [])
        face = defaults.string(forKey: "clockFace").flatMap(ClockFace.init) ?? .neon
        countsDown = defaults.object(forKey: "clockCue") as? Bool ?? true
        if trial { (access, events) = (.allowed, AgendaEvent.samples(Date())) }
        reader.onChange = { [weak self] in self?.reload() }
        followsToday(countsDown, for: "clock")
    }

    /// Made-up events, for pictures of the panel.
    init(access: CalendarReader.Access, sample: [AgendaEvent], calendars: [CalendarChoice] = [], off: Set<String> = [], face: ClockFace = .neon) {
        (reader, defaults) = (nil, nil)
        self.access = access
        self.calendars = calendars
        self.off = off
        self.face = face
        countsDown = true
        events = sample
        today = sample
    }

    func followsToday(_ on: Bool, for who: String) {
        if on { followers.insert(who) } else { followers.remove(who) }
        guard !followers.isEmpty else {
            observers.forEach { NotificationCenter.default.removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) }
            observers = []
            return today = []
        }
        guard observers.isEmpty else { return }
        let read: (Notification) -> Void = { [weak self] _ in self?.readToday() }
        observers = [NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main, using: read),
                     NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: read)]
        readToday()
    }

    private func readToday() {
        guard let reader, !followers.isEmpty else { return }
        if trial { return today = events }
        guard reader.access == .allowed else { return today = [] }
        let start = Calendar.current.startOfDay(for: Date())
        reader.events(from: start, to: start.addingTimeInterval(2 * 86400), without: off) { [weak self] events in self?.put(events, in: \.today) }
    }

    /// Only what differs: every view that looks on is drawn again otherwise.
    private func put<Value: Equatable>(_ value: Value, in path: ReferenceWritableKeyPath<ClockModel, Value>) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    /// The weeks the month shows, and the month after today for what comes next.
    func show(_ month: Date) {
        guard reader != nil else { return }
        let agenda = Agenda(), days = agenda.weeks(of: month), now = Date()
        guard let first = days.first, let last = days.last else { return }
        range = DateInterval(start: min(first, now), end: max(last, now).addingTimeInterval(32 * 86400))
        reload()
    }

    /// The panel closed: only today's events are followed from here on.
    func rest() { range = nil }

    func reload() {
        guard let reader, !trial else { return }
        put(reader.access, in: \.access)
        put(reader.calendars, in: \.calendars)
        readToday()
        guard let range else { return }
        reader.events(from: range.start, to: range.end, without: off) { [weak self] events in
            if self?.range == range { self?.put(events, in: \.events) }
        }
    }

    func set(_ ids: [String], on: Bool) {
        off = on ? off.subtracting(ids) : off.union(ids)
        defaults?.set(off.sorted(), forKey: "calendarsOff")
        reload()
    }

    /// Whether macOS asked or not, what it said is read again.
    func ask() { reader?.ask { [weak self] in self?.reload() } }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { NSWorkspace.shared.open(url) }
    }
}

/// Why there are no events to show, in words.
extension CalendarReader.Access {
    var note: (symbol: String, text: String)? {
        switch self {
        case .allowed: nil
        case .unasked: ("calendar.badge.plus", "See your events here. macOS asks you first, and they stay on this Mac.")
        case .refused: ("calendar.badge.exclamationmark", "Meniscus isn’t allowed to read your calendars.")
        case .borrowed: ("calendar", "Events need Meniscus opened as an app of its own, not from a terminal.")
        }
    }
}

struct ClockPanel: View {
    var theme: Theme
    @ObservedObject var model: ClockModel
    /// At an event, if one was clicked.
    var openCalendar: (AgendaEvent?) -> Void
    var join: (MeetingLink) -> Void = { _ in }
    /// The month that shows is the one of this moment, also past midnight on its last day, until it is turned.
    @State private var opened = Date()
    @State private var turned: Date?
    /// The day whose events are listed; none for what comes next.
    @State var picked: Date?

    @Environment(\.moment) private var moment
    private let agenda = Agenda()

    private var now: Date { moment ?? Date() }
    private var month: Date { turned ?? moment ?? opened }

    var body: some View {
        PanelChrome(theme: theme) {
            VStack(spacing: theme.panel.gap) {
                clock
                    .contentShape(Rectangle())
                    .onTapGesture { model.face = model.face.next }
                    .help("Click for another clock")
                VStack(spacing: theme.panel.month) {
                    header
                    grid
                }
                TimelineView(.everyMinute) { context in list(now: moment ?? context.date) }
                PanelButton(title: "Open Calendar", theme: theme) { openCalendar(nil) }
            }
        }
        .onAppear { model.show(month) }
        .animation(Motion.spring, value: picked)
        .animation(Motion.spring, value: model.events)
    }

    @ViewBuilder private var clock: some View {
        // A cut style's own clock says the day already, and is the panel's heading.
        if theme.cut != nil, model.face != .liquid { CutHeading(text: now.formatted(.dateTime.weekday(.wide)), theme: theme) { Text(now.formatted(.dateTime.day().month(.wide))) }.accessibilityHidden(true) }
        ClockRow(theme: theme, face: model.face)
    }

    // MARK: The month

    private var header: some View {
        HStack(spacing: 4) {
            Text(month.formatted(.dateTime.month(.wide).year())).font(theme.font(theme.panel.title, .semibold)).titled(theme).contentTransition(.opacity)
            Spacer()
            if picked != nil || !agenda.calendar.isDate(month, equalTo: now, toGranularity: .month) {
                SmallButton(title: "Today", theme: theme) { turn(to: now) }
            }
            step("chevron.left", "Previous month", by: -1)
            step("chevron.right", "Next month", by: 1)
        }
        .frame(height: theme.panel.header)
    }

    private func step(_ symbol: String, _ label: String, by months: Int) -> some View {
        Button { turn(to: agenda.calendar.date(byAdding: .month, value: months, to: month) ?? month) } label: {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).frame(width: 22, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func turn(to next: Date) {
        // Only the events around the month that shows are there to list.
        picked = nil
        withAnimation(Motion.spring) { turned = next }
        model.show(next)
    }

    private var grid: some View {
        let calendar = agenda.calendar, first = calendar.firstWeekday - 1, days = agenda.weeks(of: month)
        let symbols = calendar.veryShortStandaloneWeekdaySymbols, weeks = stride(from: 0, to: days.count, by: 7).map { days[$0...].prefix(7) }
        return VStack(spacing: theme.panel.weeks) {
            WeekdayNames(names: (0 ..< 7).map { symbols[($0 + first) % 7] }, theme: theme)
            ForEach(weeks, id: \.first) { week in
                MonthWeek(days: week.map(show), theme: theme) { picked = isPicked($0) ? nil : $0 }
            }
        }
    }

    private func isPicked(_ day: Date) -> Bool { picked.map { agenda.calendar.isDate($0, inSameDayAs: day) } ?? false }

    private func show(_ day: Date) -> MonthDay {
        let calendar = agenda.calendar, today = calendar.isDate(day, inSameDayAs: now), events = agenda.events(on: day, model.events).count
        return MonthDay(
            date: day, number: calendar.component(.day, from: day), today: today, chosen: isPicked(day),
            here: calendar.isDate(day, equalTo: month, toGranularity: .month), marks: agenda.marks(on: day, model.events),
            spoken: day.formatted(.dateTime.weekday(.wide).day().month(.wide)) + (today ? ", today" : ""),
            value: events == 0 ? "" : events == 1 ? "1 event" : "\(events) events"
        )
    }

    // MARK: What comes next

    @ViewBuilder private func list(now: Date) -> some View {
        VStack(alignment: .leading, spacing: theme.panel.small) {
            SectionTitle(text: picked.map { agenda.day($0, now: now) } ?? "Up next", theme: theme)
            switch model.access {
            case .allowed:
                let events = picked.map { agenda.events(on: $0, model.events) } ?? agenda.upcoming(model.events, now: now, limit: 12)
                if events.isEmpty {
                    PanelNote(symbol: "calendar", text: !model.calendars.isEmpty && model.calendars.allSatisfy { model.off.contains($0.id) }
                        ? "Every calendar is off in Settings." : picked == nil ? "Nothing in the next month." : "Nothing on this day.", theme: theme)
                } else {
                    // Where now is in today: before the first that hasn't begun.
                    let today = picked.map { agenda.calendar.isDate($0, inSameDayAs: now) } ?? false
                    let ahead = today ? events.firstIndex { !$0.allDay && $0.start > now } ?? events.count : nil
                    ScrollViewReader { scroll in
                        ScrollView {
                            VStack(spacing: theme.panel.rows) {
                                ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                                    if index == ahead { NowLine(theme: theme).id("now") }
                                    row(event, now: now, next: picked == nil && index == 0)
                                }
                                if ahead == events.count { NowLine(theme: theme).id("now") }
                            }
                        }
                        .scrollIndicators(.never)
                        // Today opens at now; any other list at its start.
                        .onAppear { scroll.scrollTo("now", anchor: .center) }
                    }
                    .id(picked)
                }
            case .unasked, .refused, .borrowed:
                if let (symbol, text) = model.access.note { PanelNote(symbol: symbol, text: text, theme: theme) }
                if model.access == .unasked { PanelButton(title: "Show My Events…", theme: theme) { model.ask() } }
                if model.access == .refused { PanelButton(title: "Calendar Settings…", theme: theme) { model.openPrivacySettings() } }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func row(_ event: AgendaEvent, now: Date, next: Bool) -> some View {
        let distance = agenda.distance(event, now: now)
        func line(_ day: Agenda.SaysDay) -> String { [agenda.when(event, now: now, day: picked == nil ? day : .never), event.whereabouts].compactMap { $0 }.joined(separator: " · ") }
        return EventRow(
            event: event, line: line(theme.panel.day), spoken: line(.always), distance: distance, next: next,
            gone: agenda.gone(event, now: now),
            // Its call can be joined from an hour before until it is over.
            link: distance == .later ? nil : event.link, theme: theme, join: join, open: { openCalendar(event) }
        )
    }
}
