// Reads the bar from Accessibility, off the main thread (docs/ENGINE.md 4.1).
//
// Items send no move events (research 002), so the observer re-reads: the first icon's place four times a second, known
// frames when that moved, every 2 s and on signals (app switches, Space changes, clicks on a bar), and a full scan every 10 s and
// after apps launch or quit. One read describes the display with focus; Layout infers the
// others. Each read also takes the front app's menu titles (MenuReader), one call a title.

import AppKit
import ApplicationServices
import BarModel
import MeniscusAX

public final class Observer {
    /// Called on the main thread when what the bar shows changes.
    public var onChange: (([BarSnapshot]) -> Void)?
    /// Called on the main thread after a read, with the apps that refuse us, which they do for as long as we run (BarModel's `Refusal`).
    public var onRefused: ((Set<pid_t>) -> Void)?
    public private(set) var snapshots: [BarSnapshot] = []
    /// The elements behind the items in `snapshots`, for pressing them.
    public private(set) var elements: [ItemID: AXUIElement] = [:]
    /// The elements that say where each item is, for following one that moves.
    public private(set) var places: [ItemID: AXUIElement] = [:]
    /// Reads nothing while an item is being dragged: Accessibility then gives it two places
    /// in turn (research 010 B). Whoever pauses it refreshes it afterwards.
    public var paused = false
    /// The front app's menu bar, as last read.
    public private(set) var frontBar: MenuBarRead?
    /// The menu bar each display last showed with focus, by display id (4.1: menus are per
    /// display).
    public private(set) var menuBars: [UInt32: MenuBarRead] = [:]

    /// An item as Accessibility gives it: `element` for its frame, `press` for opening it.
    /// They differ for Apple's items, which open only when their inner child is pressed.
    private struct Found {
        var raw: RawItem
        var element: AXUIElement
        var press: AXUIElement
    }

    private struct Known {
        var id: ItemID
        var found: Found
    }

    // Owned by `queue`.
    private let queue = DispatchQueue(label: "meniscus.observer", qos: .userInitiated)
    private var known: [Known] = []
    /// Apps with no items, asked again only now and then. An app whose items all went into
    /// the system's overflow looks the same, so one that ever had an item stays out of it.
    private var withoutExtras: Set<pid_t> = []
    private var hadItems: Set<pid_t> = []
    /// Apps that had items and now have none: in the overflow, or taken off the bar for a
    /// moment while a full-screen Space opens (seen live 2026-12-15). Every read asks them,
    /// and with no overflow to explain it their items stay where they were for `holdLost`.
    private var lost: [pid_t: Date] = [:]
    private static let holdLost: TimeInterval = 1.5
    /// Those of them that don't answer at all. The system still shows a hung app's items, so
    /// they stay too, and their covers with them (seen live 2026-12-15).
    private var silent: Set<pid_t> = []
    /// Those that say we aren't allowed.
    private var refusing: Set<pid_t> = []
    /// While a bar is hidden, only Apple's items exist (seen live: 7 of 16): the others stay
    /// as last read until `holdLost` after every bar is back.
    private var barsAway = false
    private var barsBack = Date.distantPast
    /// Apps that never had an item were last asked while a bar was hidden, so ask them again.
    private var askedWhileAway = false
    /// What the next full scan compares itself with, to know when those apps are worth
    /// asking again at once: another bar, or another overflow, may show their items.
    private var lastOverflow = OverflowState.none
    private var lastFocus: UInt32?
    private var recheckNext = false
    private var recheckAfter: TimeInterval?
    /// Reads in a row that caught two bars at once.
    private var tornReads = 0
    /// Where the front app's menus ended, and how many more reads should be full ones since
    /// that changed: shorter menus let items back out of the overflow.
    private var lastMenusEnd: CGFloat = 0
    private var settling = 0
    /// When the apps without items were last asked, by `uptime`.
    private var askedAll: TimeInterval?
    private var displays: [DisplayInfo] = []
    /// The menus last read on each display: each bar keeps showing the menus of the app last
    /// active on it (Layout).
    private var lastMenus: [UInt32: MenuSpans] = [:]
    private var lastBars: [UInt32: MenuBarRead] = [:]
    /// The items last read on each display: each bar has its own overflow (Layout).
    private var lastItems: [UInt32: [Item]] = [:]

