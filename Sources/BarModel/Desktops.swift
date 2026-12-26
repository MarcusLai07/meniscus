// The Workspaces widget's rules (docs/WORKSPACES.md): which desktops there are, which one shows on
// each display, which apps are on each, how to get to one, and how wide the tiles are. Pure.
//
// macOS keeps a settings file that lists the desktops and the windows on each, but writes it some
// seconds late. What shows now comes from the windows on screen instead: every desktop has
// windows of its own behind everything else, there only while it shows (research/015).

import CoreGraphics

public struct Desktop: Hashable, Sendable, Identifiable {
    /// macOS's number for it, which stays with it when desktops are moved.
    public var id: Int
    /// The display's UUID, or "Main".
    public var display: String
    /// The N of "Switch to Desktop N", counted across displays. Nil for a full-screen app's.
    public var number: Int?

    public init(id: Int, display: String, number: Int?) {
        self.id = id
        self.display = display
        self.number = number
    }
}

/// A window, as far as desktops go.
public struct DesktopWindow: Hashable, Sendable {
    public var id: Int
    public var app: Int32
    /// An app's ordinary window, rather than a panel, a menu or part of the desktop.
    public var ordinary: Bool
    /// Behind everything, where the desktop's own windows are.
    public var behind: Bool
    /// The display its middle is on, by the file's name for it; empty when the file has none.
    public var display: String
    public var frame: CGRect
    /// The displays it lies just past an edge of, as small as Stage Manager makes one it puts away.
    public var past: Set<String>

    public init(id: Int, app: Int32, ordinary: Bool = true, behind: Bool = false, display: String = "Main", frame: CGRect = .zero, past: Set<String> = []) {
        self.id = id
        self.app = app
        self.ordinary = ordinary
        self.behind = behind
        self.display = display
        self.frame = frame
        self.past = past
    }

    /// Where a window fills the display, Stage Manager's strip gives way past the edge, onto the next display if there is one: 205 × 161
    /// points, 102 from the edge (seen live 2026-12-27). An ordinary window can be there too.
    public static func past(_ frame: CGRect, _ displays: [(name: String, frame: CGRect)]) -> Set<String> {
        guard frame.width <= 320, frame.height <= 320 else { return [] }
        return Set(displays.filter { display in
            let gap = max(display.frame.minX - frame.maxX, frame.minX - display.frame.maxX)
            return 0 ... 200 ~= gap && display.frame.minY ... display.frame.maxY ~= frame.midY
        }.map(\.name))
    }
}

/// What the file says.
public struct DesktopsFile: Equatable, Sendable {
    public var desktops: [Desktop] = []
    /// The windows on each desktop, by the desktop's id.
    public var windows: [Int: Set<Int>] = [:]
    /// The desktops that show, as of when the file was written.
    public var showing: Set<Int> = []

    public init(desktops: [Desktop] = [], windows: [Int: Set<Int>] = [:], showing: Set<Int> = []) {
        self.desktops = desktops
        self.windows = windows
        self.showing = showing
    }

