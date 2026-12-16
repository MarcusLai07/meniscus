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
    /// Made-up events instead of the person's, to try things: FLUID_EVENTS=sample.
    private let trial = ProcessInfo.processInfo.environment["FLUID_EVENTS"] == "sample"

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
        case .refused: ("calendar.badge.exclamationmark", "menubar-fluid isn’t allowed to read your calendars.")
        case .borrowed: ("calendar", "Events need menubar-fluid opened as an app of its own, not from a terminal.")
        }
    }
}

struct ClockPanel: View {
    static let size = CGSize(width: 320, height: 560)

    var theme: Theme
    @ObservedObject var model: ClockModel
    /// At an event, if one was clicked.
    var openCalendar: (AgendaEvent?) -> Void
    var join: (MeetingLink) -> Void = { _ in }
    @State private var month = Date()
    /// The day whose events are listed; none for what comes next.
    @State var picked: Date?

    private let agenda = Agenda()

    var body: some View {
        PanelChrome(theme: theme) {
            VStack(spacing: 12) {
                ClockRow(theme: theme, face: model.face)
                    .contentShape(Rectangle())
                    .onTapGesture { model.face = model.face.next }
                    .help("Click for another clock")
                VStack(spacing: 6) {
                    header
                    grid
                }
                TimelineView(.everyMinute) { context in list(now: context.date) }
                PanelButton(title: "Open Calendar", theme: theme) { openCalendar(nil) }
            }
        }
        .onAppear { model.show(month) }
        .animation(Motion.spring, value: picked)
        .animation(Motion.spring, value: model.events)
    }

    // MARK: The month

