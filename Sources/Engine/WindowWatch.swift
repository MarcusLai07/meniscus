// A light poll of the window list (docs/ENGINE.md 4.1): the system's bar windows, which
// show where each bar is and whether it is hidden (research 006 A), and Mission Control
// (005 G). Uses owners, layers and sizes, which the window list gives without Screen
// Recording; names are only a hint.

import AppKit
import BarModel

public struct WindowState: Equatable {
    /// The system's bar window on each display that shows one. While the bar slides in or
    /// out, its `minY` is above the display's top.
    public var bars: [CGRect] = []
    public var missionControl = false
    /// The processes with a menu open (a window at the pop-up menu layer, 101).
    public var menuOwners: Set<pid_t> = []
    /// Windows other apps float over a bar, such as a now-playing island (seen live
    /// 2026-12-15 at layer 26). Widgets stay clear of them, and our covers sit below them.
    public var others: [CGRect] = []
    /// Those of them at our covers' own level, from front to back. There whoever came last lies on top, so the covers have to be
    /// told to go under them (seen live 2026-12-25: both ends of an island around the notch were gone).
    public var islands: [FloatingIsland] = []
    /// The bars with an ordinary window behind them. macOS then gives its bar a solid
    /// background, which hides what we draw behind the real items (research 017).
    public var backed: [CGRect] = []

    public init(bars: [CGRect] = [], missionControl: Bool = false, menuOwners: Set<pid_t> = []) {
        self.bars = bars
        self.missionControl = missionControl
        self.menuOwners = menuOwners
    }
}

public final class WindowWatch {
    /// The level of our covers, just above macOS's bar.
    public static let covers = 25

    /// Called on the main thread when the state changes.
    public var onChange: ((WindowState) -> Void)?
    public private(set) var state = WindowState()

    /// Called on the main thread when an ordinary window on screen opened, closed or moved.
    public var onWindows: (() -> Void)?

    /// How often to look, in milliseconds. Asleep, only in case no one says the display woke.
    private enum Pace: Int { case fast = 16, idle = 200, asleep = 5000 }

