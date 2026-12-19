// The dock (docs/DOCK.md): one capsule at the foot of every display, with the pinned apps, the running ones and the Trash,
// beside the bar's `Surface` and never tied to it. The app runs one while the switch `dock` is on, and `--dock` one alone
// (`DockAlone`).
//
// A click opens, brings forward or hides; the tile under the pointer lifts; a right click opens the tile's menu; tiles are
// dragged along, in and off; files dropped on a tile open in its app or go to the Trash, and an app dropped between tiles is
// pinned. It hides over a full-screen app, and with `hides` until the pointer reaches the bottom edge; ⌃⌥⌘D puts it away or
// holds it up. Taking the real Dock, it hides the macOS Dock while it runs and puts it back as it was when it stops, or leaves
// it as it is if something else hid it; a run that ended without stopping leaves it hidden until the next start.

import AppKit
import BarModel
import Engine
import SwiftUI

@MainActor
final class DockController {
    private let defaults: UserDefaults
    /// The pinned list is `dockItems`; else it lives in memory.
    private let keepsList: Bool
    /// Prints counts as things change, never names.
    private let talks: Bool
    // Full screen comes with the desktop changing; the slow reading is for what nothing announces.
    private let watch = DockWatch(), desktops = DesktopsWatch(every: 30)
    private var docks: [UInt32: DockWindow] = [:]
    private var looks: [String: (name: String, icon: NSImage)] = [:]
    private var said = "", saidShown = ""
    /// What is pinned: stored, or from the macOS Dock's at the first reading, then ours. The first copy is stored at once,
    /// unless it is empty, so that the next start tries again.
    private var items: [DockItem]? {
        didSet {
            guard keepsList, let items, items != oldValue, oldValue != nil || !items.isEmpty else { return }
            defaults.set(DockList.data(items), forKey: "dockItems")
        }
    }
    private var running: [RunningApp] = []
    private var tiles: [DockTile] = []
    private var hiding = DockHiding(hides: false)
    private var desktopTiles: [DesktopTile] = []
    private var registered: Hotkey?
    private var pointerMonitors: [Any] = []
    private var clickMonitors: [Any] = []
    private var screens: NSObjectProtocol?
    /// Any app quitting, a dock app without a tile of its own included: while the real Dock is used as it was found, hidden by
    /// another dock app, that app may have shown it again (plan, Question 15). The list of running apps, not NSWorkspace's
    /// notification, which isn't posted for an app without a Dock icon of its own (`LSUIElement`), as a dock app is.
    private var quits: NSKeyValueObservation?
    /// A menu of ours is open, or a tile is held: a hiding dock stays up.
    private var busy = false
    /// The tile being dragged, on which display, and from its middle to where it was pressed. By its id: the tiles can
    /// change while it is held.
    private var held: (display: UInt32, id: String, grab: CGVector)?
    /// From Finder's Empty Trash: enabled, it is full. Read every 10 s and after a change of ours (plan, Question 8).
    private var trashFull = false
    private var trashTimer: Timer?
    /// Between `start` and `stop`.
    private var started = false
    /// Asked to hide the macOS Dock.
    private var takesRealDock = false
    /// The macOS Dock's settings as they were, while this run has it hidden.
    private var kept: DockSystem?
    /// No display to draw on, for a while: then the real Dock comes back.
    private var bringingBack: DispatchWorkItem?

    /// How long the pointer stays at the edge before the dock comes up, and away before it goes: starting values, tuned once
    /// on the real screen (plan, Task 12).
    private static let showAfter = 0.15, hideAfter = 0.5

    var theme: Theme { didSet { if theme != oldValue { place() } } }
    var size: CGFloat = Dock.startSize { didSet { if size != oldValue { place() } } }
    /// Hidden until the edge. A change starts the hiding afresh: a dock put away by the hotkey isn't left away.
    var hides = false {
        didSet {
            guard hides != oldValue else { return }
            hiding = DockHiding(hides: hides)
            follow(now: true)
        }
    }
    /// The room a display's dock takes changed (`room(on:)`).
    var onRoom: () -> Void = {}
    /// A click on the dock, or a choice in its menu, brought an app forward: the bar's panels close (plan, Question 16).
    var onBringsForward: () -> Void = {}
    /// Each display's capsule top, as last told: all that `Dock.clear` uses, so that a tile more or less moves nothing.
    private var rooms: [UInt32: CGFloat] = [:]
    /// What `start` found of the real Dock. Nil until it starts, and without taking it.
    private(set) var realDock: DockTaking?
    /// The key that puts it away and brings it back, set by `use`.
    private(set) var hotkey = DockHotkey.start
    /// Another app had `hotkey` when it started.
    private(set) var hotkeyTaken = false

