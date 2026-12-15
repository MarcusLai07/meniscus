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
        // 5 Hz while idle; 60 Hz while a bar slides, just after a change, or while the
        // pointer is at a display's top edge, where an auto-hidden bar appears.
        let pointer = CGEvent(source: nil)?.location ?? .zero
        let atTop = displayTops.contains { pointer.x >= $0.minX && pointer.x <= $0.maxX && pointer.y - $0.minY < 6 }
        let sliding = next.bars.contains { bar in
            displayTops.contains { abs($0.minX - bar.minX) < 1 && bar.minY < $0.minY - 0.5 }
        }
        let wantFast = atTop || sliding || Date().timeIntervalSince(lastChange) < 0.6
        if wantFast != fast {
            fast = wantFast
            timer?.schedule(deadline: .now(), repeating: .milliseconds(wantFast ? 16 : 200), leeway: .milliseconds(wantFast ? 2 : 20))
        }
    }

    public static func read() -> WindowState {
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]]) ?? []
        var state = WindowState()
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
            } else if layer == 101, let pid = window[kCGWindowOwnerPID as String] as? pid_t {
                state.menuOwners.insert(pid)
            }
        }
        state.bars.sort { $0.minX < $1.minX }
        return state
    }
}
