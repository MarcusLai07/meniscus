// The badges on the macOS Dock's items, which it keeps while it is hidden (docs/DOCK.md, "Badges"; research/022 B). It only reads.

import AppKit
import BarModel
import MeniscusAX

public final class DockBadges {
    /// On the main thread, when one changes: by app, as `RunningApp` has it.
    public var onChange: ([String: String]) -> Void = { _ in }

    private let queue = DispatchQueue(label: "meniscus.dockbadges", qos: .utility)
    private var timer: DispatchSourceTimer?
    /// Owned by `queue`.
    private var last: [String: String] = [:]
    private var names: [URL: String] = [:]

    public init() {}

    /// Once a second: reading every item takes 0.45 ms, and nothing is known to tell of a change.
    public func start() {
        guard timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 1, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in self?.read() }
        timer.resume()
        self.timer = timer
    }

    public func stop() {
        timer?.cancel()
        timer = nil
        queue.async { self.last = [:] }
    }

    private func read() {
        guard CGDisplayIsAsleep(CGMainDisplayID()) == 0,
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return }
        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var found: [String: String] = [:]
        for list in axChildren(app) {
            for item in axChildren(list) {
                guard let badge = Dock.badge(axString(item, "AXStatusLabel")), let app = owner(item) else { continue }
                found[app] = badge
            }
        }
        guard found != last else { return }
        last = found
        DispatchQueue.main.async { [weak self] in if self?.timer != nil { self?.onChange(found) } }
    }

    private func owner(_ item: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item, kAXURLAttribute as CFString, &value) == .success, let url = value as? URL else { return nil }
        if let name = names[url] { return name }
        let name = Bundle(url: url)?.bundleIdentifier ?? url.path
        names[url] = name
        return name
    }
}
