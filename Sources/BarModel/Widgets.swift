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

/// Every widget as Settings lists it: the large ones and those of the tray, all in the same way.
public enum WidgetEntry: Hashable, Sendable, Identifiable {
    case music, workspaces, timeline, visualizer
    case tray(WidgetKind)

    public struct Group: Sendable, Identifiable {
        public var title: String
        public var entries: [WidgetEntry]
        public var id: String { title }
    }

    /// By what they are for, so that one is found without reading all of them.
    public static let groups = [
        Group(title: "Desktop and music", entries: [.music, .workspaces, .timeline, .visualizer]),
        Group(title: "Your day", entries: [.weather, .calls, .reminders, .mail, .notes, .photos].map(WidgetEntry.tray)),
        Group(title: "Your Mac", entries: [.system, .windows, .tools, .agents].map(WidgetEntry.tray)),
    ]

    public var id: String {
        switch self {
        case .music: "music"
        case .workspaces: "workspaces"
        case .timeline: "timeline"
        case .visualizer: "visualizer"
        case let .tray(kind): kind.rawValue
        }
    }

    public var title: String {
        switch self {
        case .music: "YouTube Music"
        case .workspaces: "Workspaces"
        case .timeline: "Timeline"
        case .visualizer: "Visualizer"
        case let .tray(kind): kind.title
        }
    }

    /// Under its name, short enough to be read at a glance in the widest letters.
    public var line: String {
        switch self {
        case .music: "A player with an equalizer"
        case .workspaces: "Your desktops as tiles"
        case .timeline: "Today, hour by hour"
        case .visualizer: "Light that moves to sound"
        case .tray(.weather): "Now, today and the week"
        case .tray(.calls): "Time, mute, what is next"
        case .tray(.reminders): "What is due today"
        case .tray(.mail): "What is unread"
        case .tray(.notes): "One pinned, and the latest"
        case .tray(.photos): "One album, turning"
        case .tray(.system): "CPU, memory, heat"
        case .tray(.windows): "Layouts and a switcher"
        case .tray(.tools): "Screenshot, colour, sounds"
        case .tray(.agents): "Questions, usage, builds"
        }
    }

    /// Always the same one, whatever the widget shows just now.
    public var symbol: String {
        switch self {
        case .music: "music.note"
        case .workspaces: "rectangle.split.3x1"
        case .timeline: "calendar.day.timeline.left"
        case .visualizer: "waveform"
        case .tray(.weather): "cloud.sun"
        case .tray(.calls): "video"
        case .tray(.reminders): "checklist"
        case .tray(.mail): "envelope"
        case .tray(.notes): "note.text"
        case .tray(.photos): "photo"
        case .tray(.system): "cpu"
        case .tray(.windows): "macwindow.on.rectangle"
        case .tray(.tools): "wrench.and.screwdriver"
        case .tray(.agents): "terminal"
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
    /// How wide it is while it is quiet, also if it is open now, where it shows more than fits in a square; nil where there is no
    /// room for that.
    public var wide: CGFloat?
    public var id: WidgetKind { kind }

    public init(_ kind: WidgetKind, live: CGFloat? = nil, wide: CGFloat? = nil) { (self.kind, self.live, self.wide) = (kind, live, wide) }
}

public enum Tray {
    /// All in their order, and the most urgent of those that are live open where it stands. `waiting`: those with something that waits
    /// on the person, which come before a call that goes on by itself.
    public static func tiles(_ kinds: [WidgetKind], live: [WidgetKind: CGFloat], wide: [WidgetKind: CGFloat] = [:], waiting: Set<WidgetKind> = []) -> [TrayTile] {
        func rank(_ kind: WidgetKind) -> (Int, Int) { (waiting.contains(kind) ? 0 : 1, kind.urgency) }
        let open = kinds.filter { live[$0] != nil }.min { rank($0) < rank($1) }
        return kinds.map { TrayTile($0, live: $0 == open ? live[$0] : nil, wide: wide[$0]) }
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