    private let queue = DispatchQueue(label: "meniscus.windows", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var pace = Pace.idle
    private var asleep = false
    private var lastChange = Date.distantPast
    private var displayFrames: [CGRect] = []
    /// The displays whose bar came in by sliding down, and the ordinary windows last seen.
    private var slidIn: [CGRect] = []
    private var ordinary = 0
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []

    public init() {}

    public func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.setEventHandler { [weak self] in self?.poll() }
        timer.schedule(deadline: .now(), repeating: .milliseconds(Pace.idle.rawValue), leeway: .milliseconds(20))
        timer.resume()
        self.timer = timer
        let workspace = NSWorkspace.shared.notificationCenter
        for (centre, name) in [(workspace, NSWorkspace.screensDidSleepNotification), (workspace, NSWorkspace.screensDidWakeNotification),
                               (workspace, NSWorkspace.didWakeNotification), (.default, NSApplication.didChangeScreenParametersNotification)] {
            tokens.append((centre, centre.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                queue.async {
                    switch name {
                    case NSWorkspace.screensDidSleepNotification: self.asleep = true
                    case NSWorkspace.screensDidWakeNotification: self.asleep = false
                    default: self.asleep = Self.displaysSleep
                    }
                    self.poll()
                }
            }))
        }
    }

    /// With the display off there is nothing to see.
    private static var displaysSleep: Bool { CGDisplayIsAsleep(CGMainDisplayID()) != 0 }

    public func stop() {
        tokens.forEach { $0.removeObserver($1) }
        tokens = []
        timer?.cancel()
        timer = nil
    }

    /// Where each display is: the bars are told apart by it, and looking is fast while the pointer is at a top edge.
    public func update(displays: [CGRect]) {
        queue.async { self.displayFrames = displays }
    }

    /// Every bar is hidden until the pointer comes for it.
    public static var barsHide: Bool { hides(always: true) }

    /// System Settings › Menu Bar › "Automatically hide and show the menu bar": Always, or at
    /// least in full screen (its default), where a bar that slid in will slide out again.
    private static func hides(always: Bool) -> Bool {
        func value(_ key: String) -> Bool {
            CFPreferencesCopyAppValue(key as CFString, kCFPreferencesAnyApplication) as? Bool ?? false
        }
        return always ? value("_HIHideMenuBar") : !value("AppleMenuBarVisibleInFullscreen")
    }

    /// Reads at once, on the main thread (0.3 ms): the last poll can be 200 ms old, and a
    /// Space that has begun to slide since must not have our windows moved under it.
    public func readNow() {
        let next = Self.read().state
        guard next != state else { return }
        state = next
        onChange?(next)
    }

    private func poll() {
        if asleep, pace == .asleep { asleep = Self.displaysSleep }
        let (next, windows) = Self.read()
        if windows != ordinary {
            ordinary = windows
            DispatchQueue.main.async { self.onWindows?() }
        }
        let changed = next != state
        if changed {
            lastChange = Date()
            DispatchQueue.main.async {
                self.state = next
                self.onChange?(next)
            }
        }
        // 5 Hz while idle; 60 Hz while a bar slides, just after a change, while the pointer is
        // at a display's top edge, where an auto-hidden bar appears, and while one shows: it
        // slides away with no warning, 100 ms after the pointer or a menu leaves it.
        let always = Self.hides(always: true), hides = always || Self.hides(always: false)
        let pointer = CGEvent(source: nil)?.location ?? .zero
        let atTop = hides && displayFrames.contains { (0 ..< 6).contains(pointer.y - $0.minY) && pointer.x >= $0.minX && pointer.x <= $0.maxX }
        let shown = displayFrames.compactMap { frame in next.bars.first { Layout.sits($0, on: frame) }.map { (frame: frame, dy: $0.minY - frame.minY) } }
        let sliding = shown.filter { $0.dy < -0.5 }.map(\.frame)
        slidIn = shown.map(\.frame).filter { slidIn.contains($0) || sliding.contains($0) }
        let leaves = always ? !next.bars.isEmpty : hides && !slidIn.isEmpty
        let wanted: Pace = asleep ? .asleep : atTop || !sliding.isEmpty || leaves || Date().timeIntervalSince(lastChange) < 0.6 ? .fast : .idle
        guard wanted != pace else { return }
        pace = wanted
        timer?.schedule(deadline: .now() + .milliseconds(wanted.rawValue), repeating: .milliseconds(wanted.rawValue), leeway: .milliseconds(wanted.rawValue / 8))
    }

    /// Where those of our own windows are that are on screen, by number. While a desktop slides, those of both are.
    public static func places(of windows: [Int]) -> [Int: CGRect] {
        let numbers = windows.map { UnsafeRawPointer(bitPattern: $0) }
        let list = numbers.withUnsafeBufferPointer { CFArrayCreate(nil, UnsafeMutablePointer(mutating: $0.baseAddress), $0.count, nil) }
        var places: [Int: CGRect] = [:]
        for window in CGWindowListCreateDescriptionFromArray(list) as? [[String: Any]] ?? [] where window[kCGWindowIsOnscreen as String] as? Bool == true {
            guard let number = window[kCGWindowNumber as String] as? Int, let bounds = window[kCGWindowBounds as String] as? NSDictionary else { continue }
            places[number] = CGRect(dictionaryRepresentation: bounds)
        }
        return places
    }

    /// The state, and a number that changes when an ordinary window opens, closes or moves.
    public static func read() -> (state: WindowState, windows: Int) {
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]]) ?? []
        var state = WindowState()
        var floating: [CGRect] = [], ordinary: [CGRect] = [], level: [FloatingIsland] = [], ours: [CGRect] = [], windows = Hasher()
        let own = ProcessInfo.processInfo.processIdentifier
        for window in list {
            let owner = window[kCGWindowOwnerName as String] as? String ?? ""
            let layer = window[kCGWindowLayer as String] as? Int ?? 0
            let name = window[kCGWindowName as String] as? String
            let bounds = (window[kCGWindowBounds as String] as? NSDictionary)
                .flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
            if owner == "Window Server", layer == 24, bounds.height <= 60, bounds.width >= 300 {
                state.bars.append(bounds)
            } else if owner == "WindowManager", layer == 19 || name == "ExposeShieldWindow",
                      bounds.width >= 300, bounds.height >= 300 {
                state.missionControl = true
            } else if layer == 0, bounds.width >= 40, window[kCGWindowAlpha as String] as? Double ?? 1 > 0 {
                ordinary.append(bounds)
                windows.combine(window[kCGWindowNumber as String] as? Int)
                for part in [bounds.minX, bounds.minY, bounds.width, bounds.height] { windows.combine(part) }
            } else if layer == 101, let pid = window[kCGWindowOwnerPID as String] as? pid_t {
                state.menuOwners.insert(pid)
            } else if layer == covers, window[kCGWindowOwnerPID as String] as? pid_t == own {
                // The bars of other desktops are there too, and show nothing.
                if window[kCGWindowAlpha as String] as? Double ?? 1 > 0 { ours.append(bounds) }
            } else if layer > 24, layer < 101, owner != "Window Server",
                      // While desktops slide, the Dock draws copies of every window that is on all of them, ours
                      // too, so the widgets made way for themselves (seen live 2026-12-16).
                      owner != "Dock",
                      window[kCGWindowOwnerPID as String] as? pid_t != own {
                floating.append(bounds.integral)
                if layer == covers, let number = window[kCGWindowNumber as String] as? Int {
                    level.append(FloatingIsland(window: number, frame: bounds.integral, covered: ours.contains { $0.intersects(bounds) }))
                }
            }
        }
        // Over the bar itself, and not something as wide as a screen.
        func floats(_ window: CGRect) -> Bool { state.bars.contains { $0.intersection(window).height > $0.height / 2 && window.width < $0.width / 2 } }
        state.others = floating.filter(floats).sorted { $0.minX < $1.minX }
        state.islands = level.filter { floats($0.frame) }
        state.bars.sort { ($0.minX, $0.minY) < ($1.minX, $1.minY) }
        state.backed = state.bars.filter { bar in ordinary.contains { $0.intersection(bar).height >= 4 } }
        return (state, windows.finalize())
    }
}
