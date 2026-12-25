// Widgets at the dock (docs/DOCK.md, "Widgets at the dock"): Workspaces and Music each in a capsule of their own beside
// it, at its height, and the Timeline as a tube beneath the whole row.

import CoreGraphics

/// A widget beside the dock.
public enum ShelfWidget: Hashable, Sendable {
    /// The display's desktops, so many. None read: no piece.
    case desktops(Int)
    case music
    /// The other widgets, a tile each (docs/WIDGETS.md). None: no piece.
    case tray([TrayTile])
}

public enum ShelfSide: String, CaseIterable, Codable, Sendable {
    case left, right
}

/// What is at one display's dock.
public struct Shelf: Hashable, Sendable {
    /// Each side's widgets, the one nearest the dock first.
    public var left: [ShelfWidget]
    public var right: [ShelfWidget]
    /// The Timeline beneath.
    public var tube: Bool

    public init(left: [ShelfWidget], right: [ShelfWidget], tube: Bool) {
        (self.left, self.right, self.tube) = (left, right, tube)
    }

    public static let none = Shelf(left: [], right: [], tube: false)
}

/// What Settings puts at the dock.
public struct ShelfChoice: Equatable, Sendable {
    public var desktops: ShelfSide?
    public var music: ShelfSide?
    /// The display the Timeline's tube is under.
    public var timeline: UInt32?
    /// The tiles of the other widgets (docs/WIDGETS.md), at every display's dock.
    public var tray: [TrayTile] = []
    public var traySide = ShelfSide.right

    public init(desktops: ShelfSide? = nil, music: ShelfSide? = nil, timeline: UInt32? = nil, tray: [TrayTile] = [], traySide: ShelfSide = .right) {
        (self.desktops, self.music, self.timeline, self.tray, self.traySide) = (desktops, music, timeline, tray, traySide)
    }

    /// What is at one display's dock: the song only at the main display's, as there is one player.
    public func shelf(on display: UInt32, main: UInt32?, desktops count: Int) -> Shelf {
        var shelf = Shelf.none
        // Next to the dock on either side.
        if traySide == .left { shelf.left.append(.tray(tray)) } else { shelf.right.append(.tray(tray)) }
        if let side = desktops, count > 0 { side == .left ? shelf.left.append(.desktops(count)) : shelf.right.append(.desktops(count)) }
        if let side = music, display == main { side == .left ? shelf.left.append(.music) : shelf.right.append(.music) }
        shelf.tube = timeline == display
        return shelf
    }
}

public struct ShelfPiece: Hashable, Sendable {
    public var widget: ShelfWidget
    /// Global, from the top left, as high as the dock's capsule.
    public var frame: CGRect
    /// Made small to leave the apps their room: Music as its cover, the desktops as dots. The tray has lost tiles instead.
    public var small: Bool
}

/// The dock and what is at it, on one display.
public struct DockRow: Hashable, Sendable {
    public var dock: DockLayout
    /// From left to right.
    public var pieces: [ShelfPiece]
    public var tube: CGRect?
    /// From the first piece to the last, as high as the capsule: the pointer there keeps a hiding dock up.
    public var span: CGRect
}

extension Dock {
    /// The Timeline's tube: so high, so far off the edge, and so far below the dock.
    public static let tube: (height: CGFloat, below: CGFloat, gap: CGFloat) = (28, 8, 10)

