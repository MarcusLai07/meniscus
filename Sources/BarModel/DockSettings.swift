// The macOS Dock's hide settings, saved before the dock of ours hides it and put back exactly (docs/DOCK.md,
// "Where it sits"). They are `autohide` and `autohide-delay` in `com.apple.dock`, and count only after the Dock
// restarts (research/022 A). Pure: what to write is decided here, and written elsewhere.

/// The macOS Dock's own hide settings. Nil: never set. Stored under `dockSystem` while the dock is on.
public struct DockSystem: Codable, Hashable, Sendable {
    public var autohide: Bool?
    public var delay: Double?
    /// Seconds since 1970.
    public var saved: Double

    public init(autohide: Bool?, delay: Double?, saved: Double) {
        self.autohide = autohide
        self.delay = delay
        self.saved = saved
    }

    /// Hidden so that the edge doesn't call it up: auto-hide with a delay of a minute or more.
    public var away: Bool { autohide == true && (delay ?? 0) >= 60 }
}

public enum DockWrite: Hashable, Sendable { case bool(String, Bool), number(String, Double), remove(String) }

public enum DockTaking: Hashable, Sendable {
    /// Store `keep`, write, restart the Dock.
    case take(keep: DockSystem, write: [DockWrite])
    /// It is ours already, from before a crash. Store nothing, write nothing.
    case carryOn
    /// Hidden already, by another dock app or one that has quit and left it so. Write nothing, keep nothing, put nothing
    /// back: nothing fights the other app, and it stays as it was found.
    case asItIs
}

public enum DockSettings {
    public static let delay: Double = 1000

    private static let autohide = "autohide", autohideDelay = "autohide-delay"

    /// A switch written as text, as `defaults write` leaves it without `-bool`: what macOS's own reading makes of it, nil when
    /// it is no switch.
    public static func flag(_ text: String) -> Bool? {
        switch text.lowercased() {
        case "1", "yes", "true": true
        case "0", "no", "false": false
        default: nil
        }
    }

    /// A Dock that is away was hidden by us before a crash if something was kept, and otherwise by another dock app,
    /// running or not (plan, Question 9). A Dock that can be used is never kept over what was kept before: that is how it
    /// was before the first change.
    public static func turningOn(found: DockSystem, kept: DockSystem?) -> DockTaking {
        if found.away { return kept == nil ? .asItIs : .carryOn }
        return .take(keep: kept ?? found, write: [.bool(autohide, true), .number(autohideDelay, delay)])
    }

    /// Exactly as it was: a value that was never set is removed. The Dock is restarted after.
    public static func puttingBack(_ kept: DockSystem) -> [DockWrite] {
        [
            kept.autohide.map { .bool(autohide, $0) } ?? .remove(autohide),
            kept.delay.map { .number(autohideDelay, $0) } ?? .remove(autohideDelay),
        ]
    }
}
