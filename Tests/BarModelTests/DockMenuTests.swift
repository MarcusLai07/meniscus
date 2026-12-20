import BarModel
import Foundation
import Testing

@Suite("The right-click menu")
struct DockMenuTests {
    @Test("An app that isn't running")
    func notRunning() {
        let tile = Dock.tiles(items: [.app("a")], running: [])[0]
        #expect(DockMenu.rows(for: tile, hasIcon: false, newWindow: false, openRecent: false)
            == [.remove, .showInFinder, .changeIcon, nil, .open])
    }

    @Test("A running pinned app with a picture of its own, its menus read")
    func runningPinned() {
        let tile = Dock.tiles(items: [.app("a")], running: [RunningApp("a")])[0]
        #expect(DockMenu.rows(for: tile, hasIcon: true, newWindow: true, openRecent: true)
            == [.newWindow, .openRecent, nil, .remove, .showInFinder, .changeIcon, .originalIcon, nil, .hide, .quit, .forceQuit])
    }

    @Test("A running app that isn't pinned, whose menus couldn't be read")
    func runningOnly() {
        let tile = Dock.tiles(items: [], running: [RunningApp("b")])[0]
        #expect(DockMenu.rows(for: tile, hasIcon: false, newWindow: false, openRecent: false)
            == [.keep, .showInFinder, nil, .hide, .quit, .forceQuit])
    }

    @Test("The Trash")
    func trash() {
        #expect(DockMenu.rows(for: Dock.tiles(items: [], running: [])[0], hasIcon: false, newWindow: false, openRecent: false) == [.open, nil, .emptyTrash])
    }

    @Test("A Finder folder, a file and an app folder")
    func folders() {
        let items = [DockItem(kind: .folder, place: Data([1])), DockItem(kind: .file, place: Data([2])), DockItem(kind: .appFolder, name: "Work", holds: [.app("a")])]
        let rows = Dock.tiles(items: items, running: []).prefix(3).map { DockMenu.rows(for: $0, hasIcon: $0.what == .item(items[0]), newWindow: false, openRecent: false) }
        #expect(rows[0] == [.open, .openInFinder, nil, .colour, .changeIcon, .originalIcon, nil, .remove])
        #expect(rows[1] == [.open, .showInFinder, nil, .changeIcon, nil, .remove])
        #expect(rows[2] == [.open, nil, .rename, .colour, .changeIcon, nil, .ungroup, .remove])
    }

    @Test("New Window and Empty Trash are found by their shortcuts, Open Recent by its name")
    func entries() {
        let file = [
            MenuEntry(title: "New Tab", shortcut: MenuShortcut(key: "t", modifiers: .command)),
            MenuEntry(title: "New Finder Window", shortcut: MenuShortcut(key: "n", modifiers: .command)),
            MenuEntry(title: "New Folder", shortcut: MenuShortcut(key: "n", modifiers: [.command, .shift])),
            MenuEntry(kind: .separator, title: ""),
            MenuEntry(title: "Open Recent", hasSubmenu: true),
        ]
        #expect(DockMenu.newWindow(in: file) == 1)
        #expect(DockMenu.openRecent(in: file) == 4)
        let finder = [
            MenuEntry(title: "Settings…", shortcut: MenuShortcut(key: ",", modifiers: .command)),
            MenuEntry(title: "Empty Trash…", enabled: false, shortcut: MenuShortcut(key: "\u{8}", modifiers: [.command, .shift])),
        ]
        #expect(DockMenu.emptyTrash(in: finder) == 1)
        #expect(DockMenu.newWindow(in: finder) == nil)
        #expect(DockMenu.openRecent(in: finder) == nil)
    }
}
