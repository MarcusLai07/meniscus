// A light poll of the window list (docs/ENGINE.md 4.1): the system's bar windows, which
// show where each bar is and whether it is hidden (research 006 A), and Mission Control
// (005 G). Uses owners, layers and sizes, which the window list gives without Screen
// Recording; names are only a hint.

import AppKit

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
    /// Left edges of the bars with an ordinary window behind them. macOS then gives its bar a solid
    /// background, which hides what we draw behind the real items (research 017).
    public var backed: Set<CGFloat> = []

    public init(bars: [CGRect] = [], missionControl: Bool = false, menuOwners: Set<pid_t> = []) {
        self.bars = bars
        self.missionControl = missionControl
        self.menuOwners = menuOwners
    }
}

public final class WindowWatch {
    /// Called on the main thread when the state changes.
    public var onChange: ((WindowState) -> Void)?
    public private(set) var state = WindowState()

    private let queue = DispatchQueue(label: "menubar-fluid.windows", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var fast = false
    private var lastChange = Date.distantPast
    private var displayTops: [CGRect] = []
    /// Left edges of the bars on screen that came in by sliding down.
    private var slidIn: Set<CGFloat> = []

    public init() {}

    public func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.setEventHandler { [weak self] in self?.poll() }
        timer.schedule(deadline: .now(), repeating: .milliseconds(200), leeway: .milliseconds(20))
        timer.resume()
        self.timer = timer
    }

    public func stop() {
        timer?.cancel()
        timer = nil
    }

    /// The top edge of every display, to poll fast while the pointer is there.
    public func update(displays: [CGRect]) {
        queue.async { self.displayTops = displays }
    }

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
        let next = Self.read()
        guard next != state else { return }
        state = next
        onChange?(next)
    }

    private func poll() {
        let next = Self.read()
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
        let pointer = CGEvent(source: nil)?.location ?? .zero
        let atTop = displayTops.contains { pointer.x >= $0.minX && pointer.x <= $0.maxX && pointer.y - $0.minY < 6 }
        let sliding = next.bars.contains { bar in
            displayTops.contains { abs($0.minX - bar.minX) < 1 && bar.minY < $0.minY - 0.5 }
        }
        slidIn.formIntersection(next.bars.map(\.minX))
        slidIn.formUnion(next.bars.filter { bar in displayTops.contains { abs($0.minX - bar.minX) < 1 && bar.minY < $0.minY - 0.5 } }.map(\.minX))
        let leaves = Self.hides(always: true) ? !next.bars.isEmpty : !slidIn.isEmpty && Self.hides(always: false)
        let wantFast = atTop || sliding || leaves || Date().timeIntervalSince(lastChange) < 0.6
        if wantFast != fast {
            fast = wantFast
            timer?.schedule(deadline: .now(), repeating: .milliseconds(wantFast ? 16 : 200), leeway: .milliseconds(wantFast ? 2 : 20))
        }
    }

    public static func read() -> WindowState {
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]]) ?? []
        var state = WindowState()
        var floating: [CGRect] = [], ordinary: [CGRect] = []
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
            } else if layer == 101, let pid = window[kCGWindowOwnerPID as String] as? pid_t {
                state.menuOwners.insert(pid)
            } else if layer > 24, layer < 101, owner != "Window Server",
                      // While desktops slide, the Dock draws copies of every window that is on all of them, ours
                      // too, so the widgets made way for themselves (seen live 2026-12-16).
                      owner != "Dock",
                      window[kCGWindowOwnerPID as String] as? pid_t != own {
                floating.append(bounds.integral)
            }
        }
        // Over the bar itself, and not something as wide as a screen.
        state.others = floating.filter { window in
            state.bars.contains { $0.intersection(window).height > $0.height / 2 && window.width < $0.width / 2 }
        }.sorted { $0.minX < $1.minX }
        state.backed = Set(state.bars.filter { bar in ordinary.contains { $0.intersection(bar).height >= 4 } }.map(\.minX))
        state.bars.sort { $0.minX < $1.minX }
        return state
    }
}
