// The app menus as data (docs/ENGINE.md 4.7, research 007): entries and their keyboard
// shortcuts as Accessibility reports them, turned into what a menu of our own shows. Pure.

/// A menu entry's keyboard shortcut.
public struct MenuShortcut: Hashable, Sendable {
    public struct Modifiers: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let command = Modifiers(rawValue: 1 << 0)
        public static let shift = Modifiers(rawValue: 1 << 1)
        public static let option = Modifiers(rawValue: 1 << 2)
        public static let control = Modifiers(rawValue: 1 << 3)
        /// The fn (globe) key.
        public static let function = Modifiers(rawValue: 1 << 4)
    }

    /// The key as a menu item's key equivalent takes it: letters in lower case (shift is in
    /// `modifiers`), special keys as AppKit's control and private-use characters.
    public var key: String
    public var modifiers: Modifiers

    public init(key: String, modifiers: Modifiers) {
        self.key = key
        self.modifiers = modifiers
    }

    /// True for F1, the arrows, Home and the like: AppKit's private-use characters.
    public var isFunctionKey: Bool {
        key.unicodeScalars.first.map { (0xF700...0xF8FF).contains($0.value) } ?? false
    }

    /// From `AXMenuItemCmdChar`, `AXMenuItemCmdGlyph` and `AXMenuItemCmdModifiers`. The
    /// modifier bits are Accessibility's (shift 1, option 2, control 4, no command 8); 16 is
    /// the fn key, which the header doesn't list but 007 saw on fn-E and fn-F.
    public init?(char: String?, glyph: Int?, modifiers bits: Int?) {
        var key: String?
        if let char, !char.isEmpty {
            key = Self.key(for: char)
        } else if let glyph {
            key = Self.glyphs[glyph]
        }
        guard let key else { return nil }
        self.init(key: key, modifiers: Self.modifiers(bits))
    }

    /// An entry's modifier mask, which Accessibility gives even without a key: an alternate
    /// without a shortcut has one (Finder's "Always Open With" is Option).
    public static func modifiers(_ bits: Int?) -> Modifiers {
        let bits = bits ?? 0
        var modifiers: Modifiers = bits & 8 == 0 ? [.command] : []
        if bits & 1 != 0 { modifiers.insert(.shift) }
        if bits & 2 != 0 { modifiers.insert(.option) }
        if bits & 4 != 0 { modifiers.insert(.control) }
        if bits & 16 != 0 { modifiers.insert(.function) }
        return modifiers
    }

    /// Accessibility gives letters in upper case whether or not shift is part of the shortcut,
    /// and some special keys as their symbols (007: Force Quit's "⎋").
    static func key(for char: String) -> String? {
        if let named = symbols[char] { return named }
        guard char.count == 1, let scalar = char.unicodeScalars.first else { return nil }
        // A picture, like Start Dictation's microphone, isn't a key a menu item can show.
        if scalar.properties.isEmojiPresentation { return nil }
        return char.lowercased()
    }

    static let symbols: [String: String] = [
        "⎋": "\u{1B}", "⌫": "\u{8}", "⌦": "\u{F728}", "↩": "\r", "⏎": "\r", "⌤": "\u{3}",
        "⇥": "\t", "⇤": "\u{19}", "␣": " ",
        "←": "\u{F702}", "→": "\u{F703}", "↑": "\u{F700}", "↓": "\u{F701}",
        "⇞": "\u{F72C}", "⇟": "\u{F72D}", "↖": "\u{F729}", "↘": "\u{F72B}",
    ]

    /// Carbon's menu glyph codes (HIToolbox `Menus.h`) for keys without a character.
    static let glyphs: [Int: String] = {
        var table: [Int: String] = [
            0x02: "\t", 0x04: "\u{3}", 0x09: " ", 0x0A: "\u{F728}", 0x0B: "\r", 0x17: "\u{8}", 0x1B: "\u{1B}",
            0x62: "\u{F72C}", 0x64: "\u{F702}", 0x65: "\u{F703}", 0x68: "\u{F700}", 0x6A: "\u{F701}", 0x6B: "\u{F72D}",
        ]
        func function(_ number: Int) -> String { String(Character(Unicode.Scalar(0xF703 + number)!)) }
        for n in 0..<12 { table[0x6F + n] = function(1 + n) } // F1–F12
        for n in 0..<3 { table[0x87 + n] = function(13 + n) } // F13–F15
        for n in 0..<4 { table[0x8F + n] = function(16 + n) } // F16–F19
        return table
    }()
}

/// One entry of an app's menu, as read.
public struct MenuEntry: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case item, separator
        /// Something a menu of ours can't show, like the Help menu's search field.
        case other
    }

    public var kind: Kind
    public var title: String
    public var enabled: Bool
    public var checked: Bool
    public var shortcut: MenuShortcut?
    /// The entry's modifier mask: the shortcut's when it has one.
    public var modifiers: MenuShortcut.Modifiers
    public var hasSubmenu: Bool
    /// Shown in place of the entry above it while a modifier is held, as AppKit draws it.
    public var alternate: Bool

    public init(kind: Kind = .item, title: String, enabled: Bool = true, checked: Bool = false,
                shortcut: MenuShortcut? = nil, modifiers: MenuShortcut.Modifiers? = nil,
                hasSubmenu: Bool = false, alternate: Bool = false) {
        self.kind = kind
        self.title = title
        self.enabled = enabled
        self.checked = checked
        self.shortcut = shortcut
        self.modifiers = shortcut?.modifiers ?? modifiers ?? []
        self.hasSubmenu = hasSubmenu
        self.alternate = alternate
    }

    public static let separator = MenuEntry(kind: .separator, title: "")
}

public enum MenuEntries {
    /// What a menu of ours shows: no entries it can't draw, no separators at either end or
    /// twice in a row, and alternates marked. Accessibility lists alternates as entries of
    /// their own and doesn't say which they are; AppKit needs them right after the entry they
    /// replace, with the same key and another modifier mask. Of the entries that could be
    /// one, only two kinds are taken as alternates, so that a real entry is never hidden:
    /// those that add Option (Finder's "Close All", ⌥⌘W after "Close Window", ⌘W), and
    /// those with the same title (Finder's three "Eject"s). Finder's "New Folder with
    /// Selection" (⌃⌘N) stays an entry of its own.
    public static func tidy<Payload>(_ entries: [(entry: MenuEntry, payload: Payload)])
        -> [(entry: MenuEntry, payload: Payload)]
    {
        var out: [(entry: MenuEntry, payload: Payload)] = []
        var base: MenuEntry?
        for (original, payload) in entries {
            var entry = original
            switch entry.kind {
            case .other:
                continue
            case .separator:
                base = nil
                if let last = out.last, last.entry.kind != .separator { out.append((entry, payload)) }
                continue
            case .item:
                entry.alternate = base.map { isAlternate(entry, of: $0) } ?? false
                if !entry.alternate { base = entry }
                out.append((entry, payload))
            }
        }
        while out.last?.entry.kind == .separator { out.removeLast() }
        return out
    }

    static func isAlternate(_ entry: MenuEntry, of base: MenuEntry) -> Bool {
        guard entry.shortcut?.key == base.shortcut?.key, entry.modifiers != base.modifiers else { return false }
        if entry.title == base.title { return true }
        let added = entry.modifiers.subtracting(base.modifiers)
        return entry.modifiers.isSuperset(of: base.modifiers) && added.contains(.option)
            && added.isSubset(of: [.option, .shift])
    }
}