    // Owned by the main thread.
    /// The apps that can have items, by process: asking macOS about all of them takes 15 ms (research 019).
    private var owners = Kept<pid_t, String>()
    private var barsShown: Set<UInt32>?
    private var inFlight = 0
    private var owedFull = false
    private var delayed: DispatchWorkItem?
    private var delayedFull = false
    /// When the icon furthest left was last seen somewhere else.
    private var followed: TimeInterval = 0
    private var timers: [Timer] = []
    private var tokens: [NSObjectProtocol] = []
    private var mouseMonitor: Any?

    static let menuBarAgent = "com.apple.MenuBarAgent"

    public init() {}

    public func start(displays: [DisplayInfo]) {
        let center = NSWorkspace.shared.notificationCenter
        func on(_ name: Notification.Name, _ body: @escaping (Notification) -> Void) {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main, using: body))
        }
        // The front app's menus settle about 150 ms after a switch (research 002).
        func app(_ note: Notification) -> pid_t? { (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier }
        on(NSWorkspace.didActivateApplicationNotification) { [weak self] note in
            // One that was no more than a helper may be an app with an icon from now on.
            if let pid = app(note) { self?.owners.forget(pid) }
            self?.refresh()
            self?.refresh(full: true, after: 0.15)
            // The system moves items in or out of its overflow to fit the new app's menus.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.refresh(full: true) }
        }
        on(NSWorkspace.didLaunchApplicationNotification) { [weak self] note in
            self?.refresh(full: true, after: 0.5)
            guard let pid = app(note) else { return }
            // Some put their icon on the bar only after a while, and nothing tells.
            for delay in [0, 2.5, 8, 20] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    self?.forget(pid)
                    if delay > 0 { self?.refresh(full: true) }
                }
            }
        }
        on(NSWorkspace.didTerminateApplicationNotification) { [weak self] _ in self?.refresh(full: true) }
        on(NSWorkspace.activeSpaceDidChangeNotification) { [weak self] _ in self?.refresh() }
        // A click on another display moves focus there; nothing announces it. One on a bar
        // may expand or collapse the overflow.
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
            guard let self, let point = CGEvent(source: nil)?.location else { return }
            let under = snapshots.first { $0.display.frame.contains(point) }
            let onBar = under.map { point.y < $0.display.frame.minY + 40 } ?? true
            guard onBar || under?.focused != true else { return }
            refresh(full: onBar, after: 0.15)
            if onBar { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.refresh(full: true) } }
        }
        // With every bar hidden there is nothing to read; one that comes back is read at once.
        func every(_ seconds: TimeInterval, _ body: @escaping (Observer) -> Void) {
            let timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: true) { [weak self] _ in
                if let self, barsShown?.isEmpty != true { body(self) }
            }
            timer.tolerance = seconds / 10
            timers.append(timer)
        }
        // After a login other apps are still starting, and those that were there first aren't announced.
        for delay in [8.0, 25] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.queue.async { self?.recheckNext = true }
                self?.refresh(full: true)
            }
        }
        every(2) { $0.refresh() }
        every(0.25) { $0.glance() }
        every(10) { $0.run(full: true, all: true) }
        update(displays: displays)
    }

    public func stop() {
        tokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        tokens = []
        timers.forEach { $0.invalidate() }
        timers = []
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
    }

    public func update(displays: [DisplayInfo]) {
        queue.async {
            self.displays = displays
            self.lastMenus = [:]
            self.lastBars = [:]
            self.lastItems = [:]
        }
        refresh(full: true)
    }

    /// Re-read the bar now, or after a delay. Delayed requests replace one another.
    public func refresh(full: Bool = false, after delay: TimeInterval = 0) {
        guard delay > 0 else { return run(full: full) }
        delayedFull = (delayed != nil && delayedFull) || full
        delayed?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let full = self.delayedFull
            self.delayed = nil
            self.delayedFull = false
            self.run(full: full)
        }
        delayed = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Icons line up from the right, so the one furthest left moves with every one that comes, goes or changes its width, and what
    /// it left stood uncovered for up to 2 s (seen live 2026-12-17). Asking for that one alone takes half a millisecond. Once a
    /// second is enough for an icon whose width never rests.
    private func glance() {
        guard !paused, inFlight == 0, Self.uptime - followed > 1, CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { return }
        queue.async {
            // Not one that macOS keeps off the bar, or whose app doesn't answer: they never move.
            let onBar = self.known.filter { known in
                let frame = known.found.raw.frame
                return self.lost[known.found.raw.pid] == nil && self.displays.contains { $0.barRect.contains(CGPoint(x: frame.midX, y: frame.midY)) }
            }
            guard let first = onBar.min(by: { $0.found.raw.frame.minX < $1.found.raw.frame.minX }),
                  let frame = axFrame(first.found.element), abs(frame.minX - first.found.raw.frame.minX) > 0.5 else { return }
            DispatchQueue.main.async {
                self.followed = Self.uptime
                self.refresh()
            }
        }
    }

    /// Which displays show their bar now. A bar that appears brings its items back.
    public func update(barsShown: Set<UInt32>, of all: Set<UInt32>) {
        guard barsShown != self.barsShown else { return }
        let appeared = !barsShown.subtracting(self.barsShown ?? all).isEmpty
        self.barsShown = barsShown
        let away = !barsShown.isSuperset(of: all)
        queue.async {
            if self.barsAway, !away { self.barsBack = Date() }
            self.barsAway = away
            if appeared, self.askedWhileAway { self.recheckNext = true }
        }
        guard appeared else { return }
        refresh(full: true)
        for delay in [0.15, 0.4, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.refresh(full: true) }
        }
    }

    private func forget(_ pid: pid_t) {
        owners.forget(pid)
        queue.async { self.withoutExtras.remove(pid) }
    }

    private static var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// The apps that can have items, the ones without any part on screen aside.
    private func apps() -> [(pid: pid_t, owner: String)] {
        let running = NSWorkspace.shared.runningApplications, now = Self.uptime
        owners.keep(only: running.lazy.map(\.processIdentifier))
        return running.compactMap { app in
            let pid = app.processIdentifier
            return owners.value(for: pid, now: now) {
                guard app.activationPolicy != .prohibited || app.bundleIdentifier == Self.menuBarAgent else { return nil }
                return app.bundleIdentifier ?? app.localizedName ?? "pid \(pid)"
            }.map { (pid, $0) }
        }
    }

    /// `all`: the apps without items too, if it is time to ask them again.
    private func run(full: Bool, all: Bool = false) {
        guard !paused else {
            owedFull = owedFull || full
            return
        }
        // One scan running and one waiting is enough: the waiting one reads fresh state.
        guard inFlight < 2 else {
            owedFull = owedFull || full
            return
        }
        let full = full || owedFull
        owedFull = false
        inFlight += 1
        let apps = apps()
        // Our own settings window makes us the front app; the bars keep the menus last read.
        let front = NSWorkspace.shared.frontmostApplication.map(\.processIdentifier)
            .flatMap { $0 == ProcessInfo.processInfo.processIdentifier ? nil : $0 }
        queue.async {
            let result = self.scan(full: full, all: all, apps: apps, front: front)
            DispatchQueue.main.async {
                self.inFlight -= 1
                // Read while a drag began.
                if self.paused { return self.owedFull = true }
                guard let result else { return self.refresh(full: true, after: 0.05) }
                switch result.again {
                case .now: self.refresh(full: true)
                case .soon: DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.refresh(full: true) }
                case .no: break
                }
                if result.lost {
                    for delay in [0.3, 1.0, Self.holdLost + 0.1] {
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.refresh() }
                    }
                }
                self.elements = result.elements
                self.places = result.places
                self.frontBar = result.front
                self.menuBars = result.bars
                self.onRefused?(result.refusing)
                if result.snapshots != self.snapshots {
                    self.snapshots = result.snapshots
                    self.onChange?(result.snapshots)
                }
            }
        }
    }

    // MARK: On the queue

    private enum Again { case no, now, soon }

    private func scan(full: Bool, all: Bool, apps: [(pid: pid_t, owner: String)], front: pid_t?)
        -> (snapshots: [BarSnapshot], elements: [ItemID: AXUIElement], places: [ItemID: AXUIElement], front: MenuBarRead?,
            bars: [UInt32: MenuBarRead], again: Again, lost: Bool, refusing: Set<pid_t>)?
    {
        let bar = front.map { MenuBarRead(pid: $0, titles: MenuReader.titles(pid: $0)) }
        // Titles the bar has no room for are zero wide; they stay in our menu but not in spans.
        let shown = bar?.titles.filter { $0.frame.width > 0 } ?? []
        let menus = shown.map(\.frame), names = shown.map(\.title)
        let menusEnd = menus.map(\.maxX).max() ?? lastMenusEnd
        let shorter = menusEnd < lastMenusEnd - 1
        if abs(menusEnd - lastMenusEnd) > 1 { settling = 2 }
        lastMenusEnd = menusEnd

        var entries: [Found] = []
        var needFull = full || known.isEmpty || settling > 0
        settling = max(settling - 1, 0)
        let alive = Set(apps.map(\.pid))
        // A display whose last app has quit shows some other app's menus now, not yet read.
        for (display, last) in lastBars where !alive.contains(last.pid) {
            lastBars[display] = nil
            lastMenus[display] = nil
        }
        if !needFull {
            for entry in known {
                guard alive.contains(entry.found.raw.pid), let frame = axFrame(entry.found.element) else {
                    needFull = true
                    break
                }
                // The overflow indicator keeps its element and changes its name.
                if case .overflow = Identity.kind(of: entry.id),
                   Self.identifier(entry.found) != entry.found.raw.identifier {
                    needFull = true
                    break
                }
                var found = entry.found
                found.raw.frame = frame
                entries.append(found)
            }
            if lost.contains(where: { alive.contains($0.key) && Self.extras(of: $0.key).bar != nil }) { needFull = true }
        }
        let lostBefore = Set(lost.keys)
        if needFull {
            entries = fullScan(apps, all: all)
            let overflowed = Self.overflow(in: entries) != .none
            let held = lost.filter { pid, since in
                guard alive.contains(pid) else { return false }
                if barsAway || (silent.contains(pid) && !overflowed) { return true }
                if since < barsBack { return Date().timeIntervalSince(barsBack) < Self.holdLost }
                return !overflowed && Date().timeIntervalSince(since) < Self.holdLost
            }
            entries += known.map(\.found).filter { held[$0.raw.pid] != nil }
        }
        // Focus is moving: say nothing and read again, unless that keeps happening.
        if tornReads < 5, Layout.torn(items: entries.map(\.raw.frame), menus: menus, displays: displays) {
            tornReads += 1
            return nil
        }
        tornReads = 0
        // Asking every app can take half a second, so this read goes out first.
        let overflow = Self.overflow(in: entries)
        let focus = Layout.focusedDisplay(items: entries.map(\.raw.frame), menus: menus, displays: displays)?.id
        let changed = overflow != lastOverflow || focus != lastFocus
        if changed { recheckNext = true }
        // Shorter menus let items out of the overflow, and the system takes a moment for that.
        let letsOut = !changed && shorter && overflow != .none
        if letsOut { recheckAfter = Self.uptime + 0.5 }
        (lastOverflow, lastFocus) = (overflow, focus)

        let ids = Identity.assign(entries.map(\.raw), displays: displays)
        known = zip(ids, entries).map { Known(id: $0, found: $1) }
        if let read = Layout.readMenus(menus, names: names, displays: displays) {
            lastMenus[read.display] = read.spans
            lastBars[read.display] = bar
        }
        if let home = displays.first(where: { $0.id == focus }) {
            let read = known.map { Item(id: $0.id, pid: $0.found.raw.pid, title: $0.found.raw.title,
                                        frame: $0.found.raw.frame, source: .read, kind: Identity.kind(of: $0.id)) }
            for display in displays where display.id != home.id {
                lastItems[display.id] = lastItems[display.id].map {
                    Layout.reordered($0, on: display, by: read, on: home)
                }
            }
        }
        let snapshots = Layout.snapshots(items: known.map { (id: $0.id, raw: $0.found.raw) }, menus: menus, names: names,
                                         displays: displays, remembered: lastMenus,
                                         lastItems: lastItems.mapValues { Layout.living($0, apps: apps) })
        if let focused = snapshots.first(where: \.focused) { lastItems[focused.display.id] = focused.items }
        var elements: [ItemID: AXUIElement] = [:]
        var places: [ItemID: AXUIElement] = [:]
        for entry in known { (elements[entry.id], places[entry.id]) = (entry.found.press, entry.found.element) }
        return (snapshots, elements, places, bar, lastBars, changed ? .now : letsOut ? .soon : .no, !Set(lost.keys).isSubset(of: lostBefore), refusing)
    }

    /// Whether an app says that this process isn't allowed to read it; nil if it said nothing.
    static func isRefused(by pid: pid_t) -> Bool? {
        switch extras(of: pid).error {
        case .apiDisabled: true
        // It has icons, or none.
        case .success, .noValue, .attributeUnsupported: false
        default: nil
        }
    }

    /// An app's part of the bar, and how it answered.
    private static func extras(of pid: pid_t) -> (bar: AXUIElement?, error: AXError) {
        let element = AXUIElementCreateApplication(pid)
        // One slow app must not hold up the bar (research 005 E).
        AXUIElementSetMessagingTimeout(element, 0.25)
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, "AXExtrasMenuBar" as CFString, &value)
        guard error == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return (nil, error)
        }
        return ((value as! AXUIElement), error)
    }

    private static func identifier(_ found: Found) -> String? {
        [found.press, found.element].compactMap { axString($0, kAXIdentifierAttribute as String) }.first { !$0.isEmpty }
    }

    /// Whether the system's overflow is open, asked now rather than as last read; nothing where the arrow
    /// is gone.
    static func isOpen(overflow elements: [AXUIElement]) -> Bool? {
        for element in elements {
            guard let id = axString(element, kAXIdentifierAttribute as String) else { continue }
            if case let .overflow(expanded) = Identity.kind(of: ItemID(owner: menuBarAgent, key: id)) { return expanded }
        }
        return nil
    }

    private static func overflow(in entries: [Found]) -> OverflowState {
        for entry in entries {
            let id = ItemID(owner: entry.raw.owner, key: entry.raw.identifier ?? "")
            if case let .overflow(expanded) = Identity.kind(of: id) { return expanded ? .expanded : .collapsed }
        }
        return .none
    }

    private func fullScan(_ apps: [(pid: pid_t, owner: String)], all: Bool) -> [Found] {
        let now = Self.uptime, first = askedAll == nil
        // Apps without an extras bar are asked again once a minute, in case they add one.
        let recheck = recheckNext || recheckAfter.map { now >= $0 } == true || (all && now - (askedAll ?? now) > 55)
        askedWhileAway = barsAway && !recheckNext && (askedWhileAway || first)
        recheckNext = false
        if recheck { recheckAfter = nil }
        if recheck || first { askedAll = now }
        withoutExtras.formIntersection(apps.map(\.pid))
        hadItems.formIntersection(apps.map(\.pid))
        let running = Set(apps.map(\.pid))
        lost = lost.filter { running.contains($0.key) }
        silent.formIntersection(running)
        refusing.formIntersection(running)
        var out: [Found] = []
        for app in apps where recheck || !withoutExtras.contains(app.pid) {
            let answer = Self.extras(of: app.pid)
            if answer.error == .cannotComplete { silent.insert(app.pid) } else { silent.remove(app.pid) }
            if answer.error == .apiDisabled { refusing.insert(app.pid) } else { refusing.remove(app.pid) }
            guard let extras = answer.bar else {
                if !hadItems.contains(app.pid) {
                    withoutExtras.insert(app.pid)
                } else if lost[app.pid] == nil {
                    lost[app.pid] = Date()
                }
                continue
            }
            hadItems.insert(app.pid)
            lost[app.pid] = nil
            withoutExtras.remove(app.pid)
            for child in axChildren(extras) {
                AXUIElementSetMessagingTimeout(child, 0.25)
                guard let frame = axFrame(child) else { continue }
                // Apple's items are hosted by MenuBarAgent; their names are on the inner child.
                let inner = app.owner == Self.menuBarAgent ? axChildren(child).first : nil
                let identifier = [inner, child].compactMap { $0.flatMap { axString($0, kAXIdentifierAttribute as String) } }
                    .first { !$0.isEmpty }
                let title = axString(child, kAXTitleAttribute as String)
                    ?? axString(child, kAXDescriptionAttribute as String) ?? ""
                let raw = RawItem(owner: app.owner, pid: app.pid, identifier: identifier, title: title, frame: frame)
                out.append(Found(raw: raw, element: child, press: inner ?? child))
            }
        }
        return out
    }
}