    init(defaults: UserDefaults, keepsList: Bool, talks: Bool) {
        self.defaults = defaults
        self.keepsList = keepsList
        self.talks = talks
        theme = defaults.theme
        if keepsList, let stored = defaults.data(forKey: "dockItems") { items = DockList.read(stored) }
    }

    func start(takingRealDock: Bool) {
        guard !started else { return }
        started = true
        takesRealDock = takingRealDock
        if takingRealDock {
            takeRealDock()
        } else if Self.putBackLeftover(defaults) {
            print("the macOS Dock was left hidden by an earlier run; it is back")
        }
        watch.onChange = { [weak self] pinned, running in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.items == nil { self.items = pinned.map(DockItem.app) }
                self.running = running
                self.place()
            }
        }
        desktops.onChange = { [weak self] tiles in
            MainActor.assumeIsolated {
                self?.desktopTiles = tiles
                self?.follow(now: true)
            }
        }
        screens = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.place() }
        }
        quits = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, change in
            guard change.kind == .removal else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.appQuit() } }
        }
        registered = register(hotkey)
        hotkeyTaken = registered == nil
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        clickMonitors = [
            // Other apps' presses.
            NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in MainActor.assumeIsolated { self?.clickedElsewhere() } },
            // Ours, on the bar, its panels or the widgets; not on the dock.
            NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
                if event.window?.level.rawValue != Tile.dock { MainActor.assumeIsolated { self?.clickedElsewhere() } }
                return event
            },
        ].compactMap { $0 }
        watch.start()
        desktops.start()
        readTrash()
        trashTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.readTrash() } }
    }

    /// Puts the real Dock back if this run hid it, and closes the windows.
    func stop() {
        guard started else { return }
        started = false
        takesRealDock = false
        bringingBack?.cancel()
        bringingBack = nil
        giveBackRealDock()
        realDock = nil
        watch.stop()
        desktops.stop()
        if let screens { NotificationCenter.default.removeObserver(screens) }
        quits?.invalidate()
        (screens, quits) = (nil, nil)
        registered = nil
        (clickMonitors + pointerMonitors).forEach(NSEvent.removeMonitor)
        (clickMonitors, pointerMonitors) = ([], [])
        trashTimer?.invalidate()
        trashTimer = nil
        for dock in docks.values { dock.tile.hide() }
        docks = [:]
        (said, saidShown) = ("", "")
        tellRoom()
    }

    /// The display's layout while its dock is up and always shown: what the Timeline and the music card keep clear of. Nil
    /// while it hides until the edge, is put away, or stands aside for a full-screen app; there they reach the bottom, as
    /// other windows do.
    func room(on display: UInt32) -> DockLayout? {
        guard started, !hides, !hiding.putAway, !fullScreen(on: display) else { return nil }
        return docks[display]?.model.layout
    }

    private func tellRoom() {
        let now = Dictionary(uniqueKeysWithValues: docks.keys.compactMap { id in room(on: id).map { (id, $0.capsule.minY) } })
        guard now != rooms else { return }
        rooms = now
        onRoom()
    }

    /// The hotkey in place of the one now. False when another app has it: the one now stays.
    @discardableResult func use(_ hotkey: DockHotkey) -> Bool {
        guard started else {
            self.hotkey = hotkey
            return true
        }
        // Ours already, whatever this keyboard calls the key: macOS would refuse it a second time.
        if hotkey.key == self.hotkey.key, hotkey.modifiers == self.hotkey.modifiers, registered != nil {
            self.hotkey = hotkey
            return true
        }
        guard let new = register(hotkey) else { return false }
        // The new one first: the old one goes when it is let go.
        registered = new
        self.hotkey = hotkey
        hotkeyTaken = false
        return true
    }

    /// The macOS Dock's apps that are missing, added at the end; nothing removed or reordered. How many were added.
    @discardableResult func copyMacOSApps() -> Int {
        guard let list = items else { return 0 }
        let next = DockList.adding(DockWatch.macOSApps(), to: list)
        items = next
        place()
        return next.count - list.count
    }

    private func register(_ hotkey: DockHotkey) -> Hotkey? {
        Hotkey(hotkey) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.hiding.hotkey(fullScreen: self.underPointer().map(self.fullScreen) ?? false)
                self.follow(now: true)
            }
        }
    }

    /// A Dock left hidden by a run that ended without stopping: put back. Whether there was one.
    @discardableResult static func putBackLeftover(_ defaults: UserDefaults) -> Bool {
        guard let earlier = defaults.dockSystem else { return false }
        putBack(earlier, defaults)
        return true
    }

    // MARK: The real Dock

    private func takeRealDock() {
        let taking = DockSettings.turningOn(found: DockSystemStore.read(now: Date().timeIntervalSince1970), kept: defaults.dockSystem)
        realDock = taking
        switch taking {
        case let .take(keep, write):
            // Kept before anything is written, so that a crash leaves it to be put back.
            defaults.dockSystem = keep
            defaults.synchronize()
            DockSystemStore.apply(write)
            kept = keep
            print("the macOS Dock is hidden")
        case .carryOn:
            kept = defaults.dockSystem
            print("the macOS Dock was hidden by an earlier run; carrying on")
        case .asItIs:
            print("the macOS Dock was hidden already; leaving it as it is")
        }
    }

    /// The other dock app may leave the Dock hidden when it quits, or show it again, at once or after its own restart of the
    /// Dock (research/023 A saw both): read again after 1 s and 3 s, and take it if it shows.
    private func appQuit() {
        guard takesRealDock, realDock == .asItIs else { return }
        for wait in [1.0, 3.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.started, self.takesRealDock, self.realDock == .asItIs else { return }
                    let found = DockSystemStore.read(now: Date().timeIntervalSince1970)
                    if case .take = DockSettings.turningOn(found: found, kept: self.defaults.dockSystem) { self.takeRealDock() }
                }
            }
        }
    }

    private func giveBackRealDock() {
        guard let kept else { return }
        self.kept = nil
        Self.putBack(kept, defaults)
        print("the macOS Dock is back")
    }

    private static func putBack(_ kept: DockSystem, _ defaults: UserDefaults) {
        DockSystemStore.apply(DockSettings.puttingBack(kept))
        defaults.dockSystem = nil
        defaults.synchronize()
    }

    /// With no display to draw on for 3 s, the real Dock comes back; with one again, it is taken again. The wait lets a
    /// display that is only rearranged pass without restarting the real Dock.
    private func followDisplays(_ count: Int) {
        guard takesRealDock else { return }
        if count > 0 {
            bringingBack?.cancel()
            bringingBack = nil
            if realDock == nil { takeRealDock() }
        } else if bringingBack == nil, realDock != nil {
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.started, NSScreen.screens.isEmpty else { return }
                    self.bringingBack = nil
                    self.giveBackRealDock()
                    self.realDock = nil
                }
            }
            bringingBack = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
        }
    }

    // MARK: Drawing

    /// Off the main thread, and then, if it changed, drawn.
    private func readTrash(after wait: TimeInterval = 0) {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + wait) { [weak self] in
            let full = DockWatch.trashFull() ?? false
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.started, full != self.trashFull else { return }
                    self.trashFull = full
                    self.say("the Trash looks \(full ? "full" : "empty")")
                    self.place()
                }
            }
        }
    }

    private func say(_ line: String) {
        if talks { print(line) }
    }

    private func place() {
        guard started, let items else { return }
        tiles = Dock.tiles(items: items, running: running)
        let shown = tiles.map(show)
        let displays = Geometry.displays(barWindows: WindowWatch.read().state.bars, previous: [])
        followDisplays(displays.count)
        for (id, dock) in docks where !displays.contains(where: { $0.id == id }) {
            dock.tile.hide()
            docks[id] = nil
        }
        var sizes: [Int] = []
        for display in displays {
            let layout = Dock.layout(tiles: shown.count, size: size, on: display)
            let measures = theme.dock(icon: layout.icon, height: layout.capsule.height)
            // Room above for the lifted tile and its name, or a tile held off the dock; at the sides for the name of a tile at
            // either end; and below down to the edge, out of which the capsule slides when it hides. Clicks go through where
            // nothing is drawn.
            let above = max(measures.above, layout.icon * 2.5)
            let side = DockName.widest / 2, top = layout.capsule.minY - above
            let left = max(layout.capsule.minX - side, display.frame.minX), right = min(layout.capsule.maxX + side, display.frame.maxX)
            let frame = CGRect(x: left, y: top, width: right - left, height: display.frame.maxY - top)
            let place = CGRect(origin: CGPoint(x: layout.capsule.minX - left, y: above), size: layout.capsule.size)
            let dock = docks[display.id] ?? DockWindow(display.id, owner: self)
            let new = docks[display.id] == nil
            docks[display.id] = dock
            dock.display = display
            dock.model.theme = theme
            dock.model.layout = layout
            dock.model.shown = shown
            dock.model.place = place
            dock.model.slide = frame.height - place.minY
            dock.model.scroll = min(dock.model.scroll, layout.overflow)
            dock.events.capsule = place
            // A wheel's line moves one tile along.
            dock.events.line = layout.tiles.count > 1 ? layout.tiles[1].minX - layout.tiles[0].minX : layout.icon
            if new { dock.set(wanted(display.id), animated: false) }
            dock.tile.move(to: frame, animated: dock.tile.isVisible)
            dock.tile.show()
            sizes.append(Int(layout.icon))
        }
        let apps = tiles.filter { if case .app = $0.what { true } else { false } }
        let line = "\(tiles.count) tiles: \(apps.filter(\.pinned).count) pinned, \(apps.filter(\.running).count) running, \(apps.filter(\.opening).count) opening; "
            + "\(displays.count) displays, icons \(sizes.map(String.init).joined(separator: " and "))"
        if line != said { say(line) }
        said = line
        // With the pointer's waits: an app that opens or quits doesn't cut them short.
        follow(now: false)
    }

    private func show(_ tile: DockTile) -> DockShown {
        switch tile.what {
        case let .app(app):
            if looks[app] == nil, let look = DockWatch.look(app) { looks[app] = look }
            // A picture of its own, from Change Icon, in place of its icon.
            let own = pinned(app)?.icon.flatMap(NSImage.init(data:))
            return DockShown(tile: tile, icon: own ?? looks[app]?.icon, name: looks[app]?.name ?? app)
        case .item: return DockShown(tile: tile, icon: NSWorkspace.shared.icon(for: .folder), name: "Folder")
        case .trash: return DockShown(tile: tile, icon: NSImage(named: trashFull ? NSImage.trashFullName : NSImage.trashEmptyName), name: "Trash")
        }
    }

    // MARK: Hiding

    /// A full-screen app's desktop has no number (the Workspaces widget's reading).
    private func fullScreen(on id: UInt32) -> Bool {
        DesktopsWatch.tiles(desktopTiles, on: id).contains { $0.showing && $0.desktop.number == nil }
    }

    private func wanted(_ id: UInt32) -> Bool {
        hiding.shows(fullScreen: fullScreen(on: id), pointer: docks[id]?.pointer ?? .away, busy: busy)
    }

    private func pointer() -> CGPoint {
        Geometry.global(NSRect(origin: NSEvent.mouseLocation, size: .zero)).origin
    }

    private func underPointer() -> UInt32? {
        let point = pointer()
        return docks.first { $0.value.display.frame.contains(point) }?.key
    }

    private func clickedElsewhere() {
        hiding.clickedElsewhere()
        follow(now: false)
    }

    /// Brings each display's dock where it should be: at once, or after the pointer's wait.
    private func follow(now: Bool) {
        guard started else { return }
        // The pointer is watched only while some display hides now.
        let watching = docks.keys.contains { hiding.hides || fullScreen(on: $0) }
        if watching, pointerMonitors.isEmpty {
            pointerMonitors = [
                NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in MainActor.assumeIsolated { self?.pointerMoved() } },
                NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
                    MainActor.assumeIsolated { self?.pointerMoved() }
                    return event
                },
            ].compactMap { $0 }
            readPointer()
        } else if !watching, !pointerMonitors.isEmpty {
            pointerMonitors.forEach(NSEvent.removeMonitor)
            pointerMonitors = []
        }
        for (id, dock) in docks {
            let shows = wanted(id)
            dock.aim(shows, after: now ? 0 : shows ? Self.showAfter : Self.hideAfter)
        }
        tellRoom()
    }

    /// Whether anything changed.
    @discardableResult private func readPointer() -> Bool {
        let point = pointer()
        var changed = false
        for dock in docks.values {
            guard let layout = dock.model.layout else { continue }
            let lift = dock.model.theme.dock(icon: layout.icon, height: layout.capsule.height).lift
            let pointer = Dock.pointer(at: point, in: layout, on: dock.display, shown: dock.shown, reach: lift)
            if pointer != dock.pointer {
                dock.pointer = pointer
                changed = true
            }
        }
        return changed
    }

    private func pointerMoved() {
        if readPointer() { follow(now: false) }
    }

    fileprivate func tellShown() {
        let line = "shown on \(docks.values.filter(\.shown).count) of \(docks.count) displays"
        if line != saidShown { say(line) }
        saidShown = line
    }

    // MARK: The pointer on the dock

    /// The tile at a point in the capsule's coordinates. The lifted tile counts up to its top.
    private func tile(at point: CGPoint, on id: UInt32) -> Int? {
        guard let dock = docks[id], dock.shown, let layout = dock.model.layout else { return nil }
        let lift = dock.model.theme.dock(icon: layout.icon, height: layout.capsule.height).lift
        guard point.y >= -lift, point.y < layout.capsule.height, point.x >= 0, point.x < layout.capsule.width else { return nil }
        return Dock.tile(at: point.x, in: layout, scroll: dock.model.scroll)
    }

    fileprivate func moved(_ point: CGPoint?, on id: UInt32) {
        guard let model = docks[id]?.model else { return }
        let index = point.flatMap { tile(at: $0, on: id) }
        let lifted = index.flatMap { model.shown.indices.contains($0) ? model.shown[$0].id : nil }
        if model.lifted != lifted { model.lifted = lifted }
    }

    fileprivate func clicked(_ point: CGPoint, on id: UInt32) {
        guard let index = tile(at: point, on: id), tiles.indices.contains(index) else { return }
        let said: String, action = Dock.click(tiles[index])
        if action.bringsForward { onBringsForward() }
        switch action {
        case let .open(app): DockActions.open(app); said = "open"
        case let .hide(app): DockActions.hide(app); said = "hide"
        case .openTrash: DockActions.openTrash(); said = "open the Trash"
        case .nothing: said = "nothing"
        }
        say("tile \(index + 1) of \(tiles.count): \(said)")
    }

    // MARK: The menu

    private func pinned(_ app: String) -> DockItem? {
        items?.first { $0.kind == .app && $0.app == app }
    }

    /// The entries of an app's own menus that New Window, Open Recent and Empty Trash stand for, read now: an app that
    /// doesn't answer holds the menu up 0.65 s at most (MenuReader's limits).
    private func entries(for tile: DockTile) -> [DockMenuRow: AXUIElement] {
        var found: [DockMenuRow: AXUIElement] = [:]
        func read(_ app: String, title: Int, _ rows: [(DockMenuRow, ([MenuEntry]) -> Int?)]) {
            guard let process = DockActions.process(app) else { return }
            let titles = MenuReader.titles(pid: process)
            guard titles.indices.contains(title) else { return }
            let entries = MenuReader.entries(under: titles[title].element)
            for (row, find) in rows { if let index = find(entries.map(\.entry)) { found[row] = entries[index].element } }
        }
        switch tile.what {
        // The Apple menu first, then the app's own, then File.
        case let .app(app) where tile.running: read(app, title: 2, [(.newWindow, DockMenu.newWindow), (.openRecent, DockMenu.openRecent)])
        case .trash: read("com.apple.finder", title: 1, [(.emptyTrash, DockMenu.emptyTrash)])
        default: break
        }
        return found
    }

    fileprivate func menu(_ point: CGPoint, on id: UInt32) {
        guard let index = tile(at: point, on: id), tiles.indices.contains(index), let dock = docks[id], let layout = dock.model.layout else { return }
        let tile = tiles[index], entries = entries(for: tile)
        var app: String?
        if case let .app(one) = tile.what { app = one }
        var rows = DockMenu.rows(for: tile, hasIcon: app.flatMap(pinned)?.icon != nil, newWindow: entries[.newWindow] != nil, openRecent: entries[.openRecent] != nil)
        // Without Finder's menus there is nothing to empty the Trash with.
        if entries[.emptyTrash] == nil, let last = rows.lastIndex(of: .emptyTrash) { rows.removeSubrange((last - 1)...) }
        guard !rows.isEmpty else { return }
        let menu = DockMenus(rows: rows, entries: entries) { [weak self] row, entry in
            MainActor.assumeIsolated { self?.chose(row, entry, tile: tile, index: index) }
        }
        // Above the tile, its left edge at the tile's.
        let square = layout.tiles[index].offsetBy(dx: layout.capsule.minX - dock.model.scroll, dy: layout.capsule.minY)
        let lift = dock.model.theme.dock(icon: layout.icon, height: layout.capsule.height).lift
        let corner = CGPoint(x: square.minX, y: layout.capsule.minY - lift - 6 - menu.height)
        busy = true
        follow(now: true)
        menu.popUp(at: Geometry.appKit(CGRect(origin: corner, size: .zero)).origin)
        busy = false
        dock.model.lifted = nil
        follow(now: false)
    }

    private func chose(_ row: DockMenuRow, _ entry: AXUIElement?, tile: DockTile, index: Int) {
        var app = ""
        if case let .app(one) = tile.what { app = one }
        switch row {
        case .newWindow, .openRecent:
            if let entry { DockActions.press(entry, bringingForward: app) }
            onBringsForward()
        case .keep, .remove, .originalIcon:
            guard let list = items else { return }
            items = switch row {
            case .keep: DockList.pinning(app, at: nil, in: list)
            case .remove: DockList.unpinning(app, in: list)
            default: DockList.settingIcon(nil, for: app, in: list)
            }
            place()
        case .changeIcon:
            // After the menu has closed: the panel takes the focus. From the run loop, not the main queue, which the panel
            // would hold up, and with it Ctrl-C and the timers.
            RunLoop.main.perform(inModes: [.default]) { [weak self] in MainActor.assumeIsolated { self?.chooseIcon(for: app) } }
        case .showInFinder:
            DockActions.showInFinder(app)
            onBringsForward()
        case .open:
            if case .trash = tile.what { DockActions.openTrash() } else { DockActions.open(app) }
            onBringsForward()
        case .hide: DockActions.hide(app)
        case .quit, .forceQuit: DockActions.quit(app, force: row == .forceQuit)
        case .emptyTrash:
            // Finder in front, so that its question shows.
            if let entry { DockActions.press(entry, bringingForward: "com.apple.finder") }
            readTrash(after: 5)
        }
        say("tile \(index + 1) of \(tiles.count): \(row)")
    }

    /// A picture of the person's choosing, kept as a PNG 128 px square.
    private func chooseIcon(for app: String) {
        let previous = NSWorkspace.shared.frontmostApplication
        let policy = NSApp.activationPolicy()
        // A background-only process can't show a panel, and a plain `activate()` waits for the front app to give way.
        NSApp.setActivationPolicy(.accessory)
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Choose a picture for this app's tile."
        let answer = panel.runModal()
        if let previous, previous != .current, !previous.isTerminated {
            NSApp.yieldActivation(to: previous)
            previous.activate(from: .current)
        }
        NSApp.setActivationPolicy(policy)
        guard answer == .OK, let url = panel.url, let image = NSImage(contentsOf: url), let png = Self.png(image, side: 128), let list = items else { return }
        items = DockList.settingIcon(png, for: app, in: list)
        place()
    }

    private static func png(_ image: NSImage, side: Int) -> Data? {
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:])
    }

    // MARK: Dragging and drops

    fileprivate func dragged(from: CGPoint, at point: CGPoint, on id: UInt32) {
        guard let dock = docks[id], let layout = dock.model.layout else { return }
        if held == nil {
            // Only apps move: the Trash and folders stay.
            guard let index = tile(at: from, on: id), tiles.indices.contains(index), case .app = tiles[index].what else { return }
            // Held where it was pressed, not by its middle.
            let square = layout.tiles[index].offsetBy(dx: -dock.model.scroll, dy: 0)
            held = (id, tiles[index].id, CGVector(dx: square.midX - from.x, dy: square.midY - from.y))
            busy = true
            dock.model.lifted = nil
        }
        guard let held, held.display == id else { return }
        let middle = CGPoint(x: point.x + held.grab.dx, y: point.y + held.grab.dy)
        dock.model.drag = DockDrag(id: held.id, at: middle, slot: Dock.slot(at: middle, in: layout, scroll: dock.model.scroll))
    }

    fileprivate func letGo(at point: CGPoint, on id: UInt32) {
        guard let held, held.display == id else { return }
        self.held = nil
        busy = false
        guard let dock = docks[id] else { return }
        dock.model.drag = nil
        // Gone meanwhile: nothing to move.
        guard let layout = dock.model.layout, let list = items, let from = tiles.firstIndex(where: { $0.id == held.id }) else { return }
        let slot = Dock.slot(at: CGPoint(x: point.x + held.grab.dx, y: point.y + held.grab.dy), in: layout, scroll: dock.model.scroll)
        items = Dock.dragged(from, to: slot, tiles: tiles, items: list)
        say("tile \(from + 1) of \(tiles.count): \(slot.map { "let go at \($0)" } ?? "off the dock")")
        place()
        follow(now: false)
    }

    private enum Drop { case open(Int, String), trash(Int), pin(Int) }

    /// What files let go at a point would do: on the Trash they go to it; apps between tiles are pinned there, and on an
    /// app's tile do nothing, kept for folders; others on an app's tile open in it.
    private func drop(_ files: [URL], at point: CGPoint, on id: UInt32) -> Drop? {
        guard !files.isEmpty, let dock = docks[id], let layout = dock.model.layout else { return nil }
        let index = tile(at: point, on: id).flatMap { tiles.indices.contains($0) ? $0 : nil }
        if let index, case .trash = tiles[index].what { return .trash(index) }
        if files.allSatisfy({ $0.pathExtension == "app" }) {
            guard point.y >= 0, point.y < layout.capsule.height, Dock.between(point.x, in: layout, scroll: dock.model.scroll),
                  let slot = Dock.slot(at: point, in: layout, scroll: dock.model.scroll) else { return nil }
            return .pin(slot)
        }
        guard let index, case let .app(app) = tiles[index].what else { return nil }
        return .open(index, app)
    }

    fileprivate func filesOver(_ files: [URL], at point: CGPoint?, on id: UInt32) -> NSDragOperation {
        guard let model = docks[id]?.model else { return [] }
        let drop = point.flatMap { drop(files, at: $0, on: id) }
        // The tile they would go to lifts.
        var lifted: String?, operation: NSDragOperation = []
        switch drop {
        case let .open(index, _): (lifted, operation) = (model.shown[index].id, .copy)
        case let .trash(index): (lifted, operation) = (model.shown[index].id, .move)
        case .pin: operation = .link
        case nil: break
        }
        if model.lifted != lifted { model.lifted = lifted }
        return operation
    }

    fileprivate func filesDropped(_ files: [URL], at point: CGPoint, on id: UInt32) -> Bool {
        docks[id]?.model.lifted = nil
        guard let drop = drop(files, at: point, on: id) else { return false }
        switch drop {
        case let .open(index, app):
            DockActions.open(files, with: app)
            say("drop: \(files.count) files on tile \(index + 1) of \(tiles.count): open")
        case let .trash(index):
            DockActions.trash(files)
            say("drop: \(files.count) files on tile \(index + 1) of \(tiles.count): to the Trash")
            readTrash(after: 1)
        case let .pin(slot):
            guard let list = items else { return false }
            items = Dock.dropping(files.map { Bundle(url: $0)?.bundleIdentifier ?? $0.path }, at: slot, tiles: tiles, items: list)
            say("drop: \(files.count) apps at \(slot): pinned")
            place()
        }
        return true
    }

    fileprivate func scrolled(_ along: CGFloat, on id: UInt32) {
        guard let model = docks[id]?.model, let layout = model.layout, layout.overflow > 0 else { return }
        model.scroll = min(max(model.scroll + along, 0), layout.overflow)
    }
}

