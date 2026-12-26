// Follows the desktops for the Workspaces widget, and switches between them (research/015). All
// of it is official: macOS's settings file for desktops, the window list, and the person's own
// keyboard shortcuts, which are read and pressed but never changed.

import AppKit
import BarModel

public final class DesktopsWatch {
    /// Called on the main thread when what the tiles show changes.
    public var onChange: ([DesktopTile]) -> Void = { _ in }
    /// There is no shortcut that leads to the desktop asked for.
    public var onStuck: () -> Void = {}
    public private(set) var tiles: [DesktopTile] = []
    /// Off to try going one desktop at a time while the direct shortcuts are on.
    public var usesNumbers = true

    private let queue = DispatchQueue(label: "meniscus.desktops", qos: .userInitiated)
    /// Owned by `queue`.
    private var state = DesktopsState()
    private var regular = Kept<pid_t, Bool>()
    private var again: DispatchWorkItem?

    private var timer: Timer?
    private let interval: TimeInterval
    private var moved: DispatchWorkItem?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var target: (id: Int, presses: Int, since: Date)?

    /// `interval`: how often to look for what nothing announces.
    public init(every interval: TimeInterval = 3) {
        self.interval = interval
    }

    // MARK: Following

    public func start() {
        guard observers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        func listen(_ centre: NotificationCenter, _ name: Notification.Name, _ body: @escaping () -> Void) {
            observers.append((centre, centre.addObserver(forName: name, object: nil, queue: .main) { _ in body() }))
        }
        listen(workspace, NSWorkspace.activeSpaceDidChangeNotification) { [weak self] in
            // The file follows some seconds later.
            self?.read(after: [0, 0.4, 2, 4, 7])
        }
        observers.append((workspace, workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            // One that takes the front may have a place in the Dock from now on.
            let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            self?.queue.async { if let pid { self?.regular.forget(pid) } }
            self?.read(after: [0.1, 0.8])
        }))
        for name in [NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didHideApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification] {
            listen(workspace, name) { [weak self] in self?.read(after: [0.1, 0.8]) }
        }
        listen(.default, NSApplication.didChangeScreenParametersNotification) { [weak self] in self?.read(after: [0.2, 2, 5]) }
        listen(workspace, NSWorkspace.screensDidSleepNotification) { [weak self] in self?.tick(false) }
        listen(workspace, NSWorkspace.screensDidWakeNotification) { [weak self] in
            self?.tick(true)
            self?.read(after: [0, 2])
        }
        tick(true)
        read(after: [0])
    }

    public func stop() {
        tick(false)
        moved?.cancel()
        moved = nil
        for (centre, observer) in observers { centre.removeObserver(observer) }
        observers = []
        target = nil
        // So that the first reading after another start is told.
        tiles = []
    }

    /// Mission Control closed, where desktops are added and removed and windows put on others.
    public func desktopsMayHaveChanged() {
        if timer != nil { read(after: [0, 2, 4, 7]) }
    }

    /// A window opened, closed or moved. While one is dragged it comes without a pause, so one reading a second does.
    public func windowsMoved() {
        guard moved == nil, timer != nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.moved = nil
            self?.read(after: [0])
        }
        moved = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    /// For what nothing announces: a window closed on a desktop that isn't showing, and everything where no one
    /// calls `windowsMoved` and `desktopsMayHaveChanged`.
    private func tick(_ on: Bool) {
        timer?.invalidate()
        timer = nil
        guard on else { return }
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.read(after: [0]) }
        timer.tolerance = interval / 6
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func read(after delays: [TimeInterval]) {
        for delay in delays { queue.asyncAfter(deadline: .now() + delay) { [weak self] in self?.read() } }
    }

    /// One reading, for a look without following.
    public func readOnce() -> [DesktopTile] {
        queue.sync {
            _ = look()
            return state.tiles
        }
    }

    private func read() {
        let changed = look()
        if !state.settled { readAgain() }
        let tiles = state.tiles
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.observers.isEmpty else { return }
            if changed || tiles != self.tiles {
                self.tiles = tiles
                self.onChange(tiles)
            }
            self.carryOn()
        }
    }

    /// Once the windows may have come to rest.
    private func readAgain() {
        again?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.read() }
        again = work
        queue.asyncAfter(deadline: .now() + DesktopsState.still + 0.05, execute: work)
    }

    /// Reads the file and the windows into `state`. Whether the tiles changed.
    private func look() -> Bool {
        let file = Self.file()
        let windows = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        let desktop = Int(CGWindowLevelForKey(.desktopWindow))
        let displays = Self.displays().map { (name: Self.name(of: $0, in: file.desktops) ?? "", frame: CGDisplayBounds($0)) }
        var all: [DesktopWindow] = [], onScreen: Set<Int> = []
        // A full-screen app's desktop is there as long as its window, whatever kind of app it is.
        let filling = Set(file.desktops.filter { $0.number == nil }.flatMap { file.windows[$0.id] ?? [] })
        regular.keep(only: Set(windows.compactMap { $0[kCGWindowOwnerPID as String] as? pid_t }))
        for window in windows {
            guard let id = window[kCGWindowNumber as String] as? Int, let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                  let layer = window[kCGWindowLayer as String] as? Int else { continue }
            if window[kCGWindowIsOnscreen as String] as? Bool == true { onScreen.insert(id) }
            guard let bounds = window[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) else { continue }
            var display: String {
                let middle = CGPoint(x: frame.midX, y: frame.midY)
                return displays.min { Self.distance(middle, $0.frame) < Self.distance(middle, $1.frame) }?.name ?? "Main"
            }
            if layer < desktop {
                all.append(DesktopWindow(id: id, app: pid, ordinary: false, behind: true, display: display, frame: frame))
            } else if layer == 0, pid != getpid(), window[kCGWindowAlpha as String] as? Double ?? 1 > 0,
                      // Stage Manager shrinks the windows in its strip to some 66 × 82 points. Apps also keep
                      // windows as high as the menu bar, which are no content.
                      frame.width >= 40, frame.height >= 40, isRegular(pid) {
                all.append(DesktopWindow(id: id, app: pid, display: display, frame: frame, past: DesktopWindow.past(frame, displays)))
            } else if filling.contains(id), pid != getpid() {
                all.append(DesktopWindow(id: id, app: pid, ordinary: false, display: display, frame: frame))
            }
        }
        return state.read(file: file, onScreen: onScreen, all: all, now: ProcessInfo.processInfo.systemUptime)
    }

    /// Apps with a place in the Dock, as opposed to background ones and menu bar ones.
    private func isRegular(_ pid: pid_t) -> Bool {
        regular.value(for: pid, now: ProcessInfo.processInfo.systemUptime) {
            NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular ? true : nil
        } != nil
    }

    /// The windows on each desktop, by the desktop's id, as macOS last wrote them down: some seconds behind.
    public static func windows() -> [Int: Set<Int>] { file().windows }

    private static func file() -> DesktopsFile {
        let domain = "com.apple.spaces" as CFString
        CFPreferencesAppSynchronize(domain)
        return DesktopsFile(CFPreferencesCopyAppValue("SpacesDisplayConfiguration" as CFString, domain) as? [String: Any] ?? [:])
    }

    // MARK: Displays

    private static func distance(_ point: CGPoint, _ frame: CGRect) -> CGFloat {
        hypot(max(frame.minX - point.x, point.x - frame.maxX, 0), max(frame.minY - point.y, point.y - frame.maxY, 0))
    }

    private static func displays() -> [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &count)
        return Array(ids.prefix(Int(count)))
    }

    /// What the file calls a display: "Main" for the main one, and the UUID of any other. After a
    /// screen is unplugged the file can go on naming the one that is left by its UUID too, with the
    /// desktops it had as a second screen (seen live 2026-12-16). Nil when it has no desktops for it.
    private static func name(of display: CGDirectDisplayID, in desktops: [Desktop]) -> String? {
        let main = desktops.contains { $0.display == "Main" }
        if main, display == CGMainDisplayID() || !NSScreen.screensHaveSeparateSpaces { return "Main" }
        let uuid = CGDisplayCreateUUIDFromDisplayID(display).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
        return uuid.flatMap { uuid in desktops.contains { $0.display == uuid } ? uuid : nil }
    }

    public static func tiles(_ tiles: [DesktopTile], on display: CGDirectDisplayID) -> [DesktopTile] {
        let name = name(of: display, in: tiles.map(\.desktop))
        return tiles.filter { $0.desktop.display == name }
    }

    // MARK: Switching

    /// Goes to a desktop the way the person could: with "Switch to Desktop N" if that shortcut is on,
    /// else one desktop at a time.
    public func go(to id: Int) {
        target = (id, 0, Date())
        step()
    }

    /// After each read: there, or another press to go.
    private func carryOn() {
        guard let target else { return }
        if tiles.first(where: { $0.id == target.id })?.showing != false || Date().timeIntervalSince(target.since) > 2.5 {
            self.target = nil
        } else if stepping != nil, tiles.filter(\.showing).map(\.id) != stepping {
            step()
        }
    }

    /// The desktops that showed when an arrow was last pressed; another press has to wait until that changed.
    private var stepping: [Int]?

    private func step() {
        guard let target, target.presses < 20 else { return }
        let shortcuts = Self.shortcuts()
        let numbers = usesNumbers ? Set((1 ... 16).filter { shortcuts[117 + $0] != nil }) : []
        guard tiles.first(where: { $0.id == target.id })?.showing == false else { return self.target = nil }
        guard let next = DesktopRoute.next(to: target.id, tiles: tiles, numbers: numbers, steps: shortcuts[79] != nil && shortcuts[81] != nil) else {
            self.target = nil
            return onStuck()
        }
        self.target = (target.id, target.presses + 1, Date())
        switch next {
        case let .number(number):
            stepping = nil
            press(shortcuts[117 + number])
        case .left, .right:
            stepping = tiles.filter(\.showing).map(\.id)
            press(shortcuts[next == .left ? 79 : 81])
        }
    }

    private struct Shortcut {
        var key: CGKeyCode
        var flags: CGEventFlags
    }

    /// The shortcuts in System Settings › Keyboard that are on, by macOS's number for them: 118 to
    /// 133 switch to desktops 1 to 16, 79 and 81 move left and right a space.
    private static func shortcuts() -> [Int: Shortcut] {
        // Not in the file until the person changes one; these two are on from the start.
        var all = [79: Shortcut(key: 123, flags: [.maskControl, .maskSecondaryFn]), 81: Shortcut(key: 124, flags: [.maskControl, .maskSecondaryFn])]
        let domain = "com.apple.symbolichotkeys" as CFString
        CFPreferencesAppSynchronize(domain)
        let saved = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, domain) as? [String: Any] ?? [:]
        for id in [79, 81] + Array(118 ... 133) {
            guard let entry = saved[String(id)] as? [String: Any] else { continue }
            all[id] = nil
            guard entry["enabled"] as? Bool == true, let values = (entry["value"] as? [String: Any])?["parameters"] as? [Int], values.count == 3,
                  (0 ..< 128).contains(values[1]) else { continue }
            all[id] = Shortcut(key: CGKeyCode(values[1]), flags: CGEventFlags(rawValue: UInt64(values[2])))
        }
        return all
    }

    private func press(_ shortcut: Shortcut?) {
        guard let shortcut else { return }
        // Asks the person the first time.
        guard CGPreflightPostEventAccess() || CGRequestPostEventAccess() else { return target = nil }
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: shortcut.key, keyDown: down) else { return }
            event.flags = shortcut.flags
            event.post(tap: .cghidEventTap)
        }
    }

    public static func openMissionControl() {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Mission Control.app"), configuration: .init())
    }
}
