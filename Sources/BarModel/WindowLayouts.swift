// The Windows widget's layouts (docs/widgets/windows.md): where each puts a window in the free part of a screen, what that part
// is, and what was moved from where, so that it can go back. Pure, global coordinates from the top left.

import CoreGraphics

public enum WindowLayout: String, CaseIterable, Codable, Sendable {
    case leftHalf, rightHalf, fill, leftThird, centreThird, rightThird, topLeft, twoThirds, middle
    /// Only by dragging to a corner.
    case topRight, bottomLeft, bottomRight

    /// Those on the card, in its order.
    public static let card: [WindowLayout] = [.leftHalf, .rightHalf, .fill, .leftThird, .centreThird, .rightThird, .topLeft, .twoThirds, .middle]

    /// The part of the free area it takes, in shares of it.
    public var part: CGRect {
        let third = 1.0 / 3
        return switch self {
        case .leftHalf: CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .rightHalf: CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .fill: CGRect(x: 0, y: 0, width: 1, height: 1)
        case .leftThird: CGRect(x: 0, y: 0, width: third, height: 1)
        case .centreThird: CGRect(x: third, y: 0, width: third, height: 1)
        case .rightThird: CGRect(x: 2 * third, y: 0, width: third, height: 1)
        case .topLeft: CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .twoThirds: CGRect(x: 0, y: 0, width: 2 * third, height: 1)
        case .middle: CGRect(x: 0.2, y: 0.15, width: 0.6, height: 0.7)
        case .topRight: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRight: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        }
    }

    /// The rest of the screen as its small drawing shows it.
    public var others: [CGRect] {
        let third = 1.0 / 3
        func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect { CGRect(x: x, y: y, width: width, height: height) }
        return switch self {
        case .leftHalf: [box(0.5, 0, 0.5, 1)]
        case .rightHalf: [box(0, 0, 0.5, 1)]
        case .fill, .middle: []
        case .leftThird: [box(third, 0, 2 * third, 1)]
        case .centreThird: [box(0, 0, third, 1), box(2 * third, 0, third, 1)]
        case .rightThird: [box(0, 0, 2 * third, 1)]
        case .topLeft: [box(0, 0.5, 0.5, 0.5), box(0.5, 0, 0.5, 1)]
        case .twoThirds: [box(2 * third, 0, third, 1)]
        case .topRight: [box(0, 0, 0.5, 1), box(0.5, 0.5, 0.5, 0.5)]
        case .bottomLeft: [box(0, 0, 0.5, 0.5), box(0.5, 0, 0.5, 1)]
        case .bottomRight: [box(0, 0, 0.5, 1), box(0.5, 0, 0.5, 0.5)]
        }
    }

    public var name: String {
        switch self {
        case .leftHalf: "Left half"
        case .rightHalf: "Right half"
        case .fill: "Fill"
        case .leftThird: "Left third"
        case .centreThird: "Centre third"
        case .rightThird: "Right third"
        case .topLeft: "Top left"
        case .twoThirds: "Two thirds"
        case .middle: "Middle"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        }
    }

    /// Where the window goes: `gap` from the edges of the free area, and `gap` between two beside each other. Whole points.
    public func frame(in area: CGRect, gap: CGFloat) -> CGRect {
        let part = part
        func cut(_ from: CGFloat, _ length: CGFloat, _ at: CGFloat) -> CGFloat {
            at > 0.999 ? from + length : from + (length * at + 0.001).rounded(.down)
        }
        func inset(_ at: CGFloat) -> CGFloat { at < 0.001 || at > 0.999 ? gap : gap / 2 }
        let left = cut(area.minX, area.width, part.minX) + inset(part.minX), right = cut(area.minX, area.width, part.maxX) - inset(part.maxX)
        let top = cut(area.minY, area.height, part.minY) + inset(part.minY), bottom = cut(area.minY, area.height, part.maxY) - inset(part.maxY)
        return CGRect(x: left, y: top, width: max(right - left, 1), height: max(bottom - top, 1))
    }
}

