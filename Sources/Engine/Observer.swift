// Reads the bar from Accessibility, off the main thread (docs/ENGINE.md 4.1).
//
// Items send no move events (research 002), so the observer re-reads: known frames every
// 2 s and on signals (app switches, Space changes, clicks), and a full scan every 10 s and
// after apps launch or quit. One read describes the display with focus; Layout infers the
// others. Each read also takes the front app's menu titles (MenuReader), one call a title.

import AppKit
import ApplicationServices
import BarModel
import FluidAX

public final class Observer {
    /// Called on the main thread when what the bar shows changes.
    public var onChange: (([BarSnapshot]) -> Void)?
    public private(set) var snapshots: [BarSnapshot] = []
    /// The elements behind the items in `snapshots`, for pressing them.
    public private(set) var elements: [ItemID: AXUIElement] = [:]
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
    private let queue = DispatchQueue(label: "menubar-fluid.observer", qos: .userInitiated)
    private var known: [Known] = []
    private var withoutExtras: Set<pid_t> = []
    private var fullScans = 0
    private var displays: [DisplayInfo] = []
    /// The menus last read on each display: each bar keeps showing the menus of the app last
    /// active on it (Layout).
    private var lastMenus: [UInt32: MenuSpans] = [:]
    private var lastBars: [UInt32: MenuBarRead] = [:]

    // Owned by the main thread.
    private var inFlight = 0
    private var owedFull = false
    private var delayed: DispatchWorkItem?
    private var delayedFull = false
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
        on(NSWorkspace.didActivateApplicationNotification) { [weak self] _ in
            self?.refresh()
            self?.refresh(after: 0.15)
        }
        on(NSWorkspace.didLaunchApplicationNotification) { [weak self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                self?.forget(app.processIdentifier)
            }
            self?.refresh(full: true, after: 0.5)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { self?.refresh(full: true) }
        }
        on(NSWorkspace.didTerminateApplicationNotification) { [weak self] _ in self?.refresh(full: true) }
        on(NSWorkspace.activeSpaceDidChangeNotification) { [weak self] _ in self?.refresh() }
        // A click on another display moves focus there; nothing announces it.
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
            self?.refresh(after: 0.15)
        }
        timers.append(Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() })
        timers.append(Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in self?.refresh(full: true) })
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

    private func forget(_ pid: pid_t) {
        queue.async { self.withoutExtras.remove(pid) }
    }

    private func run(full: Bool) {
        // One scan running and one waiting is enough: the waiting one reads fresh state.
        guard inFlight < 2 else {
            owedFull = owedFull || full
            return
        }
        let full = full || owedFull
        owedFull = false
        inFlight += 1
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy != .prohibited || $0.bundleIdentifier == Self.menuBarAgent }
            .map { (pid: $0.processIdentifier, owner: $0.bundleIdentifier ?? $0.localizedName ?? "pid \($0.processIdentifier)") }
        // Our own settings window makes us the front app; the bars keep the menus last read.
        let front = NSWorkspace.shared.frontmostApplication.map(\.processIdentifier)
            .flatMap { $0 == ProcessInfo.processInfo.processIdentifier ? nil : $0 }
        queue.async {
            let result = self.scan(full: full, apps: apps, front: front)
            DispatchQueue.main.async {
                self.inFlight -= 1
                self.elements = result.elements
                self.frontBar = result.front
                self.menuBars = result.bars
                if result.snapshots != self.snapshots {
                    self.snapshots = result.snapshots
                    self.onChange?(result.snapshots)
                }
            }
        }
    }

    // MARK: On the queue

    private func scan(full: Bool, apps: [(pid: pid_t, owner: String)], front: pid_t?)
        -> (snapshots: [BarSnapshot], elements: [ItemID: AXUIElement], front: MenuBarRead?, bars: [UInt32: MenuBarRead])
    {
        var entries: [Found] = []
        var needFull = full || known.isEmpty
        if !needFull {
            let alive = Set(apps.map(\.pid))
            for entry in known {
                guard alive.contains(entry.found.raw.pid), let frame = axFrame(entry.found.element) else {
                    needFull = true
                    break
                }
                var found = entry.found
                found.raw.frame = frame
                entries.append(found)
            }
        }
        if needFull { entries = fullScan(apps) }

        let ids = Identity.assign(entries.map(\.raw), displays: displays)
        known = zip(ids, entries).map { Known(id: $0, found: $1) }
        let bar = front.map { MenuBarRead(pid: $0, titles: MenuReader.titles(pid: $0)) }
        // Titles the bar has no room for are zero wide; they stay in our menu but not in spans.
        let menus = bar?.titles.map(\.frame).filter { $0.width > 0 } ?? []
        if let read = Layout.readMenus(menus, displays: displays) {
            lastMenus[read.display] = read.spans
            lastBars[read.display] = bar
        }
        let snapshots = Layout.snapshots(items: known.map { (id: $0.id, raw: $0.found.raw) }, menus: menus,
                                         displays: displays, remembered: lastMenus)
        var elements: [ItemID: AXUIElement] = [:]
        for entry in known { elements[entry.id] = entry.found.press }
        return (snapshots, elements, bar, lastBars)
    }


    private func fullScan(_ apps: [(pid: pid_t, owner: String)]) -> [Found] {
        fullScans += 1
        // Apps without an extras bar are asked again once a minute, in case they add one.
        let recheck = fullScans % 6 == 0
        withoutExtras.formIntersection(apps.map(\.pid))
        var out: [Found] = []
        for app in apps where recheck || !withoutExtras.contains(app.pid) {
            let element = AXUIElementCreateApplication(app.pid)
            // One slow app must not hold up the bar (research 005 E).
            AXUIElementSetMessagingTimeout(element, 0.25)
            guard let extras = axElement(element, "AXExtrasMenuBar") else {
                withoutExtras.insert(app.pid)
                continue
            }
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
