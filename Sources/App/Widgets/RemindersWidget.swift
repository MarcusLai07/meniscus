// Reminders (docs/widgets/reminders.md): what is due, ticked off here, and one typed to add. The Reminders app keeps them;
// reading and changing is the Engine's `RemindersReader`, what is worked out is BarModel's, and the card is in
// `RemindersViews.swift`.

import AppKit
import BarModel
import Engine
import SwiftUI

final class RemindersWidget: Widget {
    /// How long a ticked one can be taken back.
    static let undo: Duration = .seconds(4)

    @Published var access = CalendarReader.Access.unasked
    @Published var items: [ReminderItem] = []
    @Published var lists: [CalendarChoice] = []
    @Published var standard: String?
    @Published var isRead = false
    /// Lists left out, by identifier: a new one shows until it is turned off.
    @Published var off: Set<String> = []
    /// Where new ones go; empty for macOS's choice.
    @Published var target = ""
    @Published var showsAll = false
    @Published var typed = ""
    /// Ticked, and not yet saved as done.
    @Published var ticked: Set<String> = []
    @Published var due: ReminderItem?
    @Published var problem: String?
    /// The moment the card was last drawn for.
    @Published var moment = Date()
    /// For pictures.
    var fixedNow: Date?
    var now: Date { fixedNow ?? Date() }

    private lazy var reader = RemindersReader()
    private var waiting: [String: Task<Void, Never>] = [:]
    /// Saved as done, and maybe still in what was last fetched. A repeating one comes back with another time.
    private var gone: Set<String> = []
    private var timer: Timer?, observers: [(NotificationCenter, NSObjectProtocol)] = [], rereading: Task<Void, Never>?
    private var isAdding = false
    /// Raised when it is turned off, so that what was on its way is dropped.
    private var turn = 0

    init(_ host: WidgetHost) { super.init(.reminders, host: host, symbol: "checklist") }