    private var header: some View {
        HStack(spacing: 4) {
            Text(month.formatted(.dateTime.month(.wide).year())).font(.system(size: 14, weight: .semibold)).contentTransition(.opacity)
            Spacer()
            if picked != nil || !agenda.calendar.isDate(month, equalTo: Date(), toGranularity: .month) {
                Button { turn(to: Date()) } label: {
                    Text("Today").font(.system(size: 11, weight: .medium)).padding(.horizontal, 8).frame(height: 18)
                        .background(Capsule().fill(Color(theme.text).opacity(0.1))).contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            step("chevron.left", "Previous month", by: -1)
            step("chevron.right", "Next month", by: 1)
        }
        .frame(height: 20)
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
        withAnimation(Motion.spring) { month = next }
        model.show(next)
    }

    private var grid: some View {
        let calendar = agenda.calendar, first = calendar.firstWeekday - 1
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        return LazyVGrid(columns: columns, spacing: 1) {
            ForEach(0 ..< 7, id: \.self) { index in
                Text(symbols[(index + first) % 7]).font(.system(size: 10, weight: .semibold)).foregroundStyle(Color(theme.secondaryText)).frame(height: 16)
            }
            ForEach(agenda.weeks(of: month), id: \.self) { cell($0) }
        }
    }

    private func cell(_ day: Date) -> some View {
        let calendar = agenda.calendar, today = calendar.isDateInToday(day), here = calendar.isDate(day, equalTo: month, toGranularity: .month)
        let chosen = picked.map { calendar.isDate($0, inSameDayAs: day) } ?? false, events = agenda.events(on: day, model.events).count
        return Button { picked = chosen ? nil : day } label: {
            VStack(spacing: 1) {
                Text("\(calendar.component(.day, from: day))").font(.system(size: 12, weight: today ? .bold : .regular).monospacedDigit())
                    .foregroundStyle(Color(today ? theme.onGlow : theme.text))
                    .frame(width: 22, height: 20)
                    .background {
                        if today { Capsule().fill(Neon.sweep(theme)).shadow(color: Color(theme.glow[1]).opacity(0.9), radius: 5) }
                        if chosen { Capsule().strokeBorder(Neon.sweep(theme), lineWidth: 1.5).padding(today ? -2.5 : -0.5) }
                    }
                HStack(spacing: 2) {
                    ForEach(Array(agenda.marks(on: day, model.events).enumerated()), id: \.offset) { _, color in
                        Circle().fill(Color(color)).frame(width: 3.5, height: 3.5)
                    }
                }
                .frame(height: 4)
            }
            .frame(maxWidth: .infinity).frame(height: 27)
            .opacity(here ? 1 : 0.3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).day().month(.wide)) + (today ? ", today" : ""))
        .accessibilityValue(events == 0 ? "" : events == 1 ? "1 event" : "\(events) events")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    // MARK: What comes next

    @ViewBuilder private func list(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(picked.map { agenda.day($0, now: now) } ?? "Up next")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Neon.sweep(theme))
            switch model.access {
            case .allowed:
                let events = picked.map { agenda.events(on: $0, model.events) } ?? agenda.upcoming(model.events, now: now, limit: 12)
                if events.isEmpty {
                    note("calendar", !model.calendars.isEmpty && model.calendars.allSatisfy { model.off.contains($0.id) } ? "Every calendar is off in Settings."
                        : picked == nil ? "Nothing in the next month." : "Nothing on this day.")
                } else {
                    // Where now is in today: before the first that hasn't begun.
                    let today = picked.map { agenda.calendar.isDate($0, inSameDayAs: now) } ?? false
                    let ahead = today ? events.firstIndex { !$0.allDay && $0.start > now } ?? events.count : nil
                    ScrollViewReader { scroll in
                        ScrollView {
                            VStack(spacing: 4) {
                                ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                                    if index == ahead { nowLine.id("now") }
                                    row(event, now: now, next: picked == nil && index == 0)
                                }
                                if ahead == events.count { nowLine.id("now") }
                            }
                        }
                        .scrollIndicators(.never)
                        // Today opens at now; any other list at its start.
                        .onAppear { scroll.scrollTo("now", anchor: .center) }
                    }
                    .id(picked)
                }
            case .unasked, .refused, .borrowed:
                if let (symbol, text) = model.access.note { note(symbol, text) }
                if model.access == .unasked { PanelButton(title: "Show My Events…", theme: theme) { model.ask() } }
                if model.access == .refused { PanelButton(title: "Calendar Settings…", theme: theme) { model.openPrivacySettings() } }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func note(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 14))
            Text(text).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color(theme.secondaryText))
        .padding(.vertical, 4)
    }

    private var nowLine: some View {
        HStack(spacing: 0) {
            Circle().fill(Color(theme.text)).frame(width: 6, height: 6)
            Capsule().fill(Neon.sweep(theme)).frame(height: 2)
        }
        .shadow(color: Color(theme.glow[1]).opacity(0.9), radius: 3)
        .accessibilityElement().accessibilityLabel("Now")
    }

    private func row(_ event: AgendaEvent, now: Date, next: Bool) -> some View {
        let distance = agenda.distance(event, now: now)
        // Its call can be joined from an hour before until it is over.
        let link = distance == .later ? nil : event.link
        return HStack(spacing: 8) {
            Capsule().fill(Color(event.color)).frame(width: 3).shadow(color: Color(event.color).opacity(0.8), radius: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title.isEmpty ? "No title" : event.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Text([agenda.when(event, now: now, withDay: picked == nil), event.whereabouts].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 10.5).monospacedDigit()).foregroundStyle(Color(theme.secondaryText)).lineLimit(1)
            }
            Spacer(minLength: 4)
            switch distance {
            case .now: badge("now", plain: link != nil)
            case let .soon(minutes): badge("in \(minutes) min", plain: link != nil)
            case .later: EmptyView()
            }
            if let link { JoinButton(theme: theme, link: link) { join(link) } }
        }
        .padding(.vertical, 5).padding(.horizontal, 8)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(theme.text).opacity(next ? 0.09 : 0.05)))
        .opacity(event.end <= now && !event.allDay ? 0.5 : 1)
        .contentShape(Rectangle())
        .onTapGesture { openCalendar(event) }
        .help("Show in Calendar")
        .accessibilityAction(named: "Show in Calendar") { openCalendar(event) }
    }

    /// Plain beside a button that is filled already.
    private func badge(_ text: String, plain: Bool) -> some View {
        Text(text).font(.system(size: 10, weight: .bold).monospacedDigit()).foregroundStyle(Color(plain ? theme.secondaryText : theme.onGlow))
            .padding(.horizontal, plain ? 0 : 6).padding(.vertical, 2)
            .background { if !plain { Capsule().fill(Neon.sweep(theme)) } }
            .fixedSize()
    }
}

/// The neon look the panels share, from the theme's glow colours.
enum Neon {
    static func sweep(_ theme: Theme) -> LinearGradient {
        LinearGradient(colors: theme.glow.map { Color($0) }, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
