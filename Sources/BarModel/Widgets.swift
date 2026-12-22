// The widgets of the tray (docs/WIDGETS.md): which there are, where each shows, and which of them opens up. Pure.

import CoreGraphics

public enum WidgetKind: String, CaseIterable, Codable, Sendable, Identifiable {
    /// In the order they stand in until the person changes it.
    case mail, calls, agents, system, weather, tools, reminders, notes, photos, windows

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .mail: "Mail"
        case .calls: "Calls"
        case .agents: "Developer and agents"
        case .system: "System"
        case .weather: "Weather"
        case .tools: "Tools"
        case .reminders: "Reminders"
        case .notes: "Notes"
        case .photos: "Photos"
        case .windows: "Windows"
        }
    }

    /// Under its name in Settings.
    public var line: String {
        switch self {
        case .mail: "Unread, with a preview"
        case .calls: "Time, mute, what is next"
        case .agents: "Questions, usage, builds"
        case .system: "CPU, memory, heat"
        case .weather: "Now, today and the week"
        case .tools: "Microphone, colour, screenshots"
        case .reminders: "Today, ticked off here"
        case .notes: "One pinned, the latest below"
        case .photos: "One album, turning"
        case .windows: "Switcher and layouts"
        }
    }

    /// Which of two that both have something to say opens up: the lower.
    var urgency: Int {
        switch self {
        case .agents: 0
        case .calls: 1
        case .reminders: 2
        case .mail: 3
        case .weather: 4
        case .system: 5
        case .tools: 6
        case .windows: 7
        case .notes, .photos: 8
        }
    }
}

public enum WidgetPlace: String, CaseIterable, Codable, Sendable {
    case off, bar, dock
}

public struct TrayTile: Hashable, Sendable, Identifiable {
    public var kind: WidgetKind
    /// How wide it is while it is open, with icons of 48 points; nil for a tile as large as an icon.
    public var live: CGFloat?
    /// How wide it is while it is quiet, if it shows more than fits in a square; nil where there is no room for that.
    public var wide: CGFloat?
    public var id: WidgetKind { kind }

    public init(_ kind: WidgetKind, live: CGFloat? = nil, wide: CGFloat? = nil) { (self.kind, self.live, self.wide) = (kind, live, wide) }
}

public enum Tray {
    /// The most urgent of those that are live, open and first; the others as they are, in their order.
    public static func tiles(_ kinds: [WidgetKind], live: [WidgetKind: CGFloat], wide: [WidgetKind: CGFloat] = [:]) -> [TrayTile] {
        func quiet(_ kind: WidgetKind) -> TrayTile { TrayTile(kind, wide: wide[kind]) }
        guard let open = kinds.filter({ live[$0] != nil }).min(by: { $0.urgency < $1.urgency }) else { return kinds.map(quiet) }
        return [TrayTile(open, live: live[open])] + kinds.filter { $0 != open }.map(quiet)
    }

    /// The stored order, with those it doesn't know after it, and none twice.
    public static func order(stored: [String]) -> [WidgetKind] {
        var seen = Set<WidgetKind>()
        return (stored.compactMap(WidgetKind.init) + WidgetKind.allCases).filter { seen.insert($0).inserted }
    }

    /// Each tile's square in the tray, from the tray's left, with icons `s` wide.
    public static func frames(_ tiles: [TrayTile], icon s: CGFloat) -> [CGRect] {
        var x = s * 5 / 24
        return tiles.map { tile in
            let width = (tile.live ?? tile.wide).map { $0 * s / 48 } ?? s
            defer { x += width + s / 6 }
            return CGRect(x: x, y: s * 5 / 24, width: width, height: s)
        }
    }

    static func width(_ tiles: [TrayTile], icon s: CGFloat) -> CGFloat { (frames(tiles, icon: s).last?.maxX ?? 0) + s * 5 / 24 }
}
