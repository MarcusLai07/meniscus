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

    /// A real click at a point on the bar (top-left coordinates), through our own windows,
    /// with the pointer put back afterwards. Opens Notification Center from the Clock, which
    /// a press doesn't (research 003 C), and reaches items on a display without focus.
    public func click(at point: CGPoint, through windows: [NSWindow]) {
        if dryRun {
            print("dry run: click at \(Int(point.x)), \(Int(point.y))")
            return
        }
        let home = CGEvent(source: nil)?.location
        let before = windows.map(\.ignoresMouseEvents)
        windows.forEach { $0.ignoresMouseEvents = true }
        // Give the window server a moment to see our windows as click-through.
        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.05) {
            for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
                CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
                    .post(tap: .cghidEventTap)
                usleep(40000)
            }
            if let home { CGWarpMouseCursorPosition(home) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                for (window, ignored) in zip(windows, before) { window.ignoresMouseEvents = ignored }
            }
        }
    }
}