    /// The row is centred on the display, with the pieces nearest the dock first at either side, `s / 4` apart, and lifted over
    /// the tube when there is one. Centred as it is with every tile quiet: one that opens up does so away from the apps, which stay
    /// where they are as long as there is room at that side. When the row doesn't fit, Music becomes its cover first, then the desktops dots, then the
    /// tray loses tiles from its right end but for one, never the open one, and only then do the icons get smaller, as `layout` has it, the pieces with them. Past the smallest icons the tiles scroll.
    public static func row(tiles count: Int, size: CGFloat, on display: DisplayInfo, shelf: Shelf) -> DockRow {
        let count = max(count, 0), room = display.frame.width - 2 * margin
        var left = shelf.left.filter(\.shown), right = shelf.right.filter(\.shown)
        var all: [ShelfWidget] { left + right }
        func dock(_ s: CGFloat) -> CGFloat { CGFloat(count) * s + CGFloat(max(count - 1, 0)) * s / 6 + 2 * s * 5 / 24 }
        // Step 0: all whole; 1: Music small; 2: the desktops too.
        func small(_ widget: ShelfWidget, _ step: Int) -> Bool {
            switch widget {
            case .music: step >= 1
            case .desktops: step >= 2
            case .tray: false
            }
        }
        func pieces(_ s: CGFloat, _ step: Int) -> CGFloat {
            all.reduce(0) { $0 + $1.width(s, small: small($1, step)) + s / 4 }
        }
        var icon = min(max(size, sizes.lowerBound), sizes.upperBound), step = 0
        while step < 2, !all.isEmpty, dock(icon) + pieces(icon, step) > room { step += 1 }
        while dock(icon) + pieces(icon, step) > room, all.contains(where: { $0.fewer != nil }) {
            (left, right) = (left.map { $0.fewer ?? $0 }, right.map { $0.fewer ?? $0 })
        }
        if dock(icon) + pieces(icon, step) > room {
            icon.round(.down)
            while icon > smallest, dock(icon) + pieces(icon, step) > room { icon -= 1 }
        }
        let gap = icon / 6, padding = icon * 5 / 24, height = icon + 2 * padding, between = icon / 4
        let lift = shelf.tube ? tube.height + tube.below + tube.gap : self.lift
        let wide = pieces(icon, step), total = min(dock(icon) + wide, room), extent = max(total - wide, 2 * padding + icon)
        // How much wider than quiet each side is.
        func opened(_ side: [ShelfWidget]) -> CGFloat { side.reduce(0) { $0 + $1.width(icon, small: small($1, step)) - $1.quiet.width(icon, small: small($1, step)) } }
        let centred = display.frame.minX + (display.frame.width - total + opened(left + right)) / 2 - opened(left)
        let top = display.frame.maxY - lift - height, start = min(max(centred, display.frame.minX + margin), display.frame.maxX - margin - total)
        var x = start, placed: [ShelfPiece] = []
        func place(_ widget: ShelfWidget) {
            let width = widget.width(icon, small: small(widget, step))
            placed.append(ShelfPiece(widget: widget, frame: CGRect(x: x, y: top, width: width, height: height), small: small(widget, step)))
            x += width + between
        }
        left.reversed().forEach(place)
        let capsule = CGRect(x: x, y: top, width: extent, height: height)
        x += extent + between
        right.forEach(place)
        let tiles = (0 ..< count).map { CGRect(x: padding + CGFloat($0) * (icon + gap), y: padding, width: icon, height: icon) }
        return DockRow(
            dock: DockLayout(capsule: capsule, icon: icon, tiles: tiles, overflow: max(dock(icon) - extent, 0)),
            pieces: placed,
            tube: shelf.tube ? CGRect(x: start, y: display.frame.maxY - tube.below - tube.height, width: total, height: tube.height) : nil,
            span: CGRect(x: start, y: top, width: total, height: height)
        )
    }
}

extension ShelfWidget {
    var shown: Bool {
        switch self {
        case let .desktops(count): count > 0
        case .music: true
        case let .tray(tiles): !tiles.isEmpty
        }
    }

    /// With none of its tiles open.
    var quiet: ShelfWidget {
        guard case let .tray(tiles) = self else { return self }
        return .tray(tiles.map { TrayTile($0.kind, wide: $0.wide) })
    }

    /// A tray with its wide tiles as squares, or then with a tile less, the last that isn't open; nil when there is none to lose.
    var fewer: ShelfWidget? {
        guard case var .tray(tiles) = self else { return nil }
        if tiles.contains(where: { $0.wide != nil }) { return .tray(tiles.map { TrayTile($0.kind, live: $0.live) }) }
        guard tiles.count > 1, let last = tiles.lastIndex(where: { $0.live == nil }) else { return nil }
        tiles.remove(at: last)
        return .tray(tiles)
    }

    /// With the dock's icons `s` wide: a desktop as a tile a little wider than an icon, or as a dot; the song with its words, or
    /// its cover alone, square.
    func width(_ s: CGFloat, small: Bool) -> CGFloat {
        let padding = s * 5 / 24
        switch self {
        case let .desktops(count): return 2 * padding + CGFloat(count) * (small ? s / 2 : s * 7 / 6) + CGFloat(max(count - 1, 0)) * s / 6
        case .music: return small ? s + 2 * padding : s * 35 / 6
        case let .tray(tiles): return Tray.width(tiles, icon: s)
        }
    }
}
