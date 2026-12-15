// Which title of the front app's menu bar is highlighted, while something says the keyboard
// or an open menu may be there (docs/ENGINE.md 4.7, research 007 H). The highlight sits on a
// title under our cover, where it can't be seen; `AXSelected` still says which one.
//
// Titles send no event when the highlight moves, so this reads them ten times a second, but
// only after a reason to (Control-F2, a menu of the front app opening), and stops once
// nothing has been highlighted for a moment.

import ApplicationServices
import Foundation

public final class MenuSelection {
    /// Called on the main thread with the pid and the index of the highlighted title, or nil.
    public var onChange: ((pid_t, Int?) -> Void)?

    // Owned by `queue`.
    private let queue = DispatchQueue(label: "menubar-fluid.selection", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var pid: pid_t = 0
    private var titles: [AXUIElement] = []
    private var current: Int?
    private var since = Date.distantPast
    private var seen = false

    public init() {}

    /// Starts watching, or keeps watching for longer.
    public func watch(_ bar: MenuBarRead) {
        let elements = bar.titles.map(\.element)
        queue.async {
            if self.pid != bar.pid { self.report(nil) }
            self.pid = bar.pid
            self.titles = elements
            self.since = Date()
            self.seen = false
            self.startTimer()
        }
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.schedule(deadline: .now(), repeating: .milliseconds(100), leeway: .milliseconds(10))
        timer.resume()
        self.timer = timer
    }

    public func stop() {
        queue.async { self.end() }
    }

    private func tick() {
        var selected: Int?
        for (index, title) in titles.enumerated() {
            AXUIElementSetMessagingTimeout(title, 0.1)
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(title, kAXSelectedAttribute as CFString, &value) == .success,
               (value as? NSNumber)?.boolValue == true
            {
                selected = index
                break
            }
        }
        report(selected)
        if selected != nil {
            since = Date()
            seen = true
        } else if Date().timeIntervalSince(since) > (seen ? 1.0 : 1.5) {
            end()
        }
    }

    private func end() {
        timer?.cancel()
        timer = nil
        report(nil)
    }

    private func report(_ index: Int?) {
        guard index != current else { return }
        current = index
        let pid = pid
        DispatchQueue.main.async { self.onChange?(pid, index) }
    }
}