    override func start() {
        reader.onChange = { [weak self] in self?.readSoon() }
        let changes: [(NotificationCenter, Notification.Name)] = [(.default, .NSCalendarDayChanged), (.default, .NSSystemClockDidChange),
                                                                 (.default, .NSSystemTimeZoneDidChange), (NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification)]
        observers = changes.map { center, name in
            (center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.say() } })
        }
        load()
        read()
        say()
    }

    override func stop() {
        commit()
        if access == .allowed, fixedNow == nil { reader.finish() }
        timer?.invalidate()
        rereading?.cancel()
        observers.forEach { $0.0.removeObserver($0.1) }
        reader.stop()
        turn += 1
        (timer, rereading, observers) = (nil, nil, [])
        // The lists stay: Settings shows them also while it is off.
        (items, isRead, due, typed, problem, gone, isAdding) = ([], false, nil, "", nil, [], false)
    }

    override func opened() {
        moment = now
        problem = nil
        read()
        say()
    }

    override func closed() {
        commit()
        (showsAll, problem) = (false, nil)
        say()
    }

    // MARK: Reading

    func load() {
        let off = Set(host.defaults.stringArray(forKey: "remindersOff") ?? []), target = host.defaults.string(forKey: "remindersList") ?? ""
        if off != self.off { self.off = off }
        if target != self.target { self.target = target }
    }

    /// Also for Settings while it is off: then the lists are read once, and nothing is listened to.
    func read() {
        guard fixedNow == nil else { return }
        let access = RemindersReader.access
        if access != self.access { self.access = access }
        guard access == .allowed else { return }
        let turn = turn
        reader.read(without: off) { [weak self] contents in
            guard let self, turn == self.turn else { return }
            if contents.items != items { items = contents.items }
            if contents.lists != lists { lists = contents.lists }
            if contents.standard != standard { standard = contents.standard }
            if !isRead { isRead = true }
            gone.formIntersection(items.map(Self.key))
            if isOn { say() } else { reader.stop() }
        }
    }

    /// One change in Reminders is told of several times.
    private func readSoon() {
        rereading?.cancel()
        rereading = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled, self?.isOn == true { self?.read() }
        }
    }

    func ask() { reader.ask { [weak self] in if self?.isOn == true { self?.read() } } }

    func set(_ list: String, on: Bool) {
        off = on ? off.subtracting([list]) : off.union([list])
        host.defaults.set(off.sorted(), forKey: "remindersOff")
        read()
    }

    func set(target: String) {
        self.target = target
        host.defaults.set(target, forKey: "remindersList")
    }

    // MARK: What it says

    private static func key(_ item: ReminderItem) -> String { "\(item.id) \(item.due?.timeIntervalSince1970 ?? 0)" }

    /// What is still to do, as far as what was fetched knows.
    private var left: [ReminderItem] { items.filter { !gone.contains(Self.key($0)) } }

    /// The rows of the chosen page, in order.
    var rows: [ReminderItem] {
        let now = moment
        return ReminderRules.sorted(showsAll ? left : left.filter { $0.isForToday(at: now, .current) }, at: now, .current)
    }

    override func faceChanged() { say() }

    func say() {
        let now = now
        if isOpen { moment = now }
        let open = left.filter { !ticked.contains($0.id) }
        let count = ReminderRules.count(open, face: face, at: now, .current) ?? 0
        let badge = count == 0 ? nil : count > 99 ? "99+" : "\(count)"
        if badge != self.badge { self.badge = badge }
        let glance = WidgetGlance(symbol: "checklist", text: badge)
        if glance != self.glance { self.glance = glance }
        let justDue = ReminderRules.justDue(open, at: now), due = justDue.first
        if due != self.due { self.due = due }
        let waits = Set(justDue.map(Self.key))
        if waits != self.waits { self.waits = waits }
        let width = due.map { TileLine<EmptyView>.width($0.title, "now", mark: 18, Theme(.named("meniscus"), style: .liquid)) }
        if width != live { live = width }
        guard isOn, fixedNow == nil else { return }
        // Nothing is looked at until something is to change by itself.
        timer?.invalidate()
        let timer = Timer(fire: ReminderRules.nextChange(open, after: now, .current).addingTimeInterval(0.5), interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.say() }
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: Ticking off and adding

    func tick(_ item: ReminderItem) {
        if ticked.remove(item.id) != nil {
            waiting.removeValue(forKey: item.id)?.cancel()
        } else {
            ticked.insert(item.id)
            problem = nil
            waiting[item.id] = Task { [weak self] in
                try? await Task.sleep(for: Self.undo)
                if !Task.isCancelled { self?.save(item.id) }
            }
        }
        say()
    }

    /// Those still waiting to be taken back are done now.
    private func commit() { ticked.forEach(save) }

    private func save(_ id: String) {
        waiting.removeValue(forKey: id)?.cancel()
        guard ticked.remove(id) != nil, fixedNow == nil, let item = items.first(where: { $0.id == id }) else { return }
        let key = Self.key(item), turn = turn
        gone.insert(key)
        reader.complete(id) { [weak self] saved in
            guard let self, turn == self.turn else { return }
            if !saved {
                gone.remove(key)
                problem = "Reminders didn’t take that. Try it there."
            }
            read()
            say()
        }
        say()
    }

    /// What the typed line would add.
    var understood: ReminderText? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : ReminderText.parse(String(text.prefix(500)), now: now, calendar: .current)
    }

    /// The list new ones go to, as far as it is known.
    var targetList: CalendarChoice? { lists.first { $0.id == target } ?? lists.first { $0.id == standard } }

    func add() {
        guard !isAdding, fixedNow == nil, access == .allowed, let text = understood else { return }
        isAdding = true
        problem = nil
        let line = typed, turn = turn
        reader.add(text, to: target.isEmpty ? nil : target) { [weak self] saved in
            guard let self, turn == self.turn else { return }
            isAdding = false
            if !saved {
                problem = "Reminders didn’t take that. Try it there."
            } else if typed == line {
                typed = ""
            }
            read()
        }
    }

    func openApp() {
        host.closeCard()
        RemindersReader.open()
    }

    // MARK: Drawing

    override var cardTakesKeys: Bool { true }
    override var opensUp: String? { "Open up when a reminder comes due" }
    override var note: String { "Reads and changes what is in the Reminders app, once you allow it. Nothing leaves this Mac." }

    override func liveTile(_ look: TileLook) -> AnyView {
        guard let due else { return tile(look) }
        return AnyView(TileLine(title: due.title.isEmpty ? "Reminder" : due.title, line: "now", look: look) {
            Image(systemName: "bell.fill").font(.system(size: look.size(16), weight: .semibold)).frame(width: look.size(18))
        })
    }

    override func card(_ theme: Theme) -> AnyView { AnyView(RemindersCard(widget: self, theme: theme)) }

    override func settings(_ theme: Theme) -> AnyView? { AnyView(RemindersSettings(widget: self, theme: theme)) }

    // MARK: Made up, and tried

    override class func samples(_ host: WidgetHost) -> [(name: String, widget: Widget)] {
        let now = PanelPictures.now, today = Calendar.current.startOfDay(for: now)
        let lists = [CalendarChoice(id: "home", name: "Home", account: "Sample", color: RGBA(0x3E7BFA)),
                     CalendarChoice(id: "work", name: "Work", account: "Sample", color: RGBA(0xE0662F))]
        func item(_ title: String, _ days: Int?, _ hour: Int? = nil, _ minute: Int = 0, list: Int = 0) -> ReminderItem {
            let due = days.map { today.addingTimeInterval(Double($0) * 86400 + Double((hour ?? 0) * 3600 + minute * 60)) }
            return ReminderItem(id: title, title: title, due: due, timed: hour != nil, list: lists[list].id, color: lists[list].color)
        }
        let few = [item("Call the bank", 0, 9, list: 1), item("Send the invoice", 0, 14, list: 1), item("Water the plants", 0, 18), item("Book the train", 0)]
        let many = few + [item("Return the library books, all of them, before they close", -2), item("Pay the rent", -1, 12), item("Buy a lamp", 1, 10),
                          item("Plan the trip", 3), item("Renew the pass", 16), item("Sort the shed", nil), item("Read the manual", nil, list: 1),
                          item("Mend the gate", nil), item("Find the spare key", nil)]
        func sample(_ items: [ReminderItem], access: CalendarReader.Access = .allowed, set: (RemindersWidget) -> Void = { _ in }) -> Widget {
            let widget = RemindersWidget(host)
            (widget.fixedNow, widget.moment, widget.access, widget.isRead) = (now, now, access, true)
            (widget.items, widget.lists, widget.standard) = (access == .allowed ? items : [], access == .allowed ? lists : [], "home")
            set(widget)
            widget.say()
            return widget
        }
        return [("today", sample(few)), ("all", sample(many) { $0.showsAll = true }),
                ("typing", sample(few) { $0.typed = "Buy milk tomorrow 9am" }),
                ("ticked", sample(few) { $0.ticked = ["Book the train"] }),
                ("nothing due", sample([item("Sort the shed", nil)])),
                ("not asked", sample([], access: .unasked)), ("refused", sample([], access: .refused)),
                ("due now", sample([item("Call the bank", 0, 10, 8, list: 1)] + few.dropFirst()))]
    }

    override class func check(_ host: WidgetHost) async -> [String] {
        let status = RemindersReader.status
        guard status == .fullAccess else { return [status == .notDetermined ? "not allowed yet (never asked)" : "not allowed"] }
        let counts = await RemindersReader().counts(Date())
        return ["allowed: \(counts.lists) lists, \(counts.open) incomplete, \(counts.today) for today or overdue"]
    }
}
