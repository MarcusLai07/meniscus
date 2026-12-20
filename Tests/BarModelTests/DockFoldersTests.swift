import BarModel
import CoreGraphics
import Foundation
import Testing

private func entry(_ name: String, _ kind: DockEntry.Kind = .document, size: Int? = nil, day: Double? = nil) -> DockEntry {
    DockEntry(id: "/" + name, name: name, kind: kind, size: size, date: day.map { Date(timeIntervalSince1970: $0 * 86400) })
}

@Suite("What a folder's panel lists")
struct DockFolderTests {
    let all = [entry("Plan 10.txt", size: 30, day: 3), entry("Café.png", .image, size: 900, day: 1), entry("plan 9.txt", size: 10, day: 9), entry("Old", .folder), entry("Tune.m4a", .sound, size: 50, day: 2)]

    private func names(_ sort: DockSort, search: String = "", kind: DockEntry.Kind? = nil) -> [String] {
        DockFolder.shown(all, search: search, kind: kind, sort: sort).map(\.name)
    }

    @Test("By name as Finder has it, by kind with folders first, the largest and the newest first")
    func sorts() {
        #expect(names(.name) == ["Café.png", "Old", "plan 9.txt", "Plan 10.txt", "Tune.m4a"])
        #expect(names(.kind) == ["Old", "plan 9.txt", "Plan 10.txt", "Café.png", "Tune.m4a"])
        #expect(names(.size) == ["Café.png", "Tune.m4a", "Plan 10.txt", "plan 9.txt", "Old"])
        #expect(names(.date) == ["plan 9.txt", "Plan 10.txt", "Tune.m4a", "Café.png", "Old"])
    }

    @Test("Search finds every word, whatever its case and accents; a filter keeps one kind")
    func finds() {
        #expect(names(.name, search: "cafe") == ["Café.png"])
        #expect(names(.name, search: " txt PLAN ") == ["plan 9.txt", "Plan 10.txt"])
        #expect(names(.name, kind: .sound) == ["Tune.m4a"])
        #expect(names(.name, search: "tune", kind: .image) == [])
        #expect(DockFolder.kinds(in: all) == [.folder, .document, .image, .sound])
    }

    @Test("A file moved in never takes a name that is there")
    func free() {
        #expect(DockFolder.free("Plan.txt", taken: []) == "Plan.txt")
        #expect(DockFolder.free("Plan.txt", taken: ["plan.TXT", "Plan 2.txt"]) == "Plan 3.txt")
        #expect(DockFolder.free("Old", taken: ["Old"]) == "Old 2")
        #expect(DockFolder.free(".env", taken: [".env"]) == ".env 2")
    }
}

@Suite("App folders, folders and files in the list")
struct DockItemsTests {
    let home = DockItem(kind: .folder, place: Data([1])), note = DockItem(kind: .file, place: Data([2]))
    private func group(_ apps: String..., name: String = DockList.groupName) -> DockItem {
        DockItem(kind: .appFolder, name: name, holds: apps.map(DockItem.app))
    }

    @Test("One app on another makes a folder of the two, after the apps")
    func groups() {
        let items = [DockItem.app("a"), .app("b"), .app("c"), home]
        #expect(DockList.grouping(["c"], onto: "a", in: items) == [.app("b"), home, group("a", "c")])
        #expect(DockList.grouping(["x"], onto: "a", in: items) == [.app("b"), .app("c"), home, group("a", "x")], "one that only runs")
        #expect(DockList.grouping(["a"], onto: "a", in: items) == items)
    }

    @Test("They keep their own pictures in it, and get them back")
    func pictures() {
        var own = DockItem.app("a")
        own.icon = Data([7])
        let items = DockList.grouping(["a"], onto: "b", in: [own, .app("b")])
        #expect(items == [DockItem(kind: .appFolder, name: DockList.groupName, holds: [.app("b"), own])])
        #expect(DockList.ungrouping(items[0], in: items) == [.app("b"), own])
    }

    @Test("Another app joins a folder once, and leaves it; an empty folder goes")
    func joins() {
        let items = [DockItem.app("a"), group("b")]
        #expect(DockList.adding(["a", "b"], to: group("b"), in: items) == [group("b", "a")])
        #expect(DockList.taking("b", outOf: group("b", "a"), in: [group("b", "a")]) == [.app("b"), group("a")])
        #expect(DockList.taking("b", outOf: group("b"), in: items) == [.app("a"), .app("b")])
        #expect(DockList.taking("a", outOf: group("a", "b"), in: [.app("a"), group("a", "b")]) == [.app("a"), group("b")], "pinned already")
    }

    @Test("Folders and files are pinned where they land among their own, moved and changed")
    func places() {
        let items = [DockItem.app("a"), home, .app("b"), note], new = DockItem(kind: .file, place: Data([3]))
        #expect(DockList.placing([new], at: 1, in: items) == [.app("a"), home, .app("b"), new, note])
        #expect(DockList.placing([new], at: 9, in: items).last == new)
        #expect(DockList.placing([note], at: 0, in: items) == [.app("a"), note, home, .app("b")], "one that is there moves")
        var blue = home
        blue.colour = "3E7BFA"
        #expect(DockList.replacing(home, with: blue, in: items)[1] == blue)
        #expect(DockList.replacing(home, with: nil, in: items) == [.app("a"), .app("b"), note])
    }

