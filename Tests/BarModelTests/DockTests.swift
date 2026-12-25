import BarModel
import Foundation
import Testing

@Suite("Which tiles the dock has, in what order")
struct DockTilesTests {
    @Test("Pinned apps, then running ones, then folders, then the Trash")
    func ordersPinnedThenRunningThenFoldersThenTrash() {
        let folder = DockItem(kind: .folder, place: Data([1]))
        let tiles = Dock.tiles(
            items: [.app("a.one"), folder, .app("a.two")],
            running: [RunningApp("a.three", front: true), RunningApp("a.one"), RunningApp("a.four", opening: true)]
        )
        #expect(tiles.map(\.what) == [.app("a.one"), .app("a.two"), .app("a.three"), .app("a.four"), .item(folder), .trash])
        #expect(tiles.map(\.pinned) == [true, true, false, false, true, false])
        #expect(tiles.map(\.running) == [true, false, true, true, false, false])
        #expect(tiles.map(\.front) == [false, false, true, false, false, false])
        #expect(tiles[3].opening)
    }

    @Test("An app that runs twice has one tile")
    func oneTileForAnAppThatRunsTwice() {
        let tiles = Dock.tiles(items: [], running: [RunningApp("a.one"), RunningApp("a.one", front: true)])
        #expect(tiles.map(\.what) == [.app("a.one"), .trash])
        #expect(tiles[0].front)
    }

    @Test("An app that has only just come gets a tile once it stays or is in front: one that is gone in a moment moves nothing")
    func aPassingAppMovesNothing() {
        func tiles(_ running: RunningApp...) -> [DockTile.What] { Dock.tiles(items: [.app("a.one")], running: running).map(\.what) }
        #expect(tiles(RunningApp("a.two", isNew: true)) == [.app("a.one"), .trash])
        #expect(tiles(RunningApp("a.two")) == [.app("a.one"), .app("a.two"), .trash])
        #expect(tiles(RunningApp("a.two", front: true, isNew: true)) == [.app("a.one"), .app("a.two"), .trash])
        #expect(tiles(RunningApp("a.two", isNew: true), RunningApp("a.two")) == [.app("a.one"), .app("a.two"), .trash], "a second copy")
        // A pinned one has its tile already, and bobs at once.
        let pinned = Dock.tiles(items: [.app("a.one")], running: [RunningApp("a.one", opening: true, isNew: true)])
        #expect(pinned[0].running && pinned[0].opening)
    }

    @Test("Every tile has its own ID")
    func everyTileHasItsOwnID() {
        let tiles = Dock.tiles(
            items: [.app("a.one"), DockItem(kind: .folder, place: Data([1])), DockItem(kind: .folder, place: Data([2]))],
            running: []
        )
        #expect(Set(tiles.map(\.id)).count == 4)
    }
}

@Suite("An app opening")
struct DockOpeningTests {
    let launched = Date(timeIntervalSince1970: 1_000)

    @Test("It bobs until it has finished launching, for 10 s at most: some apps never say they have")
    func opening() {
        #expect(Dock.opening(finished: false, launched: launched, now: launched.addingTimeInterval(9.9)))
        #expect(!Dock.opening(finished: false, launched: launched, now: launched.addingTimeInterval(10)))
        #expect(!Dock.opening(finished: true, launched: launched, now: launched.addingTimeInterval(1)))
        #expect(!Dock.opening(finished: false, launched: nil, now: launched))
    }

    @Test("When to look again: when the first app still opening reaches 10 s, and never when none is")
    func lookAgain() {
        let now = launched.addingTimeInterval(4)
        let other = launched.addingTimeInterval(2)
        #expect(Dock.openingEnds(launched: [launched, other], now: now) == 6)
        #expect(Dock.openingEnds(launched: [], now: now) == nil)
        #expect(Dock.openingEnds(launched: [launched.addingTimeInterval(-20)], now: now) == nil)
    }
}

