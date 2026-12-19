// The dock's stored list (docs/DOCK.md, "What is stored"): what is pinned, in order, as `dockItems`. Pure.
//
// Later releases read what this one writes, and this one may read what a later one wrote: an item it can't
// read is left out, and the rest kept.

import Foundation

public struct DockItem: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case app, appFolder, folder, file }

    public var kind: Kind
    /// Bundle identifier, for an app.
    public var app: String?
    /// Bookmark, for a folder or file.
    public var place: Data?
    /// For an app folder.
    public var name: String?
    public var colour: String?
    public var icon: Data?
    /// An app folder's apps.
    public var holds: [DockItem]?

    public init(
        kind: Kind, app: String? = nil, place: Data? = nil, name: String? = nil, colour: String? = nil,
        icon: Data? = nil, holds: [DockItem]? = nil
    ) {
        self.kind = kind
        self.app = app
        self.place = place
        self.name = name
        self.colour = colour
        self.icon = icon
        self.holds = holds
    }

    public static func app(_ bundle: String) -> DockItem { DockItem(kind: .app, app: bundle) }
}

public enum DockList {
    /// What can't be read is left out, and the rest kept in order.
    public static func read(_ data: Data?) -> [DockItem] {
        guard let data, let items = try? JSONDecoder().decode([Readable].self, from: data) else { return [] }
        return items.compactMap(\.item)
    }

    public static func data(_ items: [DockItem]) -> Data {
        (try? JSONEncoder().encode(items)) ?? Data("[]".utf8)
    }

    /// Adds the apps that are missing, after the last app. Never removes or reorders.
    public static func adding(_ apps: [String], to items: [DockItem]) -> [DockItem] {
        var have = Set(items.compactMap(pinned))
        let missing = apps.filter { have.insert($0).inserted }
        var items = items
        items.insert(contentsOf: missing.map(DockItem.app), at: afterLastApp(in: items))
        return items
    }

    /// `index` counts apps only; nil is after the last app. An app already pinned moves there as it is, with its picture.
    public static func pinning(_ app: String, at index: Int?, in items: [DockItem]) -> [DockItem] {
        let item = items.first { pinned($0) == app } ?? .app(app)
        return inserting(item, at: index, in: unpinning(app, in: items))
    }

    /// `item` where `pinning` puts an app.
    static func inserting(_ item: DockItem, at index: Int?, in items: [DockItem]) -> [DockItem] {
        var items = items
        let apps = items.indices.filter { pinned(items[$0]) != nil }
        let place = index.map { max($0, 0) }.flatMap { apps.indices.contains($0) ? apps[$0] : nil }
        items.insert(item, at: place ?? afterLastApp(in: items))
        return items
    }

    public static func unpinning(_ app: String, in items: [DockItem]) -> [DockItem] {
        items.filter { pinned($0) != app }
    }

    /// A pinned app's own picture, or nil for its icon again. Nothing moves.
    public static func settingIcon(_ icon: Data?, for app: String, in items: [DockItem]) -> [DockItem] {
        items.map { item in
            guard pinned(item) == app else { return item }
            var item = item
            item.icon = icon
            return item
        }
    }

    /// The apps the macOS Dock shows: Finder first, as it has it, then `persistent-apps` from `com.apple.dock`, each entry's
    /// `tile-data` › `bundle-identifier`, once each. An entry without one is passed over (research/023 C).
    public static func macOSApps(_ persistentApps: Any?) -> [String] {
        let listed = (persistentApps as? [Any] ?? []).compactMap { entry in
            ((entry as? [String: Any])?["tile-data"] as? [String: Any])?["bundle-identifier"] as? String
        }
        var seen = Set<String>()
        return (["com.apple.finder"] + listed).filter { seen.insert($0).inserted }
    }

    /// The bundle identifier of an app the list pins, as opposed to a folder or a file.
    static func pinned(_ item: DockItem) -> String? {
        item.kind == .app ? item.app : nil
    }

    private static func afterLastApp(in items: [DockItem]) -> Int {
        items.lastIndex { pinned($0) != nil }.map { $0 + 1 } ?? 0
    }

    /// One element of the list, decoded on its own so that one that fails doesn't take the rest with it.
    private struct Readable: Decodable {
        var item: DockItem?
        init(from decoder: any Decoder) throws { item = try? DockItem(from: decoder) }
    }
}
