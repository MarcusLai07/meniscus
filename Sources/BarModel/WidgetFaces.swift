// What a widget's quiet tile shows, where there is something to choose (docs/WIDGETS.md, "What a tile shows"), and which
// degrees everything is written in. Pure.

import Foundation

public struct WidgetFace: Hashable, Sendable, Identifiable {
    public var id: String, name: String
    public init(_ id: String, _ name: String) { (self.id, self.name) = (id, name) }
}

extension WidgetKind {
    /// The first is the one that shows until the person chooses. None: there is only one.
    public var faces: [WidgetFace] {
        switch self {
        case .system:
            [.init("all", "Four columns"), .init("several", "Several, side by side"), .init("cpu", "CPU"), .init("graphics", "Graphics"), .init("memory", "Memory"),
             .init("disk", "Free disk"), .init("network", "Network"), .init("heat", "Heat")]
        case .weather: [.init("now", "Temperature"), .init("feels", "Feels like"), .init("range", "High and low"), .init("rain", "Chance of rain")]
        case .agents: [.init("hours", "5-hour usage"), .init("week", "Weekly usage"), .init("icon", "Icon only")]
        case .calls: [.init("next", "Next meeting"), .init("icon", "Icon only")]
        case .mail: [.init("unread", "Unread"), .init("icon", "Icon only")]
        case .reminders: [.init("today", "Due today"), .init("overdue", "Overdue"), .init("all", "All open"), .init("icon", "Icon only")]
        case .photos: [.init("photo", "The photo"), .init("icon", "Icon only")]
        case .tools: [.init("all", "All tools")] + ToolKind.allCases.map { .init($0.rawValue, $0.title) }
        case .notes, .windows: []
        }
    }

    /// The chosen one, or the first for one it doesn't have.
    public func face(stored: String?) -> String { (faces.first { $0.id == stored } ?? faces.first)?.id ?? "" }

    /// Said under the choice, where the name doesn't say enough.
    public var faceNote: String? {
        switch self {
        case .weather: "The chance of rain is the highest of the next 12 hours."
        case .agents: "Usage shows once Claude Code, connected below, has told of it. Until then the tile is an icon."
        case .calls: "On the menu bar it is an icon, with the minutes while you are in a call."
        case .photos: "On the menu bar it is always an icon."
        case .tools: "With one tool chosen, a click opens that one."
        case .system, .mail, .reminders, .notes, .windows: nil
        }
    }

    public var showsDegrees: Bool { self == .system || self == .weather }
}

/// Celsius or Fahrenheit, for the whole app.
public enum DegreeUnit: String, CaseIterable, Sendable {
    /// As macOS is set.
    case automatic, celsius, fahrenheit

    public init(stored: String?) { self = stored.flatMap(Self.init) ?? .automatic }

    public var name: String {
        switch self {
        case .automatic: "Automatic"
        case .celsius: "°C"
        case .fahrenheit: "°F"
        }
    }

    /// `system`: whether macOS says Fahrenheit.
    public func isFahrenheit(system: Bool) -> Bool { self == .automatic ? system : self == .fahrenheit }
}

extension ReminderRules {
    /// What the tile counts, for one of the faces; nil for none.
    public static func count(_ open: [ReminderItem], face: String, at now: Date, _ calendar: Calendar) -> Int? {
        switch face {
        case "icon": nil
        case "all": open.count
        case "overdue": open.filter { $0.isOverdue(at: now, calendar) }.count
        default: open.filter { $0.isForToday(at: now, calendar) }.count
        }
    }
}

extension Forecast {
    /// The highest chance of rain or snow in the hours to come, 0 to 100; nil if it isn't said for any.
    public func chance(after now: Date, hours: Int = 12) -> Int? { self.hours(after: now, most: hours).compactMap(\.chance).max() }
}
