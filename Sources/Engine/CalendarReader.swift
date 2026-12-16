// The person's events, for the clock's panel and the Timeline. Read through EventKit and only once they allow it;
// nothing is changed, kept or sent anywhere.

import AppKit
import BarModel
import EventKit

/// A calendar the person can show or leave out.
public struct CalendarChoice: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// The account it belongs to, such as iCloud.
    public var account: String
    public var color: RGBA

    public init(id: String, name: String, account: String, color: RGBA) {
        self.id = id
        self.name = name
        self.account = account
        self.color = color
    }
}

public final class CalendarReader {
    public enum Access: Equatable {
        case allowed, refused
        /// Never asked.
        case unasked
        /// Started from a terminal or another app: macOS would ask in that one's name.
        case borrowed
    }

    /// Events were added, changed or removed, in any app. On the main thread.
    public var onChange: () -> Void = {}

    private let queue = DispatchQueue(label: "menubar-fluid.calendar", qos: .userInitiated)
    private lazy var store = EKEventStore()
    private var observer: NSObjectProtocol?

    public init() {}

    /// Whether macOS opened us as an app of our own, so that permissions are ours.
    public static var opensItself: Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        return ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"]?.hasPrefix("application.\(id)") == true
    }

    public var access: Access {
        guard Self.opensItself else { return .borrowed }
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return .allowed
        case .notDetermined: return .unasked
        default: return .refused
        }
    }

    /// macOS asks the person. `done` comes on the main thread.
    public func ask(_ done: @escaping () -> Void) {
        guard access == .unasked else { return done() }
        store.requestFullAccessToEvents { _, _ in DispatchQueue.main.async(execute: done) }
    }

    /// Every calendar, by account.
    public var calendars: [CalendarChoice] {
        guard access == .allowed else { return [] }
        return store.calendars(for: .event).map { calendar in
            CalendarChoice(id: calendar.calendarIdentifier, name: calendar.title, account: calendar.source?.title ?? "", color: Self.color(calendar.cgColor))
        }.sorted { ($0.account, $0.name, $0.id) < ($1.account, $1.name, $1.id) }
    }

    /// The events between two dates, without those called off or declined, nor those of calendars
    /// that are `off`.
    public func events(from start: Date, to end: Date, without off: Set<String> = [], _ done: @escaping ([AgendaEvent]) -> Void) {
        guard access == .allowed else { return done([]) }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in self?.onChange() }
        }
        let store = store
        queue.async {
            let calendars = store.calendars(for: .event).filter { !off.contains($0.calendarIdentifier) }
            // No calendars at all would be taken for every one of them.
            let found = calendars.isEmpty ? [] : store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: calendars))
            let events = found.filter { event in
                event.status != .canceled && event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } != true
            }.map { event in
                // Every day of a repeating event has the same identifier.
                AgendaEvent(id: "\(event.calendarItemIdentifier) \(event.startDate.timeIntervalSince1970)", title: event.title ?? "",
                            start: event.startDate, end: event.endDate, allDay: event.isAllDay, color: Self.color(event.calendar?.cgColor),
                            place: event.location?.split(separator: "\n").first.map(String.init),
                            link: MeetingLink.find(in: [event.url?.absoluteString, event.location, event.notes]),
                            page: AgendaEvent.page(of: event.calendarItemIdentifier, start: event.startDate, repeats: event.hasRecurrenceRules || event.isDetached,
                                                   allDay: event.isAllDay))
            }
            DispatchQueue.main.async { done(events) }
        }
    }

    /// Calendar, at an event if there is one.
    public static func open(_ event: AgendaEvent?) {
        if let page = event?.page, NSWorkspace.shared.open(page) { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
    }

    private static func color(_ color: CGColor?) -> RGBA {
        guard let color = color.flatMap(NSColor.init(cgColor:))?.usingColorSpace(.sRGB) else { return RGBA(0x8E8E93) }
        let parts = [color.redComponent, color.greenComponent, color.blueComponent].map { UInt32(max(0, min(1, $0)) * 255) }
        return RGBA(parts[0] << 16 | parts[1] << 8 | parts[2])
    }
}
