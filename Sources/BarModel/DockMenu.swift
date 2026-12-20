// The dock's right-click menu (docs/DOCK.md, "The right-click menu"): which rows a tile has, and which of an app's own menu
// entries New Window, Open Recent and Finder's Empty Trash are. Pure: the menus are read and pressed elsewhere.

public enum DockMenuRow: Hashable, Sendable {
    case newWindow, openRecent, keep, remove, showInFinder, changeIcon, originalIcon, open, hide, quit, forceQuit, emptyTrash
    /// For folders and files.
    case openInFinder, rename, colour, ungroup
}

public enum DockMenu {
    /// Top to bottom, nil for a separator. New Window and Open Recent only when the app's menus have them. Force Quit
    /// follows Quit, which it stands in for with Option held.
    public static func rows(for tile: DockTile, hasIcon: Bool, newWindow: Bool, openRecent: Bool) -> [DockMenuRow?] {
        switch tile.what {
        case let .item(item):
            let picture: [DockMenuRow?] = hasIcon ? [.changeIcon, .originalIcon] : [.changeIcon]
            switch item.kind {
            case .folder: return [.open, .openInFinder, nil, .colour] + picture + [nil, .remove]
            case .file, .app: return [.open, .showInFinder, nil] + picture + [nil, .remove]
            case .appFolder: return [.open, nil, .rename, .colour] + picture + [nil, .ungroup, .remove]
            }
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
