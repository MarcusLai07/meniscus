// Moves a real item with macOS's own Command-drag (docs/ENGINE.md 4.9), posted as ordinary
// mouse events. Quick drags miss, so it watches Accessibility, which follows the item during
// the drag, lets go only once the item has arrived, and checks afterwards (research 010).

import AppKit
import ApplicationServices
import BarModel
import FluidAX

public final class Mover {
    /// Log moves instead of doing them.
    public var dryRun = false
    private let queue = DispatchQueue(label: "menubar-fluid.mover", qos: .userInteractive)

    public init() {}

    public enum Outcome { case done, missed, notTried }

    /// Drags `move.item` beside its anchor and calls back on the main thread with whether it
    /// got there, or wasn't tried: its app doesn't answer, or a mouse button is down. `places` are the elements of every placed item on the bar with focus: on
    /// another one the drag would leave that bar active (010 C). Our own windows let the
    /// drag through, and the pointer goes back where it was.
    public func perform(_ move: Move, places: [ItemID: AXUIElement], through windows: [NSWindow],
                        completion: @escaping (Outcome) -> Void)
    {
        if dryRun {
            print("dry run: move \(move.item) \(move.side) \(move.anchor)")
            return completion(.notTried)
        }
        let before = windows.map(\.ignoresMouseEvents)
        windows.forEach { $0.ignoresMouseEvents = true }
        queue.async {
            // A moment for the window server to see our windows as click-through.
            usleep(50000)
            var outcome: Outcome = move.isDone(in: Self.order(places)) ? .done : .notTried
            for lead in [70, 160] where outcome != .done {
                outcome = self.drag(move, places: places, lead: lead)
                if outcome == .notTried { break }
            }
            DispatchQueue.main.async {
                for (window, ignored) in zip(windows, before) { window.ignoresMouseEvents = ignored }
                completion(outcome)
            }
        }
    }

    private static func order(_ places: [ItemID: AXUIElement]) -> [ItemID] {
        places.compactMap { id, element in axFrame(element).map { (id, $0.midX) } }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    private func drag(_ move: Move, places: [ItemID: AXUIElement], lead: Int) -> Outcome {
        guard let from = places[move.item].flatMap(axFrame), let anchor = places[move.anchor].flatMap(axFrame),
              let shield = MouseShield() else { return .notTried }
        defer { shield.stop() }
        // Not while the person holds a button.
        guard ![CGMouseButton.left, .right, .center].contains(where: { CGEventSource.buttonState(.hidSystemState, button: $0) })
        else { return .notTried }

        let home = CGEvent(source: nil)?.location
        let start = CGPoint(x: from.midX, y: from.midY)
        // Along the bar only: dragged off it, one of Apple's items would be removed.
        let end = CGPoint(x: move.side == .before ? anchor.minX + 2 : anchor.maxX - 2, y: start.y)
        func post(_ type: CGEventType, _ point: CGPoint, _ flags: CGEventFlags = .maskCommand) {
            let event = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type,
                                mouseCursorPosition: point, mouseButton: .left)
            event?.flags = flags
            event?.setIntegerValueField(.eventSourceUserData, value: MouseShield.mark)
            event?.post(tap: .cghidEventTap)
        }
        post(.mouseMoved, start, [])
        usleep(12000)
        post(.leftMouseDown, start)
        usleep(UInt32(lead) * 1000)
        let steps = 12
        for step in 1...steps {
            post(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * CGFloat(step) / CGFloat(steps), y: start.y))
            usleep(12000)
        }
        let arrived = Date()
        while Date().timeIntervalSince(arrived) < 0.8, !move.isDone(in: Self.order(places)) { usleep(8000) }
        post(.leftMouseUp, end)
        usleep(20000)
        if let home { CGWarpMouseCursorPosition(home) }

        // The bar settles in about 0.1 s.
        let dropped = Date()
        while Date().timeIntervalSince(dropped) < 0.4 {
            usleep(60000)
            if move.isDone(in: Self.order(places)) { return .done }
        }
        return .missed
    }
}

/// Holds back real mouse input while we drag, for under a second: a hand on the mouse could
/// pull the item off the bar.
final class MouseShield {
    /// Marks our own events, which pass.
    static let mark: Int64 = 0x666C7569
    private let thread: Thread
    private let state = State()

    private final class State {
        var tap: CFMachPort?
        var loop: CFRunLoop?
        let ready = DispatchSemaphore(value: 0)
    }

    init?() {
        let state = state
        thread = Thread {
            let types: [CGEventType] = [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown,
                                        .rightMouseUp, .rightMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged]
            let mask = types.reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1.rawValue)) }
            state.tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: { _, _, event, _ in
                event.getIntegerValueField(.eventSourceUserData) == MouseShield.mark ? Unmanaged.passUnretained(event) : nil
            }, userInfo: nil)
            if let tap = state.tap {
                state.loop = CFRunLoopGetCurrent()
                CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
            }
            state.ready.signal()
            if state.tap != nil { CFRunLoopRun() }
        }
        thread.start()
        state.ready.wait()
        if state.tap == nil { return nil }
    }

    func stop() {
        if let tap = state.tap { CFMachPortInvalidate(tap) }
        if let loop = state.loop { CFRunLoopStop(loop) }
        state.tap = nil
        state.loop = nil
    }
}
