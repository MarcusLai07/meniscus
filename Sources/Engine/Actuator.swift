// Acting on the real bar (docs/ENGINE.md 4.6). Every action on the system goes through here.

import AppKit
import ApplicationServices
import BarModel

public final class Actuator {
    /// Log actions instead of doing them.
    public var dryRun = false
    private let observer: Observer

    public init(observer: Observer) {
        self.observer = observer
    }

    /// Opens or closes an item's menu with an Accessibility press, without moving the pointer.
    /// Runs off the main thread: a third-party item's press blocks until its timeout even
    /// when the menu opened (research 005 C). Battery and Control Center close on a second
    /// press.
    @discardableResult
    public func press(_ id: ItemID) -> Bool {
        guard let element = observer.elements[id] else { return false }
        if dryRun {
            print("dry run: press \(id)")
            return true
        }
        DispatchQueue.global(qos: .userInitiated).async {
            AXUIElementSetMessagingTimeout(element, 0.2)
            _ = AXUIElementPerformAction(element, kAXPressAction as CFString)
        }
        return true
    }

    // MARK: The system's overflow

    private let overflowQueue = DispatchQueue(label: "meniscus.overflow", qos: .userInitiated)
    private var overflowTurn = 0

    /// Opens or closes the system's overflow on the bar with focus, and says whether it got there. A
    /// later call takes over from one still under way.
    public func setOverflow(open: Bool, then done: @escaping (Bool) -> Void = { _ in }) {
        overflowTurn += 1
        if dryRun {
            print("dry run: \(open ? "open" : "close") the overflow")
            return done(true)
        }
        // The arrow last read may have been replaced since, and answers as it was (seen live 2026-12-16).
        observer.refresh(full: true)
        follow(OverflowChange(open: open, at: ProcessInfo.processInfo.systemUptime), turn: overflowTurn, done)
    }

    /// Right away, for when the app quits.
    public func closeOverflowNow() {
        overflowTurn += 1
        guard !dryRun, let arrow = focusedArrow, Observer.isOpen(overflow: [arrow.place, arrow.button]) == true else { return }
        _ = AXUIElementPerformAction(arrow.button, kAXPressAction as CFString)
    }

    /// As last read: macOS may put another arrow in its place.
    private var focusedArrow: (place: AXUIElement, button: AXUIElement)? {
        guard let id = observer.snapshots.first(where: \.focused)?.overflowArrow?.id,
              let place = observer.places[id], let button = observer.elements[id] else { return nil }
        for element in [place, button] { AXUIElementSetMessagingTimeout(element, 0.2) }
        return (place, button)
    }

    private func follow(_ change: OverflowChange, turn: Int, _ done: @escaping (Bool) -> Void) {
        let arrow = focusedArrow
        overflowQueue.async {
            let isOpen = arrow.map { Observer.isOpen(overflow: [$0.place, $0.button]) }
            DispatchQueue.main.async {
                guard turn == self.overflowTurn else { return done(false) }
                var change = change, wait = 0.04
                // Without an arrow everything has room. One that doesn't answer is looked for again.
                if case .some(nil) = isOpen {
                    self.observer.refresh(full: true)
                    wait = 0.2
                }
                switch change.step(isOpen: isOpen ?? false, at: ProcessInfo.processInfo.systemUptime) {
                case let .done(right):
                    self.observer.refresh(full: true)
                    return done(right)
                case .press:
                    guard let arrow else { break }
                    self.overflowQueue.async { _ = AXUIElementPerformAction(arrow.button, kAXPressAction as CFString) }
                    for delay in [0.08, 0.16, 0.3, 0.5, 0.8] {
                        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.observer.refresh(full: true) }
                    }
                case .wait: break
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + wait) { self.follow(change, turn: turn, done) }
            }
        }
    }

    /// Presses a title or an entry of an app's menus (research 007). A title opens its menu
    /// at the real place, under our cover; an entry runs without its menu showing. Unlike a
    /// status item's press, these return at once.
    public func press(_ element: AXUIElement, label: String) {
        if dryRun {
            print("dry run: press menu \(label)")
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            AXUIElementSetMessagingTimeout(element, 0.3)
            _ = AXUIElementPerformAction(element, kAXPressAction as CFString)
        }
    }

    /// A real click on something on the bar (top-left coordinates), through our own windows: right under the
    /// pointer when that is over it, else with the pointer put back afterwards. Opens Notification Center from the Clock, which
    /// a press doesn't (research 003 C), and reaches items on a display without focus.
    public func click(on target: CGRect, through windows: [NSWindow]) {
        if dryRun {
            print("dry run: click on \(Int(target.minX)), \(Int(target.minY)), \(Int(target.width)) wide")
            return
        }
        let before = windows.map(\.ignoresMouseEvents)
        windows.forEach { $0.ignoresMouseEvents = true }
        // Give the window server a moment to see our windows as click-through.
        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.05) {
            let home = CGEvent(source: nil)?.location
            let point = home.map { Arrange.clickPoint(on: target, pointer: $0) } ?? CGPoint(x: target.midX, y: target.midY)
            for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
                CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
                    .post(tap: .cghidEventTap)
                usleep(40000)
            }
            if let home, home != point { CGWarpMouseCursorPosition(home) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                for (window, ignored) in zip(windows, before) { window.ignoresMouseEvents = ignored }
            }
        }
    }
}
