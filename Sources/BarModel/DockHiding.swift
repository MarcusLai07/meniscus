// When the dock shows and when it hides (docs/DOCK.md, "Hiding"). Pure.
//
// It hides now if the setting says so or a full-screen app is in front, and then shows while the hotkey holds it
// up or while the pointer isn't away. Put away by the hotkey, it shows only while something of ours needs it.

import CoreGraphics

public enum DockPointer: Sendable { case away, atEdge, onDock }

public struct DockHiding: Hashable, Sendable {
    /// The setting: hidden until the edge.
    public var hides: Bool
    /// By the hotkey, from always shown. Not saved.
    public private(set) var putAway = false
    /// By the hotkey, while it hides. Until the next click elsewhere. Not saved.
    public private(set) var heldUp = false

    public init(hides: Bool) {
        self.hides = hides
    }

    /// Takes back a putting away first; else, hiding now, holds it up or lets it go; else puts it away.
    public mutating func hotkey(fullScreen: Bool) {
        if putAway {
            putAway = false
        } else if hides || fullScreen {
            heldUp.toggle()
        } else {
            putAway = true
        }
    }

    public mutating func clickedElsewhere() {
        heldUp = false
    }

    /// `busy`: a menu of ours is open, or a tile is being dragged.
    public func shows(fullScreen: Bool, pointer: DockPointer, busy: Bool = false) -> Bool {
        if busy { return true }
        if putAway { return false }
        if hides || fullScreen { return heldUp || pointer != .away }
        return true
    }
}

extension Dock {
    /// How tall the strip at the bottom edge is that calls a hidden dock up.
    static let edge: CGFloat = 2

    /// Global, from the top left. On the dock: in the capsule, or under it, while it shows. At the edge: in the bottom 2 pt
    /// under the capsule's width, so that the corners stay macOS's hot corners. While it is hidden, only the edge counts.
    public static func pointer(at point: CGPoint, in layout: DockLayout, on display: DisplayInfo, shown: Bool, reach: CGFloat = 0) -> DockPointer {
        let capsule = layout.capsule
        guard point.x >= capsule.minX, point.x < capsule.maxX, point.y < display.frame.maxY else { return .away }
        if point.y >= display.frame.maxY - edge { return .atEdge }
        // Shown, it reaches `reach` above the capsule: the top of a lifted tile is still on it.
        return shown && point.y >= capsule.minY - reach ? .onDock : .away
    }
}