    /// `configuration` is the value of "SpacesDisplayConfiguration". Displays that aren't connected
    /// are in there as well, with no desktops.
    public init(_ configuration: [String: Any]) {
        var named: [String: Set<Int>] = [:]
        for space in configuration["Space Properties"] as? [[String: Any]] ?? [] {
            guard let name = space["name"] as? String else { continue }
            named[name] = Set(space["windows"] as? [Int] ?? [])
        }
        let data = configuration["Management Data"] as? [String: Any]
        var number = 0
        for monitor in data?["Monitors"] as? [[String: Any]] ?? [] {
            guard let display = monitor["Display Identifier"] as? String else { continue }
            let spaces = monitor["Spaces"] as? [[String: Any]] ?? []
            for space in spaces {
                guard let id = space["ManagedSpaceID"] as? Int else { continue }
                let plain = space["type"] as? Int ?? 0 == 0
                if plain { number += 1 }
                desktops.append(Desktop(id: id, display: display, number: plain ? number : nil))
                if let name = space["uuid"] as? String { windows[id] = named[name] ?? [] }
            }
            if !spaces.isEmpty, let id = (monitor["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? Int { showing.insert(id) }
        }
    }
}

/// One desktop as the widget shows it.
public struct DesktopTile: Hashable, Sendable, Identifiable {
    public var id: Int { desktop.id }
    public var desktop: Desktop
    /// In the order their windows were first made, so icons don't change places with every click.
    public var apps: [Int32]
    public var showing: Bool

    public init(desktop: Desktop, apps: [Int32], showing: Bool) {
        self.desktop = desktop
        self.apps = apps
        self.showing = showing
    }
}

/// Puts the file and the windows on screen together, and remembers what it saw.
public struct DesktopsState: Equatable, Sendable {
    public private(set) var file = DesktopsFile()
    public private(set) var showing: Set<Int> = []
    /// The ordinary windows last known on each desktop.
    private var known: [Int: Set<Int>] = [:]
    private var apps: [Int: Int32] = [:]
    /// The windows behind everything that were on screen with each desktop. After a screen comes or
    /// goes, macOS makes new ones and can leave its file as it was for hours (research/015).
    private var signs: [Int: Set<Int>] = [:]
    /// The windows, of any kind of app, that each full-screen app's desktop was last known to have.
    private var full: [Int: Set<Int>] = [:]
    /// Those of them that have none left. macOS can leave them in its file for an hour when the app ended in full screen (seen
    /// live 2026-12-17).
    private var gone: Set<Int> = []
    /// The display each window stood on before it was put away past an edge.
    private var homes: [Int: String] = [:]
    private var last: [DesktopWindow] = []
    private var lastMoved = -Double.infinity

    /// How long every window must stand still before its place counts. While a desktop slides, its
    /// windows slide along, and pass over the next display.
    public static let still = 0.25
    /// The windows have stood still; if not, another reading is worth it soon.
    public private(set) var settled = false

    public init() {}

    /// `onScreen` are the windows on screen at `now`, in seconds, and `all` every window there is.
    /// Returns whether anything the tiles show changed.
    public mutating func read(file next: DesktopsFile, onScreen: Set<Int>, all: [DesktopWindow], now time: Double) -> Bool {
        // There is always a desktop, and a window: one of them wasn't read.
        guard !next.desktops.isEmpty, !all.isEmpty else { return false }
        let before = tiles
        let fresh = next != file
        file = next
        let backs = all.filter(\.behind), behind = Set(backs.map(\.id)), ordinary = all.filter(\.ordinary)
        let open = all.filter { !$0.behind }
        let visible = ordinary.filter { onScreen.contains($0.id) }.sorted { $0.id < $1.id }
        if visible != last { (last, lastMoved) = (visible, time) }
        settled = time - lastMoved >= Self.still
        // The list has been seen to come back empty for one reading, so nothing is gone until it settles.
        let listed = Dictionary(ordinary.map { ($0.id, $0.app) }, uniquingKeysWith: { first, _ in first })
        apps = settled ? listed : apps.merging(listed) { _, new in new }
        var uses: [Int: Int] = [:]
        for windows in next.windows.values { for window in windows { uses[window, default: 0] += 1 } }
        if settled {
            for window in visible where window.past.isEmpty { homes[window.id] = window.display }
            homes = homes.filter { listed[$0.key] != nil }
        }
        // By its middle, one put away past an edge is on the next display. The file knows better, or where it stood before.
        let places = Dictionary(visible.map { window in
            let written = next.desktops.first { uses[window.id] == 1 && next.windows[$0.id]?.contains(window.id) == true }?.display
            return (window.id, [written, homes[window.id]].compactMap { $0 }.first(where: window.past.contains) ?? window.display)
        }, uniquingKeysWith: { first, _ in first })

        // Desktops that don't show: what the file says. It leaves out minimised and hidden windows.
        for desktop in next.desktops where fresh || known[desktop.id] == nil { known[desktop.id] = next.windows[desktop.id] ?? [] }
        known = known.filter { id, _ in next.desktops.contains { $0.id == id } }
        for id in known.keys { known[id]?.formIntersection(apps.keys) }
        // A hidden app's desktop stays, with the windows it had.
        for desktop in next.desktops where desktop.number == nil && (fresh || full[desktop.id] == nil) {
            let written = (next.windows[desktop.id] ?? []).filter { uses[$0] == 1 }
            if !written.isEmpty || full[desktop.id] == nil { full[desktop.id] = written }
        }
        full = full.filter { id, _ in known[id] != nil }
        // One whose windows behind everything were replaced has to be learned again.
        signs = signs.filter { id, windows in known[id] != nil && (!settled || windows.isSubset(of: behind)) }

        var now: Set<Int> = []
        for (display, desktops) in Dictionary(grouping: next.desktops, by: \.display) {
            let own = desktops.map { desktop in (next.windows[desktop.id] ?? []).filter { uses[$0] == 1 && behind.contains($0) } }
            let there = zip(desktops, own).filter { !$1.isEmpty && $1.filter(onScreen.contains).count * 2 > $1.count }.map(\.0)
            let blank = zip(desktops, own).filter(\.1.isEmpty).map(\.0)
            let old = desktops.first { showing.contains($0.id) }
            // Two while one slides in: wait for the end. None: the only one without such windows, or
            // else it can't be told this way, so go by the file.
            let here = visible.filter { places[$0.id] == display }.map(\.id)
            let back = Set(backs.filter { $0.display == display && onScreen.contains($0.id) }.map(\.id))
            let sure = there.count == 1 ? there[0] : !there.isEmpty ? nil : blank.count == 1 ? blank[0]
                : told(of: blank, here: here.filter { uses[$0, default: 0] < 2 }, back: back)
            if let sure {
                now.insert(sure.id)
            } else if let old, there.count > 1 || !fresh {
                now.insert(old.id)
            } else if let written = desktops.first(where: { next.showing.contains($0.id) }) {
                now.insert(written.id)
            }
            // The one that shows: what is on screen.
            guard settled, let sure, sure == old else { continue }
            known[sure.id] = Set(here)
            signs[sure.id] = back
            // Some windows are on every desktop; the rest can have come from another one.
            let moved = here.filter { uses[$0, default: 0] < 2 }
            for id in known.keys where id != sure.id { known[id]?.subtract(moved) }
            if sure.number == nil { full[sure.id] = Set(open.filter { $0.display == display && onScreen.contains($0.id) && uses[$0.id, default: 0] < 2 }.map(\.id)) }
            // A full-screen app's desktop is there as long as one of its windows is, and isn't on another one now.
            for desktop in desktops where desktop.number == nil && desktop.id != sure.id {
                let left = open.contains { window in
                    full[desktop.id]?.contains(window.id) == true && !onScreen.contains(window.id) && !known.contains { $0 != desktop.id && $1.contains(window.id) }
                }
                if left { gone.remove(desktop.id) } else { gone.insert(desktop.id) }
            }
        }
        gone = gone.intersection(full.keys).subtracting(now)
        showing = now
        return tiles != before
    }

    /// The one of `desktops` that shows, where the file doesn't know what is behind their windows: the
    /// one that was seen with what is behind now; else the one most windows on screen belong to; else
    /// the only one never seen that isn't known to have windows, as those would be on screen.
    private func told(of desktops: [Desktop], here: [Int], back: Set<Int>) -> Desktop? {
        let seen = desktops.filter { signs[$0.id].map { !$0.isEmpty && $0.isSubset(of: back) } ?? false }
        if !seen.isEmpty { return seen.count == 1 ? seen[0] : nil }
        let new = desktops.filter { signs[$0.id] == nil }
        let votes = new.map { desktop in here.filter { known[desktop.id]?.contains($0) == true }.count }
        if let most = votes.max(), most > 0 { return votes.filter { $0 == most }.count == 1 ? new[votes.firstIndex(of: most)!] : nil }
        // Something behind that no desktop had, or this is one the file hasn't got yet.
        let empty = new.filter { known[$0.id]?.isEmpty != false }
        return empty.count == 1 && !back.isSubset(of: signs.values.reduce(into: []) { $0.formUnion($1) }) ? empty[0] : nil
    }

    public var tiles: [DesktopTile] {
        file.desktops.filter { !gone.contains($0.id) }.map { desktop in
            var seen: Set<Int32> = []
            let order = (known[desktop.id] ?? []).sorted().compactMap { apps[$0] }.filter { seen.insert($0).inserted }
            return DesktopTile(desktop: desktop, apps: order, showing: showing.contains(desktop.id))
        }
    }
}

/// One press of a shortcut on the way to a desktop.
public enum DesktopStep: Hashable, Sendable {
    /// "Switch to Desktop N".
    case number(Int)
    /// "Move left a space" and "Move right a space".
    case left, right
}

public enum DesktopRoute {
    /// How to get to `target`: straight there where that shortcut is on, else a desktop at a time.
    /// Nil when it shows already, or neither is possible.
    public static func next(to target: Int, tiles: [DesktopTile], numbers: Set<Int>, steps: Bool) -> DesktopStep? {
        guard let tile = tiles.first(where: { $0.id == target }), !tile.showing else { return nil }
        if let number = tile.desktop.number, numbers.contains(number) { return .number(number) }
        let row = tiles.filter { $0.desktop.display == tile.desktop.display }
        guard steps, let to = row.firstIndex(where: { $0.id == target }), let from = row.firstIndex(where: \.showing) else { return nil }
        return to < from ? .left : .right
    }
}

/// The tiles' sizes.
public enum DesktopStrip {
    /// macOS's icons have a margin of their own, so they look about 15 points wide.
    public static let icon: CGFloat = 18
    public static let between: CGFloat = 2
    public static let padding: CGFloat = 4
    public static let gap: CGFloat = 4
    /// A desktop with no windows, or any desktop when there is no room for icons.
    public static let dot: CGFloat = 16
    /// How many icons a tile shows: fewer when the bar is crowded, and none at the last.
    public static let limits = [5, 4, 3, 2, 1, 0]

    public static func width(_ tile: DesktopTile, limit: Int) -> CGFloat {
        let count = CGFloat(min(tile.apps.count, limit))
        return count == 0 ? dot : 2 * padding + count * icon + (count - 1) * between
    }

    public static func width(_ tiles: [DesktopTile], limit: Int) -> CGFloat {
        tiles.reduce(0) { $0 + width($1, limit: limit) } + CGFloat(max(tiles.count - 1, 0)) * gap
    }

    /// Every width it can take, widest first.
    public static func widths(_ tiles: [DesktopTile]) -> [CGFloat] {
        guard !tiles.isEmpty else { return [] }
        return limits.map { width(tiles, limit: $0) }.reduce(into: []) { if $0.last != $1 { $0.append($1) } }
    }

    /// The most icons a tile that fit in `room` may show.
    public static func limit(_ tiles: [DesktopTile], in room: CGFloat) -> Int {
        limits.first { width(tiles, limit: $0) <= room + 0.5 } ?? 0
    }
}