    @Test("A list with all of them reads as it was written")
    func stored() {
        let items = [DockItem.app("a"), home, group("a", "b", name: "Work"), note]
        #expect(DockList.read(DockList.data(items)) == items)
    }
}

@Suite("Dragging onto a tile, and folders along the dock")
struct DockHoldTests {
    let display = DisplayInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), barHeight: 32)
    let home = DockItem(kind: .folder, place: Data([1])), note = DockItem(kind: .file, place: Data([2]))
    let work = DockItem(kind: .appFolder, name: "Work", holds: [.app("z")])
    var items: [DockItem] { [.app("a"), .app("b"), .app("c"), home, work, note] }
    /// a, b, c, home, work, note, Trash, with middles at 34, 90, 146, 202, 258, 314 and 370.
    var tiles: [DockTile] { Dock.tiles(items: items, running: []) }
    var layout: DockLayout { Dock.layout(tiles: 7, size: 48, on: display) }

    private func hold(_ from: Int, _ x: CGFloat, _ y: CGFloat = 34, was: Int?) -> DockHold {
        Dock.hold(from, at: CGPoint(x: x, y: y), was: was, tiles: tiles, in: layout)
    }

    @Test("On the middle half of another app it goes into a folder with it; beside that it takes a place")
    func onto() {
        // a held where it was: b is at its own square.
        #expect(hold(0, 70, was: 0) == DockHold(slot: 1, into: nil))
        #expect(hold(0, 80, was: 1) == DockHold(slot: 1, into: 1))
        #expect(hold(0, 100, was: 1) == DockHold(slot: 1, into: 1), "the place stays, or b would slip away from under it")
        #expect(hold(0, 104, was: 1) == DockHold(slot: 2, into: nil))
        // Now b has moved over to where a was, and can be reached there.
        #expect(hold(0, 40, was: 2) == DockHold(slot: 2, into: 1))
    }

    @Test("Onto an app folder too, and not onto the Trash, a file or a Finder folder")
    func intoFolder() {
        #expect(hold(0, 258, was: 4).into == 4)
        #expect(hold(0, 202, was: 3).into == nil)
        #expect(hold(0, 314, was: 5).into == nil)
        #expect(hold(0, 370, was: 6).into == nil)
        #expect(hold(0, 90, -20, was: 1).into == nil, "above the capsule")
        #expect(hold(3, 90, was: 1).into == nil, "a folder goes into nothing")
        #expect(hold(0, 90, -100, was: 1) == DockHold(slot: nil, into: nil))
    }

    @Test("A folder moves among the folders and files, and off the dock is gone")
    func folders() {
        #expect(Dock.dragged(5, to: 3, tiles: tiles, items: items) == [.app("a"), .app("b"), .app("c"), note, home, work])
        #expect(Dock.dragged(3, to: 7, tiles: tiles, items: items) == [.app("a"), .app("b"), .app("c"), work, note, home])
        #expect(Dock.dragged(4, to: 0, tiles: tiles, items: items) == [.app("a"), .app("b"), .app("c"), work, home, note])
        #expect(Dock.dragged(3, to: nil, tiles: tiles, items: items) == [.app("a"), .app("b"), .app("c"), work, note])
        #expect(Dock.dragged(3, to: 4, tiles: tiles, items: items) == items)
    }

    private func drop(apps: Bool, _ x: CGFloat, _ y: CGFloat = 34) -> DockDrop? {
        Dock.drop(apps: apps, on: Dock.tile(at: x, in: layout), at: CGPoint(x: x, y: y), tiles: tiles, in: layout)
    }

    @Test("What files do where they are let go")
    func files() {
        #expect(drop(apps: false, 34) == .open(0, with: "a"))
        #expect(drop(apps: false, 120) == .open(1, with: "b") || drop(apps: false, 120) == .open(2, with: "c"), "all of an app's tile")
        #expect(drop(apps: false, 172) == .place(0), "right of the last app")
        #expect(drop(apps: false, 202) == .move(3))
        #expect(drop(apps: false, 230) == .place(1))
        #expect(drop(apps: false, 258) == nil)
        #expect(drop(apps: false, 314) == nil)
        #expect(drop(apps: false, 342) == .place(3))
        #expect(drop(apps: false, 370) == .trash(6))
    }

    @Test("What apps do: pinned between tiles, into a folder on one")
    func apps() {
        #expect(drop(apps: true, 62) == .pin(1))
        #expect(drop(apps: true, 90) == .group(1))
        #expect(drop(apps: true, 258) == .group(4))
        #expect(drop(apps: true, 202) == .move(3))
        #expect(drop(apps: true, 370) == .trash(6))
        #expect(drop(apps: true, 62, -20) == nil)
    }

    @Test("With no folder yet, files are pinned between the last app and the Trash")
    func first() {
        let tiles = Dock.tiles(items: [.app("a")], running: []), layout = Dock.layout(tiles: 2, size: 48, on: display)
        #expect(Dock.drop(apps: false, on: 0, at: CGPoint(x: 60, y: 34), tiles: tiles, in: layout) == .place(0))
        #expect(Dock.drop(apps: false, on: 1, at: CGPoint(x: 72, y: 34), tiles: tiles, in: layout) == .place(0))
        #expect(Dock.drop(apps: false, on: 1, at: CGPoint(x: 90, y: 34), tiles: tiles, in: layout) == .trash(1))
    }
}
