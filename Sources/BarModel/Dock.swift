// The dock's rules (docs/DOCK.md, "Where it sits" and "Tiles"): which tiles it has, in what order, and how big
// they are on a display. Pure.

import CoreGraphics
import Foundation

public struct RunningApp: Hashable, Sendable {
    /// Bundle identifier, or the app's path where it has none.
    public var app: String
    public var front: Bool
    /// Launched and not ready yet.
    public var opening: Bool

    public init(_ app: String, front: Bool = false, opening: Bool = false) {
        self.app = app
        self.front = front
        self.opening = opening
    }
}

public struct DockTile: Hashable, Sendable, Identifiable {
    public enum What: Hashable, Sendable { case app(String), item(DockItem), trash }

    public var what: What
    public var pinned: Bool, running: Bool, front: Bool, opening: Bool
    public var id: String
}

public enum Dock {
    /// How long a tile bobs at most while its app opens: some apps never say they have finished launching.
    public static let openingFor: TimeInterval = 10

    /// Whether an app is still opening: not finished launching, and launched less than `openingFor` ago.
    public static func opening(finished: Bool, launched: Date?, now: Date) -> Bool {
        guard !finished, let launched else { return false }
        return now.timeIntervalSince(launched) < openingFor
    }

    /// In how many seconds the first of these apps, still opening, reaches `openingFor`; nil when none is opening.
    public static func openingEnds(launched: [Date], now: Date) -> TimeInterval? {
        launched.map { openingFor - now.timeIntervalSince($0) }.filter { $0 > 0 }.min()
    }

    /// Pinned apps, running apps that aren't pinned in the order given, folders and files, the Trash.
    public static func tiles(items: [DockItem], running: [RunningApp]) -> [DockTile] {
        var tiles: [DockTile] = [], apps = Set<String>()
        func app(_ app: String, pinned: Bool) {
            guard apps.insert(app).inserted else { return }
            let copies = running.filter { $0.app == app }
            tiles.append(DockTile(
                what: .app(app), pinned: pinned, running: !copies.isEmpty, front: copies.contains(where: \.front),
                // An app with one copy ready is ready.
                opening: !copies.isEmpty && copies.allSatisfy(\.opening), id: "app:" + app
            ))
        }
        for item in items where item.kind == .app { item.app.map { app($0, pinned: true) } }
        for running in running { app(running.app, pinned: false) }

        var seen: [String: Int] = [:]
        for item in items where item.kind != .app {
            let key = ["item", item.kind.rawValue, item.name ?? "", item.place?.base64EncodedString() ?? ""].joined(separator: ":")
            let copies = seen[key, default: 0]
            seen[key] = copies + 1
            tiles.append(DockTile(
                what: .item(item), pinned: true, running: false, front: false, opening: false,
                id: copies == 0 ? key : "\(key)#\(copies)"
            ))
        }
        tiles.append(DockTile(what: .trash, pinned: false, running: false, front: false, opening: false, id: "trash"))
        return tiles
    }
}

public struct DockLayout: Hashable, Sendable {
    /// Global, origin at the top left, as `DisplayInfo.frame`.
    public var capsule: CGRect
    public var icon: CGFloat
    /// Each tile's square, in the capsule's own coordinates. They run past its width when it scrolls.
    public var tiles: [CGRect]
    /// How far the tiles run past the capsule. Over 0, it scrolls.
    public var overflow: CGFloat
}

extension Dock {
    public static let sizes: ClosedRange<CGFloat> = 36 ... 64
    public static let startSize: CGFloat = 48

    /// `dockSize` as stored: within `sizes`, and `startSize` when it is absent or not a number.
    public static func size(stored: Double?) -> CGFloat {
        guard let stored, stored.isFinite else { return startSize }
        return min(max(CGFloat(stored), sizes.lowerBound), sizes.upperBound)
    }

    /// How small the icons get before the tiles scroll.
    static let smallest: CGFloat = 28
    /// Off the bottom edge, whatever the size.
    static let lift: CGFloat = 10
    /// Kept free at each side of the display.
    static let margin: CGFloat = 12

    /// A display's usable part with a dock that is up there: it ends `gap` above the capsule. Nil: as it was. Global, from
    /// the top left. Meniscus's own Timeline and music card take it, since the hidden real Dock leaves them the whole height.
    public static func clear(_ usable: CGRect, of layout: DockLayout?, gap: CGFloat = 8) -> CGRect {
        guard let layout, usable.maxY > layout.capsule.minY - gap else { return usable }
        return CGRect(x: usable.minX, y: usable.minY, width: usable.width, height: max(layout.capsule.minY - gap - usable.minY, 0))
    }

    /// Everything is measured from the icon's size `s`, so that it scales as one piece: a gap of `s / 6` between
    /// tiles and `s × 5 / 24` around them. When the tiles don't fit, `s` goes down to the largest whole number
    /// that does, and not below `smallest`; then they scroll. Starting measures, to be set by the pictures.
    public static func layout(tiles count: Int, size: CGFloat, on display: DisplayInfo) -> DockLayout {
        let count = max(count, 0), room = display.frame.width - 2 * margin
        func width(_ s: CGFloat) -> CGFloat {
            CGFloat(count) * s + CGFloat(max(count - 1, 0)) * s / 6 + 2 * s * 5 / 24
        }
        var icon = min(max(size, sizes.lowerBound), sizes.upperBound)
        if width(icon) > room {
            icon.round(.down)
            while icon > smallest, width(icon) > room { icon -= 1 }
        }
        let gap = icon / 6, padding = icon * 5 / 24
        let extent = CGSize(width: min(width(icon), room), height: icon + 2 * padding)
        let capsule = CGRect(
            origin: CGPoint(x: display.frame.minX + (display.frame.width - extent.width) / 2, y: display.frame.maxY - lift - extent.height),
            size: extent
        )
        let tiles = (0 ..< count).map {
            CGRect(x: padding + CGFloat($0) * (icon + gap), y: padding, width: icon, height: icon)
        }
        return DockLayout(capsule: capsule, icon: icon, tiles: tiles, overflow: max(width(icon) - extent.width, 0))
    }
}

