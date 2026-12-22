// Dragging a window to an edge (docs/widgets/windows.md): what a drag is, which edge means which layout, and the size a window
// gets back. Pure, global coordinates from the top left.

import CoreGraphics

public enum WindowDragging {
    /// How far below a window's top a press can be for its title bar, or its toolbar.
    public static let title: CGFloat = 60
    /// How near an edge the pointer has to be, and how far along it still counts as the corner.
    public static let edge: CGFloat = 4, corner: CGFloat = 80

    /// Not one of Stage Manager's strip, which also goes with the pointer: those are some 100 points across.
    public static func startsInTitle(_ point: CGPoint, of window: CGRect) -> Bool {
        window.width >= 200 && window.height >= 120 && window.contains(point) && point.y - window.minY <= title
    }

    public enum Verdict: Equatable, Sendable {
        /// The window goes with the pointer: it is dragged.
        case window
        /// A selection, a file, a resize: not ours.
        case other
        case unsure
    }

    /// From where the window was at the press and is now, and how far the pointer went meanwhile.
    public static func judge(start: CGRect, now: CGRect, pointer: CGSize) -> Verdict {
        let far = hypot(pointer.width, pointer.height)
        guard far >= 8 else { return .unsure }
        if abs(now.width - start.width) > 1 || abs(now.height - start.height) > 1 { return .other }
        let moved = CGSize(width: now.minX - start.minX, height: now.minY - start.minY)
        // The window is told a moment after the pointer.
        if hypot(moved.width, moved.height) >= 4, hypot(moved.width - pointer.width, moved.height - pointer.height) <= max(24, far / 2) { return .window }
        return far > 60 ? .other : .unsure
    }

    /// What the pointer at an edge or in a corner of its screen asks for. An edge that another screen goes on from asks for
    /// nothing, as the pointer is only passing.
    public static func layout(at point: CGPoint, on screen: CGRect, others: [CGRect]) -> WindowLayout? {
        func open(_ beyond: CGPoint) -> Bool { !others.contains { $0.contains(beyond) } }
        let left = point.x <= screen.minX + edge && open(CGPoint(x: screen.minX - 2, y: point.y))
        let right = point.x >= screen.maxX - edge - 1 && open(CGPoint(x: screen.maxX + 2, y: point.y))
        let top = point.y <= screen.minY + edge && open(CGPoint(x: point.x, y: screen.minY - 2))
        let bottom = point.y >= screen.maxY - edge - 1 && open(CGPoint(x: point.x, y: screen.maxY + 2))
        let nearLeft = point.x < screen.minX + corner, nearRight = point.x > screen.maxX - corner
        let nearTop = point.y < screen.minY + corner, nearBottom = point.y > screen.maxY - corner
        if left && nearTop || top && nearLeft { return .topLeft }
        if right && nearTop || top && nearRight { return .topRight }
        if left && nearBottom || bottom && nearLeft { return .bottomLeft }
        if right && nearBottom || bottom && nearRight { return .bottomRight }
        if left { return .leftHalf }
        if right { return .rightHalf }
        if top { return .fill }
        guard bottom else { return nil }
        let along = (point.x - screen.minX) / max(screen.width, 1)
        return along < 1.0 / 3 ? .leftThird : along < 2.0 / 3 ? .centreThird : .rightThird
    }

    /// A snapped window that was dragged away, at its former size: the pointer stays as far along its title bar as it was.
    public static func former(_ size: CGSize, of window: CGRect, under pointer: CGPoint) -> CGRect {
        let share = min(max((pointer.x - window.minX) / max(window.width, 1), 0), 1)
        return CGRect(x: (pointer.x - size.width * share).rounded(), y: window.minY, width: size.width, height: size.height)
    }
}
