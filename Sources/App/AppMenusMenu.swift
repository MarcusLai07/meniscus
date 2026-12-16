// The menu behind the "⋯" button (docs/ENGINE.md 4.7, research 007 G): one submenu per title
// of the app's menu bar, each read when it opens, with the real shortcuts shown. Choosing an
// entry presses the real one. The last entry opens the real Help menu, for its search.
//
// While this menu is open, AppKit's menu tracking holds the main thread: work queued there
// waits until it closes, and nothing may wait on it meanwhile. Entries are read here, during
// tracking, with a time limit (MenuReader).

import AppKit
import BarModel
import Engine

final class AppMenusMenu: NSObject, NSMenuDelegate {
    var onSearch: () -> Void = {}

    private let bar: MenuBarRead
    private let actuator: Actuator
    private let menu = NSMenu()
    /// The element each submenu is read from, until it has been.
    private var unread: [ObjectIdentifier: AXUIElement] = [:]

    /// - Parameter drawn: how many of the app's titles are on the bar already.
    init(bar: MenuBarRead, after drawn: Int, actuator: Actuator) {
        self.bar = bar
        self.actuator = actuator
        super.init()
        menu.autoenablesItems = false
        for title in bar.titles.dropFirst(1 + drawn) where !title.title.isEmpty {
            let item = NSMenuItem(title: title.title, action: nil, keyEquivalent: "")
            item.submenu = submenu(title.title, under: title.element)
            menu.addItem(item)
        }
        if bar.help != nil {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            let search = NSMenuItem(title: "Search Menus…", action: #selector(search(_:)), keyEquivalent: "/")
            search.keyEquivalentModifierMask = [.command, .shift]
            search.target = self
            menu.addItem(search)
        }
    }

    /// Shows the menu with its top-left corner at `point` (AppKit screen coordinates) and
    /// returns when it closes.
    func popUp(at point: NSPoint) {
        menu.popUp(positioning: nil, at: point, in: nil)
    }

    private func submenu(_ title: String, under element: AXUIElement) -> NSMenu {
        let submenu = NSMenu(title: title)
        submenu.autoenablesItems = false
        submenu.delegate = self
        // Not empty, so it opens and asks its delegate to fill it.
        submenu.addItem(disabled("Reading…"))
        unread[ObjectIdentifier(submenu)] = element
        return submenu
    }

    func menuNeedsUpdate(_ submenu: NSMenu) {
        guard let element = unread.removeValue(forKey: ObjectIdentifier(submenu)) else { return }
        submenu.removeAllItems()
        let entries = MenuReader.entries(under: element).map { (entry: $0.entry, payload: $0.element) }
        for (entry, element) in MenuEntries.tidy(entries) {
            guard entry.kind == .item else {
                submenu.addItem(.separator())
                continue
            }
            let item = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
            // Not `entry.enabled`: apps check their entries only when a menu opens, so a closed
            // menu reports what was true then (Finder, not in front, had 35 of 39 File entries
            // "disabled"). Better that an entry does nothing than that ours refuses a live one.
            item.isEnabled = true
            item.state = entry.checked ? .on : .off
            // The mask matters even without a key: it tells an alternate from the entry it
            // replaces (MenuEntries.tidy).
            // AppKit keeps the fn key for the system's own menu items, and would show "E" for fn-E.
            let usable = entry.shortcut.map { !$0.modifiers.contains(.function) || $0.isFunctionKey } ?? false
            item.keyEquivalent = usable ? entry.shortcut?.key ?? "" : ""
            item.keyEquivalentModifierMask = Self.flags(entry.modifiers)
            item.isAlternate = entry.alternate
            if entry.hasSubmenu {
                item.submenu = self.submenu(entry.title, under: element)
            } else {
                item.action = #selector(choose(_:))
                item.target = self
                item.representedObject = element
            }
            submenu.addItem(item)
        }
        if submenu.items.isEmpty { submenu.addItem(disabled("Not available")) }
    }

    /// Without this, AppKit would read every submenu to look for a key equivalent on each key
    /// press while the menu is open. Shortcuts reach the app itself once the menu is closed.
    func menuHasKeyEquivalent(_ menu: NSMenu, for event: NSEvent, target: AutoreleasingUnsafeMutablePointer<AnyObject?>,
                              action: UnsafeMutablePointer<Selector?>) -> Bool {
        false
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let object = sender.representedObject, CFGetTypeID(object as CFTypeRef) == AXUIElementGetTypeID() else { return }
        actuator.press(object as! AXUIElement, label: sender.title)
    }

    @objc private func search(_ sender: NSMenuItem) {
        onSearch()
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private static func flags(_ modifiers: MenuShortcut.Modifiers) -> NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers.contains(.command) { flags.insert(.command) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.control) { flags.insert(.control) }
        return flags
    }
}