/// What a click on a tile does (docs/DOCK.md, "Tiles").
public enum DockAction: Hashable, Sendable {
    case open(String), hide(String), openTrash
    /// Its panel above the tile: a Finder folder's, or an app folder's.
    case openFolder(DockItem)
    case openFile(DockItem)

    /// Whether it brings an app forward, the Trash's Finder included: then a bar panel open over the screen closes, as it would
    /// for a click on that app (plan, Question 16).
    public var bringsForward: Bool {
        switch self {
        case .open, .openTrash, .openFile: true
        case .hide, .openFolder: false
        }
    }
}

extension Dock {
    /// Opens an app or brings it forward, and hides the one in front. The Trash and a file open, and a folder's panel.
    public static func click(_ tile: DockTile) -> DockAction {
        switch tile.what {
        case let .app(app): tile.front ? .hide(app) : .open(app)
        case let .item(item): item.kind == .file ? .openFile(item) : .openFolder(item)
        case .trash: .openTrash
        }
    }

    /// The tile under `x`, in the capsule's coordinates, with the tiles moved along by `scroll`. Each tile takes half of the
    /// gap at either side; the ends belong to none.
    public static func tile(at x: CGFloat, in layout: DockLayout, scroll: CGFloat = 0) -> Int? {
        let x = x + scroll, half = layout.icon / 12
        return layout.tiles.firstIndex { $0.minX - half <= x && x < $0.maxX + half }
    }
}

extension Dock {
    /// Where a tile let go at `point` lands, counted in the tiles as they are, from 0 to their count: before the first tile
    /// whose middle is right of it. Nil more than an icon above the capsule: off the dock.
    public static func slot(at point: CGPoint, in layout: DockLayout, scroll: CGFloat = 0) -> Int? {
        guard point.y >= -layout.icon else { return nil }
        let x = point.x + scroll
        return layout.tiles.firstIndex { $0.midX > x } ?? layout.tiles.count
    }

    /// The list after tile `from` lands at `slot`, or off the dock. A pinned app moves among the pinned and no further, and
    /// off the dock it is unpinned. An app that only runs is pinned where it lands among the pinned. Folders and files move among
    /// themselves, and off the dock are gone from it. A drop where the tile was, and the Trash, change nothing.
    public static func dragged(_ from: Int, to slot: Int?, tiles: [DockTile], items: [DockItem]) -> [DockItem] {
        guard tiles.indices.contains(from) else { return items }
        if case let .item(item) = tiles[from].what {
            guard let slot else { return DockList.replacing(item, with: nil, in: items) }
            guard slot != from, slot != from + 1 else { return items }
            return DockList.placing([item], at: tiles.prefix(slot).filter { if case .item = $0.what { true } else { false } }.count, in: items)
        }
        guard case let .app(app) = tiles[from].what else { return items }
        let pinned = tiles[from].pinned
        guard let slot else { return pinned ? DockList.unpinning(app, in: items) : items }
        guard slot != from, slot != from + 1 else { return items }
        // Counted without it, as `DockList.pinning` counts.
        let place = slot > from ? slot - 1 : slot
        let apps = tiles.filter { tile in
            if case .app = tile.what { tile.pinned } else { false }
        }.count - (pinned ? 1 : 0)
        if pinned { return DockList.pinning(app, at: min(place, apps), in: items) }
        return place <= apps ? DockList.pinning(app, at: place, in: items) : items
    }
}

extension Dock {
    /// Whether `x` is between tiles rather than on one: in the gaps, or the outer quarter of an icon on either side. An
    /// app let go on the middle half of another goes into a folder with it (docs/DOCK.md, "Folders").
    public static func between(_ x: CGFloat, in layout: DockLayout, scroll: CGFloat = 0) -> Bool {
        let x = x + scroll
        return !layout.tiles.contains { abs($0.midX - x) < $0.width / 4 }
    }

    /// The list after apps dropped from elsewhere land at `slot`, in their order: pinned there among the pinned, and one
    /// already pinned moved as it is. Past the pinned, they go after the last.
    public static func dropping(_ apps: [String], at slot: Int, tiles: [DockTile], items: [DockItem]) -> [DockItem] {
        var seen = Set<String>()
        let apps = apps.filter { seen.insert($0).inserted }
        let before = tiles.prefix(slot).filter { tile in
            if case let .app(app) = tile.what { tile.pinned && !apps.contains(app) } else { false }
        }.count
        let moving = apps.map { app in items.first { DockList.pinned($0) == app } ?? .app(app) }
        var list = apps.reduce(items) { DockList.unpinning($1, in: $0) }
        for (offset, item) in moving.enumerated() { list = DockList.inserting(item, at: before + offset, in: list) }
        return list
    }
}