@Suite("How big the dock is, and when it scrolls")
struct DockLayoutTests {
    let builtIn = DisplayInfo(id: 1, frame: CGRect(x: 1920, y: 60, width: 1470, height: 956), barHeight: 32)
    let external = DisplayInfo(id: 2, frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), barHeight: 30)

    @Test("It sits centred, lifted off the bottom edge")
    func sitsCentredAndLifted() {
        let layout = Dock.layout(tiles: 12, size: 48, on: external)
        #expect(layout.capsule == CGRect(x: 618, y: 1002, width: 684, height: 68))
        #expect(layout.tiles[0] == CGRect(x: 10, y: 10, width: 48, height: 48))
        #expect(layout.tiles[1].minX == 66)
        #expect(layout.overflow == 0)
        #expect(Dock.layout(tiles: 12, size: 48, on: builtIn).capsule.origin == CGPoint(x: 2313, y: 938))
    }

    @Test("The size scales it as one piece, and the lift stays")
    func scalesAsOnePiece() {
        let layout = Dock.layout(tiles: 12, size: 36, on: external)
        #expect(layout.capsule.height == 51)
        #expect(layout.capsule.maxY == 1070)
    }

    @Test("Too many tiles shrink before they scroll")
    func shrinksBeforeItScrolls() {
        let layout = Dock.layout(tiles: 40, size: 48, on: builtIn)
        #expect(layout.icon == 30)
        #expect(layout.capsule.width <= 1446)
        #expect(layout.overflow == 0)
    }

    @Test("At the smallest size they scroll, in the widest capsule allowed")
    func scrollsAtTheSmallestSize() {
        let layout = Dock.layout(tiles: 60, size: 48, on: builtIn)
        #expect(layout.icon == 28)
        #expect(layout.capsule.width == 1446)
        #expect(layout.capsule.minX == 1932)
        #expect(abs(layout.overflow - 521) < 0.001)
    }

    @Test("The size setting keeps to the sizes allowed")
    func keepsToTheSizesAllowed() {
        #expect(Dock.layout(tiles: 3, size: 200, on: external).icon == 64)
        #expect(Dock.layout(tiles: 3, size: 0, on: external).icon == 36)
    }

    @Test("The stored size, kept within the sizes")
    func storedSize() {
        #expect(Dock.size(stored: nil) == 48)
        #expect(Dock.size(stored: 40) == 40)
        #expect(Dock.size(stored: 10) == 36)
        #expect(Dock.size(stored: 100) == 64)
        #expect(Dock.size(stored: .nan) == 48)
    }

    @Test("The Timeline and the card end above a dock that is up")
    func clear() {
        // The capsule's top is at 938.
        let layout = Dock.layout(tiles: 3, size: 48, on: builtIn)
        let usable = CGRect(x: 1920, y: 92, width: 1470, height: 924)
        #expect(Dock.clear(usable, of: layout) == CGRect(x: 1920, y: 92, width: 1470, height: 838))
        #expect(Dock.clear(usable, of: nil) == usable)
        let short = CGRect(x: 1920, y: 92, width: 1470, height: 500)
        #expect(Dock.clear(short, of: layout) == short)
    }
}

@Suite("Clicks and the pointer")
struct DockClickTests {
    let builtIn = DisplayInfo(id: 1, frame: CGRect(x: 1920, y: 60, width: 1470, height: 956), barHeight: 32)

    @Test("A click opens or brings forward, hides the app in front and opens the Trash, a folder's panel or a file")
    func clicks() {
        let folder = DockItem(kind: .folder, place: Data([1])), file = DockItem(kind: .file, place: Data([2])), group = DockItem(kind: .appFolder, name: "Work", holds: [.app("z")])
        let tiles = Dock.tiles(items: [.app("a"), .app("b"), folder, file, group], running: [RunningApp("b", front: true), RunningApp("c")])
        #expect(tiles.map(Dock.click) == [.open("a"), .hide("b"), .open("c"), .openFolder(folder), .openFile(file), .openFolder(group), .openTrash])
    }

    @Test("A click that opens or brings forward closes a bar panel; hiding the app in front and a folder don't (Question 16)")
    func closesPanels() {
        #expect(DockAction.open("a").bringsForward)
        #expect(DockAction.openTrash.bringsForward)
        #expect(!DockAction.hide("a").bringsForward)
        #expect(DockAction.openFile(DockItem(kind: .file)).bringsForward)
        #expect(!DockAction.openFolder(DockItem(kind: .folder)).bringsForward)
    }

    @Test("The tile under the pointer: gaps are shared, the ends belong to none")
    func tileUnderThePointer() {
        // Squares at 10, 66 and 122, 48 wide, 8 apart.
        let layout = Dock.layout(tiles: 3, size: 48, on: builtIn)
        let xs: [CGFloat] = [5, 6, 61.9, 62, 173.9, 174]
        #expect(xs.map { Dock.tile(at: $0, in: layout) } == [nil, 0, 0, 1, 2, nil])
    }

    @Test("Scrolled, a tile is found where it is drawn")
    func scrolled() {
        // 60 tiles at 28: 32⅔ apart from 5⅚, running 521 past the capsule.
        let layout = Dock.layout(tiles: 60, size: 48, on: builtIn)
        #expect(Dock.tile(at: 1430, in: layout) == 43)
        #expect(Dock.tile(at: 1430, in: layout, scroll: layout.overflow) == 59)
    }
}

