// Widgets at the dock (docs/DOCK.md, "Widgets at the dock"): Workspaces and Music each in a capsule of their own beside
// it, at its height, and the Timeline as a tube beneath the whole row.

import CoreGraphics

/// A widget beside the dock.
public enum ShelfWidget: Hashable, Sendable {
    /// The display's desktops, so many. None read: no piece.
    case desktops(Int)
    case music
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

public struct ShelfPiece: Hashable, Sendable {
    public var widget: ShelfWidget
    /// Global, from the top left, as high as the dock's capsule.
    public var frame: CGRect
    /// Made small to leave the apps their room: Music as its cover, the desktops as dots.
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
    /// the tube when there is one. When the row doesn't fit, Music becomes its cover first, then the desktops dots, and only then
    /// do the icons get smaller, as `layout` has it, the pieces with them. Past the smallest icons the tiles scroll.
    public static func row(tiles count: Int, size: CGFloat, on display: DisplayInfo, shelf: Shelf) -> DockRow {
        let count = max(count, 0), room = display.frame.width - 2 * margin
        let left = shelf.left.filter(\.shown), right = shelf.right.filter(\.shown), all = left + right
        func dock(_ s: CGFloat) -> CGFloat { CGFloat(count) * s + CGFloat(max(count - 1, 0)) * s / 6 + 2 * s * 5 / 24 }
        // Step 0: all whole; 1: Music small; 2: the desktops too.
        func small(_ widget: ShelfWidget, _ step: Int) -> Bool {
            if case .music = widget { step >= 1 } else { step >= 2 }
        }
        func pieces(_ s: CGFloat, _ step: Int) -> CGFloat {
            all.reduce(0) { $0 + $1.width(s, small: small($1, step)) + s / 4 }
        }
        var icon = min(max(size, sizes.lowerBound), sizes.upperBound), step = 0
        while step < 2, !all.isEmpty, dock(icon) + pieces(icon, step) > room { step += 1 }
        if dock(icon) + pieces(icon, step) > room {
            icon.round(.down)
            while icon > smallest, dock(icon) + pieces(icon, step) > room { icon -= 1 }
        }
        let gap = icon / 6, padding = icon * 5 / 24, height = icon + 2 * padding, between = icon / 4
        let lift = shelf.tube ? tube.height + tube.below + tube.gap : self.lift
        let wide = pieces(icon, step), total = min(dock(icon) + wide, room), extent = max(total - wide, 2 * padding + icon)
        let top = display.frame.maxY - lift - height, start = display.frame.minX + (display.frame.width - total) / 2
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
        if case let .desktops(count) = self { count > 0 } else { true }
    }

    /// With the dock's icons `s` wide: a desktop as a tile a little wider than an icon, or as a dot; the song with its words, or
    /// its cover alone, square.
    func width(_ s: CGFloat, small: Bool) -> CGFloat {
        let padding = s * 5 / 24
        switch self {
        case let .desktops(count): return 2 * padding + CGFloat(count) * (small ? s / 2 : s * 7 / 6) + CGFloat(max(count - 1, 0)) * s / 6
        case .music: return small ? s + 2 * padding : s * 35 / 6
        }
    }
}
