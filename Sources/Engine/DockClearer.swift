// Keeps other apps' windows clear of a dock that is always shown (docs/DOCK.md, "Windows kept clear"). The rules are
// `DockClearing`'s; here they meet real windows. Never while the pointer's button is down, so a window isn't moved out of a hand.

import AppKit
import BarModel

public final class DockClearer {
    private let watch = AppWindowsWatch()
    /// Asks and moves windows, and owns what follows: an app that doesn't answer holds up nothing else.
    private let queue = DispatchQueue(label: "meniscus.dockclearer", qos: .userInitiated)
    private var clearing = DockClearing<AppWindowRef>()
    private var rooms: [DockRoom] = []
    private var looking = false

    private var on = false
    /// How many windows were moved or shortened, for `--dock`.
    public var onCleared: (Int) -> Void = { _ in }

    public init() {
        watch.onChange = { [weak self] window, change in
            let now = ProcessInfo.processInfo.systemUptime
            self?.queue.async {
                guard let self, !self.rooms.isEmpty else { return }
                self.clearing.changed(window, resized: change == .resized, now: now)
                self.look(after: DockClearing<Int>.still)
            }
        }
    }

    /// The displays and their docks, while the dock is up and always shown. Windows that are under it now are left until they move.
    public func keepClear(_ rooms: [DockRoom]) {
        if !on {
            on = true
            watch.start()
        }
        queue.async { self.rooms = rooms }
    }

    /// The dock went away: the windows it shortened get their height back. `waiting`: before the app quits.
    public func letGo(waiting: Bool = false) {
        guard on else { return }
        on = false
        watch.stop()
        let displays = Geometry.displays(barWindows: [], previous: [])
        let work = { [self] in
            rooms = []
            let until = Date().addingTimeInterval(1)
            for window in clearing.shortened where !waiting || Date() < until {
                guard let frame = AppWindows.frame(window) else { continue }
                let middle = CGPoint(x: frame.midX, y: frame.minY + 1)
                guard let display = displays.first(where: { $0.frame.contains(middle) }), let back = clearing.givingBack(window, at: frame, on: display) else { continue }
                AppWindows.put(window, at: back)
            }
            clearing = DockClearing()
        }
        if waiting { queue.sync(execute: work) } else { queue.async(execute: work) }
    }

    private func look(after wait: TimeInterval) {
        guard !looking else { return }
        looking = true
        queue.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            self.looking = false
            let pressed = CGEventSource.buttonState(.combinedSessionState, button: .left)
            for (window, resized) in self.clearing.due(now: ProcessInfo.processInfo.systemUptime, pressed: pressed) { self.settle(window, resized: resized) }
            if self.clearing.isWaiting { self.look(after: 0.1) }
        }
    }

    private func settle(_ window: AppWindowRef, resized: Bool) {
        guard !rooms.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime, frame: CGRect
        switch AppWindows.place(window) {
        case let .at(place): frame = place
        // What it is owed stays.
        case .fixed: return
        case .silent: return clearing.silent(window, resized: resized, now: now)
        case .closed: return clearing.closed(window)
        }
        guard let wanted = clearing.settle(window, at: frame, resized: resized, rooms: rooms, now: now) else { return }
        AppWindows.put(window, at: wanted)
        // Some apps do as they are told a moment after they have said so.
        queue.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self, var now = AppWindows.frame(window) else { return }
            // It has a smallest height: then it moves up.
            if wanted.height < frame.height, now.height > wanted.height + 2, let up = DockClearing<Int>.cleared(now, resized: false, rooms: self.rooms), up.height >= now.height - 1 {
                now = AppWindows.put(window, at: up) ?? now
            }
            self.clearing.went(window, from: frame, to: now, now: ProcessInfo.processInfo.systemUptime)
            DispatchQueue.main.async { self.onCleared(1) }
        }
    }
}