@Suite("Dragging a tile")
struct DockDragTests {
    let builtIn = DisplayInfo(id: 1, frame: CGRect(x: 1920, y: 60, width: 1470, height: 956), barHeight: 32)
    let items = ["a", "b", "c"].map(DockItem.app)
    /// a, b, c, x, then the Trash.
    var tiles: [DockTile] { Dock.tiles(items: items, running: [RunningApp("x")]) }

    @Test("Where a tile let go lands, and off the dock")
    func slots() {
        // Middles at 34, 90 and 146; the icon is 48.
        let layout = Dock.layout(tiles: 3, size: 48, on: builtIn)
        let xs: [CGFloat] = [20, 50, 100, 170, 500]
        #expect(xs.map { Dock.slot(at: CGPoint(x: $0, y: 30), in: layout) } == [0, 1, 2, 3, 3])
        #expect(Dock.slot(at: CGPoint(x: 100, y: -47), in: layout) == 2)
        #expect(Dock.slot(at: CGPoint(x: 100, y: -49), in: layout) == nil)
    }

    @Test("A pinned app moves among the pinned, and off the dock is unpinned")
    func pinned() {
        #expect(Dock.dragged(0, to: 2, tiles: tiles, items: items) == ["b", "a", "c"].map(DockItem.app))
        #expect(Dock.dragged(0, to: 4, tiles: tiles, items: items) == ["b", "c", "a"].map(DockItem.app))
        #expect(Dock.dragged(1, to: nil, tiles: tiles, items: items) == ["a", "c"].map(DockItem.app))
    }

    @Test("An app that only runs is pinned where it lands among the pinned")
    func running() {
        #expect(Dock.dragged(3, to: 1, tiles: tiles, items: items) == ["a", "x", "b", "c"].map(DockItem.app))
        #expect(Dock.dragged(3, to: nil, tiles: tiles, items: items) == items)
    }

    @Test("A pinned app moves left, and a running one let go among the running stays unpinned")
    func leftAndRunning() {
        #expect(Dock.dragged(2, to: 0, tiles: tiles, items: items) == ["c", "a", "b"].map(DockItem.app))
        let two = Dock.tiles(items: items, running: [RunningApp("x"), RunningApp("y")])
        #expect(Dock.dragged(3, to: 5, tiles: two, items: items) == items)
    }

    @Test("Where a tile lands on a dock moved along")
    func slotScrolled() {
        let layout = Dock.layout(tiles: 3, size: 48, on: builtIn)
        #expect(Dock.slot(at: CGPoint(x: 20, y: 30), in: layout, scroll: 56) == 1)
    }

    @Test("Between tiles is the gaps and the outer quarters of each icon; the middle half is on it")
    func between() {
        // Icons from 10 to 58, 66 to 114 and 122 to 170.
        let layout = Dock.layout(tiles: 3, size: 48, on: builtIn)
        let xs: [CGFloat] = [34, 45, 47, 62, 90, 77, 79]
        #expect(xs.map { Dock.between($0, in: layout) } == [false, false, true, true, false, true, false])
        #expect(Dock.between(20, in: layout, scroll: 70) == false)
    }

    @Test("Apps dropped from elsewhere are pinned where they land; one already pinned moves as it is")
    func droppingApps() {
        let s = DockItem(kind: .app, app: "s", icon: Data([1]))
        let items: [DockItem] = [.app("a"), s, .app("b"), .app("c")]
        // a, s, b, c, x, then the Trash.
        let tiles = Dock.tiles(items: items, running: [RunningApp("x")])
        #expect(Dock.dropping(["s"], at: 3, tiles: tiles, items: items) == [.app("a"), .app("b"), s, .app("c")])
        #expect(Dock.dropping(["n"], at: 1, tiles: tiles, items: items) == [.app("a"), .app("n"), s, .app("b"), .app("c")])
        #expect(Dock.dropping(["c", "n", "c"], at: 1, tiles: tiles, items: items) == [.app("a"), .app("c"), .app("n"), s, .app("b")])
        #expect(Dock.dropping(["x"], at: 6, tiles: tiles, items: items) == items + [.app("x")])
    }

    @Test("A drop where the tile was, and the Trash, change nothing")
    func nothing() {
        #expect(Dock.dragged(0, to: 0, tiles: tiles, items: items) == items)
        #expect(Dock.dragged(0, to: 1, tiles: tiles, items: items) == items)
        #expect(Dock.dragged(3, to: 4, tiles: tiles, items: items) == items)
        #expect(Dock.dragged(4, to: 0, tiles: tiles, items: items) == items)
    }
}
