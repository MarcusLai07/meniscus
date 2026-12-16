// The panel under the time: an analog and a digital clock, the month, and what comes next.

import AppKit
import BarModel
import Engine
import SwiftUI

/// What the panel shows and how: the events, read while it is open, whose calendars, and the clock.
final class ClockModel: ObservableObject {
    @Published private(set) var access: CalendarReader.Access
    @Published private(set) var events: [AgendaEvent]
    @Published private(set) var calendars: [CalendarChoice] = []
    /// Calendars left out, by identifier: a new one shows until it is turned off.
    @Published private(set) var off: Set<String>
    @Published var face: ClockFace { didSet { if face != oldValue { defaults?.set(face.rawValue, forKey: "clockFace") } } }
    private let reader: CalendarReader?
    private let defaults: UserDefaults?
    private var range: DateInterval?

    init(defaults: UserDefaults) {
        let reader = CalendarReader()
        self.reader = reader
        self.defaults = defaults
        access = reader.access
        events = []
        off = Set(defaults.stringArray(forKey: "calendarsOff") ?? [])
        face = defaults.string(forKey: "clockFace").flatMap(ClockFace.init) ?? .neon
        reader.onChange = { [weak self] in self?.reload() }
    }

    /// Made-up events, for pictures of the panel.
    init(access: CalendarReader.Access, sample: [AgendaEvent], calendars: [CalendarChoice] = [], off: Set<String> = [], face: ClockFace = .neon) {
        (reader, defaults) = (nil, nil)
        self.access = access
        self.calendars = calendars
        self.off = off
        self.face = face
        events = sample
    }

    /// The weeks the month shows, and the month after today for what comes next.
    func show(_ month: Date) {
        guard reader != nil else { return }
        let agenda = Agenda(), days = agenda.weeks(of: month), now = Date()
        guard let first = days.first, let last = days.last else { return }
        range = DateInterval(start: min(first, now), end: max(last, now).addingTimeInterval(32 * 86400))
        reload()
    }

    func reload() {
        guard let reader else { return }
        access = reader.access
        calendars = reader.calendars
        guard let range else { return }
        reader.events(from: range.start, to: range.end, without: off) { [weak self] events in
            if self?.range == range { self?.events = events }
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
    var openCalendar: () -> Void
    @State private var month = Date()
    /// The day whose events are listed; none for what comes next.
    @State private var picked: Date?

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
                PanelButton(title: "Open Calendar", theme: theme, action: openCalendar)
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
                Button {
                    picked = nil
                    turn(to: Date())
                } label: {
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
        let chosen = picked.map { calendar.isDate($0, inSameDayAs: day) } ?? false
        return Button { picked = chosen ? nil : day } label: {
            VStack(spacing: 1) {
                Text("\(calendar.component(.day, from: day))").font(.system(size: 12, weight: today ? .bold : .regular).monospacedDigit())
                    .foregroundStyle(Color(today ? theme.glow[1].ink : theme.text))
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
                    ScrollView {
                        VStack(spacing: 4) { ForEach(events) { row($0, now: now, next: picked == nil && $0.id == events.first?.id) } }
                    }
                    .scrollIndicators(.never)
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

    private func row(_ event: AgendaEvent, now: Date, next: Bool) -> some View {
        let distance = agenda.distance(event, now: now)
        return Button(action: openCalendar) {
            HStack(spacing: 8) {
                Capsule().fill(Color(event.color)).frame(width: 3).shadow(color: Color(event.color).opacity(0.8), radius: 3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(event.title.isEmpty ? "No title" : event.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    Text([agenda.when(event, now: now, withDay: picked == nil), event.place].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 10.5).monospacedDigit()).foregroundStyle(Color(theme.secondaryText)).lineLimit(1)
                }
                Spacer(minLength: 4)
                switch distance {
                case .now: badge("now")
                case let .soon(minutes): badge("in \(minutes) min")
                case .later: EmptyView()
                }
            }
            .padding(.vertical, 5).padding(.horizontal, 8)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(theme.text).opacity(next ? 0.09 : 0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func badge(_ text: String) -> some View {
        Text(text).font(.system(size: 10, weight: .bold).monospacedDigit()).foregroundStyle(Color(theme.glow[1].ink))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(Neon.sweep(theme)))
    }
}

/// The neon look the panels share, from the theme's glow colours.
enum Neon {
    static func sweep(_ theme: Theme) -> LinearGradient {
        LinearGradient(colors: theme.glow.map { Color($0) }, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
