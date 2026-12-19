// The dock's right-click menu (docs/DOCK.md, "The right-click menu"): which rows a tile has, and which of an app's own menu
// entries New Window, Open Recent and Finder's Empty Trash are. Pure: the menus are read and pressed elsewhere.

public enum DockMenuRow: Hashable, Sendable {
    case newWindow, openRecent, keep, remove, showInFinder, changeIcon, originalIcon, open, hide, quit, forceQuit, emptyTrash
}

public enum DockMenu {
    /// Top to bottom, nil for a separator. New Window and Open Recent only when the app's menus have them. Force Quit
    /// follows Quit, which it stands in for with Option held.
    public static func rows(for tile: DockTile, hasIcon: Bool, newWindow: Bool, openRecent: Bool) -> [DockMenuRow?] {
        switch tile.what {
        // Folders come with the third release.
        case .item: return []
        case .trash: return [.open, nil, .emptyTrash]
        case .app:
            var rows: [DockMenuRow?] = []
            if tile.running {
                if newWindow { rows.append(.newWindow) }
                if openRecent { rows.append(.openRecent) }
                if !rows.isEmpty { rows.append(nil) }
            }
            rows += tile.pinned ? [.remove, .showInFinder, .changeIcon] : [.keep, .showInFinder]
            if tile.pinned, hasIcon { rows.append(.originalIcon) }
            rows.append(nil)
            rows += tile.running ? [.hide, .quit, .forceQuit] : [.open]
            return rows
        }
    }

    /// The entry for ⌘N, whatever the app calls it.
    public static func newWindow(in entries: [MenuEntry]) -> Int? {
        entries.firstIndex { $0.kind == .item && $0.shortcut == MenuShortcut(key: "n", modifiers: .command) }
    }

    /// The entry with a submenu that AppKit calls Open Recent, in English.
    public static func openRecent(in entries: [MenuEntry]) -> Int? {
        entries.firstIndex { $0.hasSubmenu && $0.title == "Open Recent" }
    }

    /// The entry for ⇧⌘⌫, in Finder's own menu.
    public static func emptyTrash(in entries: [MenuEntry]) -> Int? {
        entries.firstIndex { $0.kind == .item && $0.shortcut == MenuShortcut(key: "\u{8}", modifiers: [.command, .shift]) }
    }
}
