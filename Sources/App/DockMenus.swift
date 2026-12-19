// The dock's right-click menu (docs/DOCK.md, "The right-click menu"), built from `DockMenu.rows`. What a row does is the
// dock's: it is told the row, and the entry of the app's own menus that the row stands for, if any. Open Recent's rows are
// read when it opens, as `AppMenusMenu` reads its submenus.

import AppKit
import BarModel
import Engine

@MainActor
final class DockMenus: NSObject, NSMenuDelegate {
    private let menu = NSMenu()
    private let choose: (DockMenuRow, AXUIElement?) -> Void
    /// Open Recent's entry, until its rows have been read.
    private var recent: AXUIElement?

    /// `entries`: the entries of the app's own menus that New Window, Open Recent and Empty Trash stand for.
    init(rows: [DockMenuRow?], entries: [DockMenuRow: AXUIElement], choose: @escaping (DockMenuRow, AXUIElement?) -> Void) {
        self.choose = choose
        super.init()
        menu.autoenablesItems = false
        for row in rows {
            guard let row else {
                menu.addItem(.separator())
                continue
            }
            let item = NSMenuItem(title: Self.title(row), action: #selector(chosen(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = Row(row, entries[row])
            if row == .forceQuit {
                // Stands in for Quit while Option is held.
                item.isAlternate = true
                item.keyEquivalentModifierMask = .option
            }
            if row == .openRecent, let element = entries[row] {
                item.action = nil
                let submenu = NSMenu(title: item.title)
                submenu.autoenablesItems = false
                submenu.delegate = self
                // Not empty, so it opens and asks to be filled.
                submenu.addItem(withTitle: "Reading…", action: nil, keyEquivalent: "").isEnabled = false
                item.submenu = submenu
                recent = element
            }
            menu.addItem(item)
        }
    }

    /// Opens with its top-left corner at `point` (AppKit screen coordinates) and returns when it closes.
    func popUp(at point: NSPoint) {
        menu.popUp(positioning: nil, at: point, in: nil)
    }

    var height: CGFloat { menu.size.height }

    func menuNeedsUpdate(_ submenu: NSMenu) {
        guard let element = recent else { return }
        recent = nil
        submenu.removeAllItems()
        let entries = MenuReader.entries(under: element).map { (entry: $0.entry, payload: $0.element) }
        for (entry, element) in MenuEntries.tidy(entries) {
            guard entry.kind == .item else {
                submenu.addItem(.separator())
                continue
            }
            let item = NSMenuItem(title: entry.title, action: #selector(chosen(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = Row(.openRecent, element)
            item.isAlternate = entry.alternate
            submenu.addItem(item)
        }
        if submenu.items.isEmpty { submenu.addItem(withTitle: "Not available", action: nil, keyEquivalent: "").isEnabled = false }
    }

    /// Without this, AppKit would read Open Recent at every key press while the menu is open.
    func menuHasKeyEquivalent(_ menu: NSMenu, for event: NSEvent, target: AutoreleasingUnsafeMutablePointer<AnyObject?>,
                              action: UnsafeMutablePointer<Selector?>) -> Bool {
        false
    }

    @objc private func chosen(_ sender: NSMenuItem) {
        guard let row = sender.representedObject as? Row else { return }
        choose(row.row, row.entry)
    }

    private static func title(_ row: DockMenuRow) -> String {
        switch row {
        case .newWindow: "New Window"
        case .openRecent: "Open Recent"
        case .keep: "Keep in Dock"
        case .remove: "Remove from Dock"
        case .showInFinder: "Show in Finder"
        case .changeIcon: "Change Icon…"
        case .originalIcon: "Use Original Icon"
        case .open: "Open"
        case .hide: "Hide"
        case .quit: "Quit"
        case .forceQuit: "Force Quit"
        case .emptyTrash: "Empty Trash"
        }
    }

    /// What a menu item stands for.
    private final class Row {
        let row: DockMenuRow, entry: AXUIElement?
        init(_ row: DockMenuRow, _ entry: AXUIElement?) {
            self.row = row
            self.entry = entry
        }
    }
}
