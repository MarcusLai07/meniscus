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

    /// Whether it isn't simply there: something that waits has to bring it up.
    public func isAway(fullScreen: Bool) -> Bool { hides || putAway || fullScreen }

    /// `busy`: a menu of ours is open, a tile is being dragged, or something waits on the person (`DockCalls`).
    public func shows(fullScreen: Bool, pointer: DockPointer, busy: Bool = false) -> Bool {
        if busy { return true }
        if putAway { return false }
        if hides || fullScreen { return heldUp || pointer != .away }
        return true
    }
}

/// What brings a hidden dock up by itself: something that waits on the person (docs/DOCK.md, "Hiding"). `now` is any clock in seconds
/// that only goes forward.
public struct DockCalls: Sendable {
    /// How long it stays once the person is there, and how long before a click elsewhere can put it away: one made as it came
    /// wasn't meant for it.
    public static let lasts = 8.0, atLeast = 3.0

    public private(set) var isUp = false
    /// Everything that waited when last told, and what of it the dock is up for.
    private var known: Set<String> = [], shown: Set<String> = []
    private var since = 0.0
    /// When the person was first there after it came.
    private var seen: Double?

    public init() {}

    /// `waits`: all that waits now, each under a name it keeps. The dock comes up once for each, and goes when what it came up for is
    /// dealt with.
    public mutating func follow(_ waits: Set<String>, now: Double) {
        let new = waits.subtracting(known)
        known = waits
        shown = (isUp ? shown.intersection(waits) : []).union(new)
        if !new.isEmpty { (isUp, since, seen) = (true, now, nil) } else if shown.isEmpty { isUp = false }
    }

    /// `touched`: when the Mac was last touched. While nobody does, it stays: they may be away. `pointed`: the pointer is on the dock.
    public mutating func tick(now: Double, touched: Double, pointed: Bool) {
        guard isUp else { return }
        if pointed { seen = now } else if seen == nil, touched >= since { seen = touched }
        if let seen, now - seen >= Self.lasts { isUp = false }
    }

    public mutating func clickedElsewhere(now: Double) {
        if now - since >= Self.atLeast { isUp = false }
    }

    public mutating func putAway() { isUp = false }

    /// The hotkey takes back what this did. Whether the key is for `DockHiding` too: always, but when the dock is up for this alone.
    /// `otherwise`: it would show without this.
    public mutating func hotkey(otherwise: Bool) -> Bool {
        defer { isUp = false }
        return !isUp || otherwise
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