public enum WindowGap: String, CaseIterable, Sendable {
    case none, small, medium

    public var points: CGFloat {
        switch self {
        case .none: 0
        case .small: 8
        case .medium: 16
        }
    }

    public var name: String {
        switch self {
        case .none: "None"
        case .small: "Small"
        case .medium: "Medium"
        }
    }
}

public enum WindowRoom {
    /// What is free of a screen: what macOS leaves, less our own bar and dock where they take more. `dockTop`: the top of the
    /// capsule of a dock that is always shown; windows end `over` above it, as with the dock's own previews.
    public static func free(visible: CGRect, barBottom: CGFloat?, dockTop: CGFloat?, over: CGFloat = 8) -> CGRect {
        let top = max(visible.minY, barBottom ?? visible.minY)
        let bottom = min(visible.maxY, dockTop.map { $0 - over } ?? visible.maxY)
        return CGRect(x: visible.minX, y: top, width: visible.width, height: max(bottom - top, 0))
    }

    /// Which of the screens a window is on: the one that has most of it, or else the nearest.
    public static func screen(of window: CGRect, among screens: [CGRect]) -> Int? {
        func shared(_ screen: CGRect) -> CGFloat {
            let part = screen.intersection(window)
            return part.isNull ? 0 : part.width * part.height
        }
        func far(_ screen: CGRect) -> CGFloat { hypot(screen.midX - window.midX, screen.midY - window.midY) }
        return screens.indices.max { one, two in
            let (a, b) = (shared(screens[one]), shared(screens[two]))
            return a == b ? far(screens[one]) > far(screens[two]) : a < b
        }
    }

    /// Where a window goes that wouldn't take the size asked for: as near as it can to where it was to be, and on the screen.
    public static func kept(_ size: CGSize, asked: CGRect, in area: CGRect, gap: CGFloat) -> CGPoint {
        func along(_ wanted: CGFloat, _ length: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat {
            max(min(wanted, to - gap - length), from)
        }
        return CGPoint(x: along(asked.minX, size.width, area.minX, area.maxX), y: along(asked.minY, size.height, area.minY, area.maxY))
    }
}

/// What was moved, from where to where, while the app runs.
public struct WindowSnaps<ID: Hashable> {
    public struct Snap: Equatable, Sendable {
        public var layout: WindowLayout
        /// Where it was before the first of the moves.
        public var before: CGRect
        public var after: CGRect
    }

    public enum Plan: Equatable, Sendable {
        case back(CGRect)
        /// `before`: what to remember it came from.
        case to(before: CGRect)
    }

    private var snaps: [ID: Snap] = [:]
    private var order: [ID] = []
    private let most: Int

    public init(most: Int = 100) { self.most = most }

    /// A click on a layout: the same one again, while the window is still where it put it, puts it back.
    public func plan(_ id: ID, _ layout: WindowLayout, at current: CGRect) -> Plan {
        guard let snap = snaps[id], snap.after.isClose(to: current) else { return .to(before: current) }
        return snap.layout == layout ? .back(snap.before) : .to(before: snap.before)
    }

    /// It is where we put it, and this is what that was.
    public func snap(_ id: ID, at current: CGRect) -> Snap? { snaps[id].flatMap { $0.after.isClose(to: current) ? $0 : nil } }

    public mutating func record(_ id: ID, _ layout: WindowLayout, before: CGRect, after: CGRect) {
        forget(id)
        snaps[id] = Snap(layout: layout, before: before, after: after)
        order.append(id)
        if order.count > most { snaps[order.removeFirst()] = nil }
    }

    public mutating func forget(_ id: ID) {
        guard snaps.removeValue(forKey: id) != nil else { return }
        order.removeAll { $0 == id }
    }
}
