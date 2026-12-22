// The person's reminders, for the Reminders widget (docs/widgets/reminders.md), by EventKit and only once they allow it. Only
// incomplete ones are fetched. The one changes made are those the person makes: ticked off, or added.

import AppKit
import BarModel
import EventKit

public final class RemindersReader: @unchecked Sendable {
    public struct Contents: Sendable {
        public var items: [ReminderItem]
        public var lists: [CalendarChoice]
        /// Where macOS puts new ones.
        public var standard: String?
    }

    /// Changed in any app. On the main thread.
    public var onChange: @MainActor () -> Void = {}

    private let queue = DispatchQueue(label: "meniscus.reminders", qos: .userInitiated)
    private lazy var store = EKEventStore()
    private var observer: NSObjectProtocol?
    private var request: Any?

    public init() {}

    /// As the calendar's: a bare program would ask, and be answered, in the name of the app it was started from.
    public static var access: CalendarReader.Access {
        guard CalendarReader.opensItself else { return .borrowed }
        switch status {
        case .fullAccess: return .allowed
        case .notDetermined: return .unasked
        default: return .refused
        }
    }

    /// What macOS has on record. Looking never asks.
    public static var status: EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .reminder) }

    /// macOS asks the person. `done` comes on the main thread.
    public func ask(_ done: @escaping @MainActor () -> Void) {
        let finish = { @Sendable in DispatchQueue.main.async { MainActor.assumeIsolated(done) } }
        guard Self.access == .unasked else { return finish() }
        queue.async { [self] in
            store.requestFullAccessToReminders { [self] _, _ in
                // A store made before the answer may not see what it now may.
                queue.async { [self] in
                    store.reset()
                    finish()
                }
            }
        }
    }

    /// The lists, and what is incomplete in those not `off`. The caller has looked at the access.
    public func read(without off: Set<String>, _ done: @escaping @MainActor (Contents) -> Void) {
        queue.async { [self] in
            if observer == nil {
                observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.onChange() }
                }
            }
            let calendars = store.calendars(for: .reminder)
            let lists = calendars.map {
                CalendarChoice(id: $0.calendarIdentifier, name: String($0.title.prefix(60)), account: $0.source?.title ?? "", color: Self.color($0.cgColor))
            }.sorted { ($0.account, $0.name, $0.id) < ($1.account, $1.name, $1.id) }
            let standard = store.defaultCalendarForNewReminders()?.calendarIdentifier
            func tell(_ items: [ReminderItem]) {
                let contents = Contents(items: items, lists: lists, standard: standard)
                DispatchQueue.main.async { MainActor.assumeIsolated { done(contents) } }
            }
            let wanted = calendars.filter { !off.contains($0.calendarIdentifier) }
            if let request { store.cancelFetchRequest(request) }
            // No lists at all would be taken for every one of them.
            guard !wanted.isEmpty else { return tell([]) }
            request = store.fetchReminders(matching: store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: wanted)) { found in
                guard let found else { return }
                tell(found.prefix(2000).map(Self.item))
            }
        }
    }

    public func stop() {
        queue.async { [self] in
            if let observer { NotificationCenter.default.removeObserver(observer) }
            if let request { store.cancelFetchRequest(request) }
            (observer, request) = (nil, nil)
        }
    }

    public func complete(_ id: String, _ done: @escaping @MainActor (Bool) -> Void) {
        queue.async { [self] in
            var saved = false
            if let reminder = store.calendarItem(withIdentifier: id) as? EKReminder {
                reminder.isCompleted = true
                saved = (try? store.save(reminder, commit: true)) != nil
            }
            DispatchQueue.main.async { [saved] in MainActor.assumeIsolated { done(saved) } }
        }
    }

    /// Until what was ticked is saved: the app may be about to end.
    public func finish() { queue.sync {} }

    /// Into `list`, or where macOS puts them. A timed one rings, as one made in Reminders does.
    public func add(_ text: ReminderText, to list: String?, _ done: @escaping @MainActor (Bool) -> Void) {
        queue.async { [self] in
            let reminder = EKReminder(eventStore: store)
            reminder.title = String(text.title.prefix(500))
            reminder.calendar = list.flatMap { store.calendar(withIdentifier: $0) }.flatMap { $0.allowsContentModifications ? $0 : nil }
                ?? store.defaultCalendarForNewReminders()
            if let due = text.due {
                let calendar = Calendar(identifier: .gregorian)
                var parts = calendar.dateComponents(text.timed ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day], from: due)
                parts.calendar = calendar
                if text.timed {
                    parts.timeZone = .current
                    reminder.addAlarm(EKAlarm(absoluteDate: due))
                }
                reminder.dueDateComponents = parts
            }
            let saved = reminder.calendar != nil && (try? store.save(reminder, commit: true)) != nil
            DispatchQueue.main.async { MainActor.assumeIsolated { done(saved) } }
        }
    }

    public static func open() { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Reminders.app")) }

    public static func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") { NSWorkspace.shared.open(url) }
    }

    /// How many lists, incomplete ones, and ones for today or overdue. Asks nothing: only where it is allowed already.
    public func counts(_ now: Date) async -> (lists: Int, open: Int, today: Int) {
        await withCheckedContinuation { done in
            queue.async { [self] in
                let lists = store.calendars(for: .reminder)
                guard !lists.isEmpty else { return done.resume(returning: (0, 0, 0)) }
                store.fetchReminders(matching: store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: lists)) { found in
                    let items = (found ?? []).map(Self.item)
                    done.resume(returning: (lists.count, items.count, items.filter { $0.isForToday(at: now, .current) }.count))
                }
            }
        }
    }

    private static func item(_ reminder: EKReminder) -> ReminderItem {
        let parts = reminder.dueDateComponents
        var calendar = Calendar(identifier: .gregorian)
        if let zone = parts?.timeZone { calendar.timeZone = zone }
        return ReminderItem(id: reminder.calendarItemIdentifier, title: String((reminder.title ?? "").prefix(200)),
                            due: parts.flatMap { calendar.date(from: $0) }, timed: parts?.hour != nil,
                            list: reminder.calendar?.calendarIdentifier ?? "", color: color(reminder.calendar?.cgColor))
    }

    private static func color(_ color: CGColor?) -> RGBA {
        guard let color = color.flatMap(NSColor.init(cgColor:))?.usingColorSpace(.sRGB) else { return RGBA(0x8E8E93) }
        let parts = [color.redComponent, color.greenComponent, color.blueComponent].map { UInt32(max(0, min(1, $0)) * 255) }
        return RGBA(parts[0] << 16 | parts[1] << 8 | parts[2])
    }
}
