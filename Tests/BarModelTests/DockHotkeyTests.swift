import BarModel
import Foundation
import Testing

@Suite("The dock's hotkey")
struct DockHotkeyTests {
    @Test("It starts as ⌃⌥⌘D and is shown in macOS's order")
    func labels() {
        #expect(DockHotkey.start.label == "⌃⌥⌘D")
        let own = DockHotkey(key: 49, name: "Space", modifiers: MenuShortcut.Modifiers([.command, .shift]).rawValue)
        #expect(own.label == "⇧⌘Space")
    }

    @Test("It is read back, or is the start when it can't be")
    func reading() throws {
        let own = DockHotkey(key: 38, name: "J", modifiers: MenuShortcut.Modifiers([.control, .option]).rawValue)
        #expect(DockHotkey.read(try JSONEncoder().encode(own)) == own)
        #expect(DockHotkey.read(nil) == .start)
        #expect(DockHotkey.read(Data("x".utf8)) == .start)
        let shiftOnly = DockHotkey(key: 2, name: "D", modifiers: MenuShortcut.Modifiers.shift.rawValue)
        #expect(!shiftOnly.usable)
        #expect(DockHotkey.read(try JSONEncoder().encode(shiftOnly)) == .start)
    }

    @Test("It needs two of ⌃ ⌥ ⌘: one alone is a key apps and typing use, like ⌘W, ⌃C or ⌥E")
    func notTheAppsOwn() {
        let mods = { (m: MenuShortcut.Modifiers) in m.rawValue }
        #expect(!DockHotkey(key: 13, name: "W", modifiers: mods(.command)).usable)
        #expect(!DockHotkey(key: 8, name: "C", modifiers: mods(.control)).usable)
        #expect(!DockHotkey(key: 14, name: "E", modifiers: mods(.option)).usable)
        #expect(!DockHotkey(key: 49, name: "Space", modifiers: mods([.command, .shift])).usable)
        #expect(!DockHotkey(key: 49, name: "Space", modifiers: mods([.control, .shift])).usable)
        #expect(DockHotkey(key: 38, name: "J", modifiers: mods([.control, .option])).usable)
        #expect(DockHotkey(key: 38, name: "J", modifiers: mods([.option, .command])).usable)
        #expect(DockHotkey(key: 49, name: "Space", modifiers: mods([.control, .option, .shift])).usable)
    }

    @Test("Not macOS's own ⌥⌘D, which turns the macOS Dock's hiding on and off")
    func notMacOSDockHiding() {
        #expect(!DockHotkey(key: 2, name: "D", modifiers: MenuShortcut.Modifiers([.option, .command]).rawValue).usable)
        #expect(DockHotkey(key: 2, name: "D", modifiers: MenuShortcut.Modifiers([.control, .option]).rawValue).usable)
    }

    @Test("A key code macOS has, 0 to 127: anything else read back is the start")
    func keyCodes() throws {
        let mods = MenuShortcut.Modifiers([.control, .option]).rawValue
        #expect(!DockHotkey(key: -1, name: "?", modifiers: mods).usable)
        #expect(!DockHotkey(key: 128, name: "?", modifiers: mods).usable)
        #expect(DockHotkey(key: 127, name: "Key 127", modifiers: mods).usable)
        #expect(DockHotkey.read(try JSONEncoder().encode(DockHotkey(key: -1, name: "?", modifiers: mods))) == .start)
    }

    @Test("Recording: Escape gives up, a usable key is taken, a ⌘ key goes on to the window, any other is refused")
    func recording() {
        let key = { (code: Int, m: MenuShortcut.Modifiers) in DockHotkey(key: code, name: "", modifiers: m.rawValue) }
        #expect(DockHotkey.recording(key(53, [])) == .cancel)
        #expect(DockHotkey.recording(key(53, [.control, .option])) == .cancel)
        #expect(DockHotkey.recording(key(38, [.control, .option])) == .take)
        #expect(DockHotkey.recording(key(13, .command)) == .passOn)
        #expect(DockHotkey.recording(key(49, [.command, .shift])) == .passOn)
        #expect(DockHotkey.recording(key(2, [.option, .command])) == .passOn)
        #expect(DockHotkey.recording(key(8, .control)) == .refuse)
        #expect(DockHotkey.recording(key(0, [])) == .refuse)
    }
}
