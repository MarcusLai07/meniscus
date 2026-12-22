// Dragging a window to an edge (docs/widgets/windows.md): the pointer is watched only while this is on. Which window is under a
// press comes from the window list, and it is a drag of that window once it moves with the pointer.

import AppKit
import BarModel
import Engine
import SwiftUI

/// The pool of liquid where a dragged window will land.
struct WindowPool: View {
    var theme: Theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.kit == .liquid ? 26 : 12, style: .continuous)
        ZStack {
            shape.fill(theme.filling).opacity(0.3)
            shape.strokeBorder(theme.filling, lineWidth: 2.5)
        }
        .accessibilityHidden(true)
    }
}

@MainActor
final class WindowDragger {
    struct Drop {
        var window: AppWindowRef
        /// Where it was at the press, and where the drag left it.
        var start, now: CGRect
        var pointer: CGPoint
        /// Nil: let go away from the edges.
        var layout: WindowLayout?
        /// Of the screen the pointer is on.
        var area: CGRect
    }

    var gap: () -> CGFloat = { 0 }
    var theme: () -> Theme = { .classic }
    var onDrop: (Drop) -> Void = { _ in }

    private struct Press {
        var number: Int
        var process: pid_t
        var start: CGRect
        var point: CGPoint
        var verdict = WindowDragging.Verdict.unsure
        var asked: TimeInterval = 0
        var layout: WindowLayout?
        var area = CGRect.zero
    }

    private var press: Press?
    private var monitor: Any?
    private var tile: Tile?
    private var round = 0

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated { self?.heard(event) }
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        press = nil
        round += 1
        hidePool()
    }

    private var pointer: CGPoint { Geometry.global(NSRect(origin: NSEvent.mouseLocation, size: .zero)).origin }

    private func heard(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            press = nil
            hidePool()
            let point = pointer
            if let found = WindowsActions.under(point), WindowDragging.startsInTitle(point, of: found.frame) {
                press = Press(number: found.number, process: found.process, start: found.frame, point: point)
            }
        case .leftMouseDragged: dragged(event.timestamp)
        default: letGo()
        }
    }

    private func judge(_ press: inout Press, at point: CGPoint) {
        guard let now = WindowsActions.frame(of: press.number) else { return press.verdict = .other }
        press.verdict = WindowDragging.judge(start: press.start, now: now, pointer: CGSize(width: point.x - press.point.x, height: point.y - press.point.y))
    }

    private func dragged(_ time: TimeInterval) {
        guard var press, press.verdict != .other else { return }
        defer { self.press = press }
        let point = pointer
        if press.verdict == .unsure {
            guard time - press.asked >= 0.03 else { return }
            press.asked = time
            judge(&press, at: point)
            guard press.verdict == .window else { return }
        }
        let before = press.layout
        aim(&press, at: point)
        guard press.layout != before else { return }
        if let layout = press.layout { showPool(layout.frame(in: press.area, gap: gap())) } else { hidePool() }
    }

    /// What the pointer's place asks for, and on which screen.
    private func aim(_ press: inout Press, at point: CGPoint) {
        let screens = WindowScreens.all
        guard let at = screens.firstIndex(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(point) }) else { return press.layout = nil }
        var others = screens.map(\.frame)
        others.remove(at: at)
        press.layout = WindowDragging.layout(at: point, on: screens[at].frame, others: others)
        press.area = screens[at].free
    }

    private func letGo() {
        hidePool()
        guard var press else { return }
        self.press = nil
        let point = pointer
        if press.verdict == .unsure { judge(&press, at: point) }
        guard press.verdict == .window else { return }
        // Where it was let go, which a quick flick may not have told of.
        aim(&press, at: point)
        if press.area == .zero { press.area = WindowScreens.free(of: press.start) }
        round += 1
        let round = round, dropped = press
        // The window server puts it down a moment after the button is up.
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let now = WindowsActions.frame(of: dropped.number), let window = WindowsActions.find(number: dropped.number, of: dropped.process, at: now) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, self.monitor != nil, self.round == round else { return }
                self.onDrop(Drop(window: window, start: dropped.start, now: now, pointer: point, layout: dropped.layout, area: dropped.area))
            } }
        }
    }

    private func showPool(_ frame: CGRect) {
        let pool = tile ?? {
            let pool = Tile(level: NSWindow.Level.floating.rawValue, clickThrough: true)
            pool.fill { [theme = theme()] in WindowPool(theme: theme) }
            return pool
        }()
        tile = pool
        pool.move(to: frame, animated: pool.isVisible)
        pool.show()
    }

    private func hidePool() {
        tile?.hide()
        tile = nil
    }
}
