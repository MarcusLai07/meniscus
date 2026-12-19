// The key that puts the dock away and brings it back (docs/DOCK.md, "Hiding"), as `dockHotkey`. Pure.

import Foundation

public struct DockHotkey: Codable, Hashable, Sendable {
    /// The key's code (`kVK_…`).
    public var key: Int
    /// What the key said when it was recorded.
    public var name: String
    /// `MenuShortcut.Modifiers`' raw value.
    public var modifiers: Int

    public init(key: Int, name: String, modifiers: Int) {
        self.key = key
        self.name = name
        self.modifiers = modifiers
    }

    /// ⌃⌥⌘D, as docs/DOCK.md has it.
    public static let start = DockHotkey(key: 2, name: "D", modifiers: MenuShortcut.Modifiers([.control, .option, .command]).rawValue)

    /// ⌃ ⌥ ⇧ ⌘ in that order, then the name.
    public var label: String {
        let held = MenuShortcut.Modifiers(rawValue: modifiers)
        let signs: [(MenuShortcut.Modifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return signs.filter { held.contains($0.0) }.map(\.1).joined() + name
    }

    /// It needs two of ⌃ ⌥ ⌘, ⇧ as well if wanted: a hotkey takes its key from every app, and one alone is a key they or typing
    /// use, like ⌘W, ⌃C or ⌥E. Not macOS's ⌥⌘D, which turns the macOS Dock's hiding on and off; and a key code macOS has.
    public var usable: Bool {
        let held = MenuShortcut.Modifiers(rawValue: modifiers)
        let strong = [MenuShortcut.Modifiers.control, .option, .command].filter { held.contains($0) }.count
        let macOSDockHiding = key == 2 && held == [.option, .command]
        return strong >= 2 && !macOSDockHiding && (0 ... 127).contains(key)
    }

    /// What Settings does with a key pressed while it waits for the dock's.
    public enum Recording: Equatable, Sendable {
        /// Escape: it stops waiting.
        case cancel
        case take
        /// To the window, as if nothing waited: a ⌘ key, so that ⌘W still closes it.
        case passOn
        /// With a beep, so that Space doesn't press the button again.
        case refuse
    }

    public static func recording(_ pressed: DockHotkey) -> Recording {
        if pressed.key == 53 { return .cancel }
        if pressed.usable { return .take }
        return MenuShortcut.Modifiers(rawValue: pressed.modifiers).contains(.command) ? .passOn : .refuse
    }

    /// As stored under `dockHotkey`: `start` when absent, unreadable or not usable.
    public static func read(_ data: Data?) -> DockHotkey {
        guard let data, let hotkey = try? JSONDecoder().decode(DockHotkey.self, from: data), hotkey.usable else { return .start }
        return hotkey
    }
}