/// One display's dock: its window, what it shows, and whether it is up.
@MainActor
private final class DockWindow {
    let tile: Tile, model = DockModel(), events: DockEvents
    var display = DisplayInfo(id: 0, frame: .zero, barHeight: 0)
    var pointer = DockPointer.away
    /// Up, or on its way up.
    private(set) var shown = true
    /// A change waiting for the pointer's wait to end.
    private var aim: (shows: Bool, work: DispatchWorkItem)?
    private weak var owner: DockController?

    init(_ id: UInt32, owner: DockController) {
        self.owner = owner
        // The real Dock's level: over ordinary windows, under the bar's (research/023 B). Clicks beside what is drawn go through.
        tile = Tile(level: Tile.dock, clickThrough: nil)
        let hosting = HostingView(rootView: DockHost(model: model))
        // The window's size is ours to set.
        hosting.sizingOptions = []
        events = DockEvents(hosting)
        events.onMove = { [weak owner] point in MainActor.assumeIsolated { owner?.moved(point, on: id) } }
        events.onClick = { [weak owner] point in MainActor.assumeIsolated { owner?.clicked(point, on: id) } }
        events.onScroll = { [weak owner] along in MainActor.assumeIsolated { owner?.scrolled(along, on: id) } }
        events.onMenu = { [weak owner] point in MainActor.assumeIsolated { owner?.menu(point, on: id) } }
        events.onDrag = { [weak owner] from, point in MainActor.assumeIsolated { owner?.dragged(from: from, at: point, on: id) } }
        events.onLetGo = { [weak owner] _, point in MainActor.assumeIsolated { owner?.letGo(at: point, on: id) } }
        events.onFilesOver = { [weak owner] files, point in MainActor.assumeIsolated { owner?.filesOver(files, at: point, on: id) ?? [] } }
        events.onFiles = { [weak owner] files, point in MainActor.assumeIsolated { owner?.filesDropped(files, at: point, on: id) ?? false } }
        tile.contentView = events
    }

