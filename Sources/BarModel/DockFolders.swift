// Folders and files in the dock (docs/DOCK.md, "Folders" and "Drops"): what a folder's panel lists, the list of what is pinned
// with them in it, and what a tile or a file does where it is let go. Pure.

import CoreGraphics
import Foundation

/// One thing in a folder's panel.
public struct DockEntry: Hashable, Sendable, Identifiable {
    /// In the order they sort by kind.
    public enum Kind: Int, CaseIterable, Sendable {
        case folder, app, document, image, video, sound, other

        public var name: String {
            switch self {
            case .folder: "Folders"
            case .app: "Apps"
            case .document: "Documents"
            case .image: "Images"
            case .video: "Videos"
            case .sound: "Sounds"
            case .other: "Other"
            }
        }
    }

    /// A path, or for an app folder's app what `RunningApp` calls it.
    public var id: String
    public var name: String
    public var kind: Kind
    /// Nil for a folder.
    public var size: Int?
    /// When it was last changed.
    public var date: Date?

    public init(id: String, name: String, kind: Kind, size: Int? = nil, date: Date? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.size = size
        self.date = date
    }
}

public enum DockSort: String, CaseIterable, Sendable {
    case name, kind, size, date

    public var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

public enum DockFolder {
    /// `kind` nil for all. Every word of the search has to be in the name. What is alike goes by name, and what has no size or
    /// date comes last. Folders are among the rest, as in Finder, and first only by kind.
    public static func shown(_ all: [DockEntry], search: String, kind: DockEntry.Kind?, sort: DockSort) -> [DockEntry] {
        let words = search.split(whereSeparator: \.isWhitespace)
        let found = all.filter { entry in
            (kind == nil || entry.kind == kind) && words.allSatisfy { entry.name.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
        return found.sorted { one, other in
            switch sort {
            case .kind where one.kind != other.kind: return one.kind.rawValue < other.kind.rawValue
            case .size where one.size != other.size: return one.size ?? -1 > other.size ?? -1
            case .date where one.date != other.date: return one.date ?? .distantPast > other.date ?? .distantPast
            default: return one.name.localizedStandardCompare(other.name) == .orderedAscending
            }
        }
    }

    public static func kinds(in all: [DockEntry]) -> [DockEntry.Kind] {
        let found = Set(all.map(\.kind))
        return DockEntry.Kind.allCases.filter(found.contains)
    }

    /// The name, or with the first number that is free, as Finder numbers them. A disk usually takes "a" and "A" for one name.
    public static func free(_ name: String, taken: Set<String>) -> String {
        let taken = Set(taken.map { $0.lowercased() })
        guard taken.contains(name.lowercased()) else { return name }
        let dot = name.lastIndex(of: ".").flatMap { $0 == name.startIndex ? nil : $0 } ?? name.endIndex
        var number = 2
        while taken.contains("\(name[..<dot]) \(number)\(name[dot...])".lowercased()) { number += 1 }
        return "\(name[..<dot]) \(number)\(name[dot...])"
    }

    /// The colours a folder can have, beside none.
    public static let colours: [(name: String, hex: String)] = [
        ("Red", "E5484D"), ("Orange", "F2762E"), ("Yellow", "E8B322"), ("Green", "2FA66C"), ("Blue", "3E7BFA"), ("Purple", "8A56D6"), ("Grey", "7C8290"),
    ]
}

// MARK: The list

extension DockList {
    /// What a new app folder is called until it gets a name.
    public static let groupName = "Apps"

    /// Apps let go on the pinned or running app `target`: a folder of it and them, at the end. Pinned ones go into it with their
    /// own pictures.
    public static func grouping(_ apps: [String], onto target: String, in items: [DockItem]) -> [DockItem] {
        let apps = apps.filter { $0 != target }
        guard !apps.isEmpty else { return items }
        let all = [target] + apps, holds = all.map { app in items.first { pinned($0) == app } ?? .app(app) }
        return all.reduce(items) { unpinning($1, in: $0) } + [DockItem(kind: .appFolder, name: groupName, holds: holds)]
    }

    public static func adding(_ apps: [String], to folder: DockItem, in items: [DockItem]) -> [DockItem] {
        var next = folder, holds = folder.holds ?? []
        for app in apps where !holds.contains(where: { $0.app == app }) { holds.append(items.first { pinned($0) == app } ?? .app(app)) }
        next.holds = holds
        return replacing(folder, with: next, in: apps.reduce(items) { unpinning($1, in: $0) })
    }

    /// Back on the dock by itself. A folder with nothing left in it goes.
    public static func taking(_ app: String, outOf folder: DockItem, in items: [DockItem]) -> [DockItem] {
        guard let item = folder.holds?.first(where: { $0.app == app }) else { return items }
        var next = folder
        next.holds = folder.holds?.filter { $0.app != app }
        let items = replacing(folder, with: next.holds?.isEmpty == false ? next : nil, in: items)
        return items.contains { pinned($0) == app } ? items : inserting(item, at: nil, in: items)
    }

    /// All of its apps back on the dock by themselves.
    public static func ungrouping(_ folder: DockItem, in items: [DockItem]) -> [DockItem] {
        (folder.holds ?? []).compactMap(\.app).reduce((items, folder)) { state, app in
            let items = taking(app, outOf: state.1, in: state.0)
            var folder = state.1
            folder.holds = folder.holds?.filter { $0.app != app }
            return (items, folder)
        }.0
    }

    /// The first that is the same, or gone with nil.
    public static func replacing(_ item: DockItem, with next: DockItem?, in items: [DockItem]) -> [DockItem] {
        guard let index = items.firstIndex(of: item) else { return items }
        var items = items
        if let next { items[index] = next } else { items.remove(at: index) }
        return items
    }

    /// Folders and files, at `index` among those there are, from 0; past the last, at the end. One that is there already moves.
    public static func placing(_ new: [DockItem], at index: Int, in items: [DockItem]) -> [DockItem] {
        let places = items.filter { pinned($0) == nil }
        let before = places.prefix(max(index, 0)).filter { !new.contains($0) }.count
        var items = items.filter { !new.contains($0) }
        let left = items.indices.filter { pinned(items[$0]) == nil }
        items.insert(contentsOf: new, at: left.indices.contains(before) ? left[before] : items.endIndex)
        return items
    }
}

// MARK: Letting go

/// Where a held tile is: between others, where they make room for it, or on one it would go into a folder with.
public struct DockHold: Hashable, Sendable {
    /// As `Dock.slot`.
    public var slot: Int?
    public var into: Int?

    public init(slot: Int?, into: Int?) {
        self.slot = slot
        self.into = into
    }
}

/// What files from elsewhere do where they are let go. The numbers are tiles', counted from 0, but for `pin` and `place`.
public enum DockDrop: Hashable, Sendable {
    case open(Int, with: String), trash(Int)
    /// Into the Finder folder.
    case move(Int)
    /// Apps into a folder: the app's that is there, or the app folder.
    case group(Int)
    /// Apps pinned, at a slot among all tiles.
    case pin(Int)
    /// Folders and files pinned, at a place among those there are.
    case place(Int)

    /// The tile it is about.
    public var tile: Int? {
        switch self {
        case let .open(tile, _), let .trash(tile), let .move(tile), let .group(tile): tile
        case .pin, .place: nil
        }
    }
}

extension Dock {
    /// Which square a tile sits in while tile `from` is held: the others leave its room, at `slot` or where it was.
    public static func square(_ index: Int, held from: Int?, slot: Int?, in layout: DockLayout) -> CGRect {
        guard let from else { return layout.tiles[index] }
        let room = slot.map { $0 > from ? $0 - 1 : $0 } ?? from, other = index < from ? index : index - 1
        return layout.tiles[min(max(other < room ? other : other + 1, 0), layout.tiles.count - 1)]
    }

    /// Where held tile `from` is, with its middle at `point`. `was`: its slot until now. On the middle half of another app or an
    /// app folder, where that is drawn now, it would go into a folder, and the room stays where it is, or the other would slip
    /// away from under it.
    public static func hold(_ from: Int, at point: CGPoint, was slot: Int?, tiles: [DockTile], in layout: DockLayout, scroll: CGFloat = 0) -> DockHold {
        let next = self.slot(at: point, in: layout, scroll: scroll)
        guard tiles.indices.contains(from), case .app = tiles[from].what, point.y >= 0, point.y < layout.capsule.height, slot != nil else { return DockHold(slot: next, into: nil) }
        let x = point.x + scroll
        let into = tiles.indices.prefix(layout.tiles.count).first { index in
            guard index != from, takesApps(tiles[index]) else { return false }
            let square = square(index, held: from, slot: slot, in: layout)
            return abs(square.midX - x) < square.width / 4
        }
        return into == nil ? DockHold(slot: next, into: nil) : DockHold(slot: slot, into: into)
    }

    private static func takesApps(_ tile: DockTile) -> Bool {
        switch tile.what {
        case .app: true
        case let .item(item): item.kind == .appFolder
        case .trash: false
        }
    }

    /// `apps`: every one of the files is an app. `index`: the tile under the pointer, its lifted top included.
    public static func drop(apps: Bool, on index: Int?, at point: CGPoint, tiles: [DockTile], in layout: DockLayout, scroll: CGFloat = 0) -> DockDrop? {
        let index = index.flatMap { tiles.indices.contains($0) ? $0 : nil }, x = point.x + scroll
        let inside = point.y >= 0 && point.y < layout.capsule.height, between = between(point.x, in: layout, scroll: scroll)
        if !apps, inside, between {
            // Right of the last app, up to the middle of the Trash, is where folders and files are.
            let apps = tiles.lastIndex { if case .app = $0.what { true } else { false } }.map { layout.tiles[$0].midX } ?? 0
            let places = tiles.indices.filter { if case .item = tiles[$0].what { true } else { false } }
            if x > apps, let trash = layout.tiles.last, x < trash.midX { return .place(places.filter { layout.tiles[$0].midX < x }.count) }
        }
        if let index {
            switch tiles[index].what {
            case .trash: return .trash(index)
            case let .app(app) where !apps: return .open(index, with: app)
            case .app where !between: return .group(index)
            case let .item(item) where !between:
                switch item.kind {
                case .folder: return .move(index)
                case .appFolder where apps: return .group(index)
                case .appFolder, .file, .app: return nil
                }
            default: break
            }
        }
        guard apps, inside, between, let slot = slot(at: point, in: layout, scroll: scroll) else { return nil }
        return .pin(slot)
    }
}