    /// Up or down after `wait`, unless it turns back meanwhile.
    func aim(_ shows: Bool, after wait: TimeInterval) {
        guard shows != shown else {
            aim?.work.cancel()
            aim = nil
            return
        }
        if let aim, aim.shows == shows, wait > 0 { return }
        aim?.work.cancel()
        aim = nil
        guard wait > 0 else { return set(shows) }
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.set(shows) } }
        aim = (shows, work)
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }

    func set(_ shows: Bool, animated: Bool = true) {
        aim = nil
        shown = shows
        if !shows { model.lifted = nil }
        var transaction = Transaction(animation: animated ? Motion.spring : nil)
        transaction.disablesAnimations = !animated
        withTransaction(transaction) { model.hidden = !shows }
        owner?.tellShown()
    }
}

/// What one display's dock shows, so that a change moves rather than jumps.
private final class DockModel: ObservableObject {
    @Published var theme = Theme.classic
    /// None until the first reading.
    @Published var layout: DockLayout?
    @Published var shown: [DockShown] = []
    /// Where the capsule is in the window, from its top left.
    @Published var place: CGRect = .zero
    @Published var lifted: String?
    @Published var scroll: CGFloat = 0
    @Published var drag: DockDrag?
    /// Slid down out of the window, by `slide`.
    @Published var hidden = false
    @Published var slide: CGFloat = 0
}

private struct DockHost: View {
    @ObservedObject var model: DockModel

    var body: some View {
        if let layout = model.layout {
            DockView(theme: model.theme, layout: layout, shown: model.shown, lifted: model.lifted, scroll: model.scroll, drag: model.drag)
                .offset(x: model.place.minX, y: model.place.minY + (model.hidden ? model.slide : 0))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

extension UserDefaults {
    /// JSON under `dockSystem`, while a dock of ours has the real one hidden.
    var dockSystem: DockSystem? {
        get { data(forKey: "dockSystem").flatMap { try? JSONDecoder().decode(DockSystem.self, from: $0) } }
        set { set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "dockSystem") }
    }
}
