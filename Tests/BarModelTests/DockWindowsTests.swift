import BarModel
import CoreGraphics
import Testing

private func window(_ id: Int, _ title: String? = "Notes", _ frame: CGRect = CGRect(x: 0, y: 40, width: 800, height: 600), onScreen: Bool = true) -> AppWindow {
    AppWindow(id: id, title: title, frame: frame, onScreen: onScreen)
}

@Suite("Which of an app's windows its preview shows")
struct AppWindowsTests {
    @Test("Those on screen first, then those on other desktops; what is on none is no window")
    func desktops() {
        let all = [window(5, onScreen: false), window(3), window(9, onScreen: false), window(4)]
        let shown = AppWindow.shown(all, desktops: [71: [3, 4], 72: [5]], hidden: false, minimised: [])
        #expect(shown.map(\.id) == [3, 4, 5])
        #expect(shown.map(\.desktop) == [71, 71, 72])
    }

    @Test("A hidden app's windows are on no screen, and count when they have a name")
    func hidden() {
        let all = [window(5, onScreen: false), window(6, "", onScreen: false)]
        #expect(AppWindow.shown(all, desktops: [:], hidden: true, minimised: []).map(\.id) == [5])
        #expect(AppWindow.shown([window(7, nil, onScreen: false)], desktops: [:], hidden: true, minimised: []).map(\.id) == [7], "no names without Screen Recording")
    }

    @Test("Small helpers and minimised windows are left out")
    func small() {
        let tiny = window(2, "", CGRect(x: 0, y: 0, width: 90, height: 40)), low = window(3, "Notes", CGRect(x: 10, y: 50, width: 700, height: 500), onScreen: false)
        #expect(AppWindow.shown([tiny, low, window(4)], desktops: [71: [2, 3, 4]], hidden: false, minimised: [CGRect(x: 10, y: 50, width: 700, height: 500)]).map(\.id) == [4])
    }
}

@Suite("Finding a window by what Accessibility says of it")
struct WindowMatchTests {
    let one = CGRect(x: 0, y: 40, width: 800, height: 600), two = CGRect(x: 90, y: 70, width: 800, height: 600)

    @Test("By its place, where the names are alike")
    func place() {
        let all = [window(1, "Notes", one), window(2, "Notes", two)]
        #expect(AppWindow.index(of: 2, in: all, among: [("Notes", one), ("Notes", two)]) == 1)
    }

    @Test("By its name, where the places are alike")
    func name() {
        let all = [window(1, "Notes", one), window(2, "Plans", one)]
        #expect(AppWindow.index(of: 2, in: all, among: [("Plans", one), ("Notes", one)]) == 0)
    }

    @Test("Both alike: the same one from the front")
    func twins() {
        let all = [window(1, "Notes", one), window(2, "Notes", one)]
        #expect(AppWindow.index(of: 2, in: all, among: [("Notes", one), ("Notes", one)]) == 1)
        #expect(AppWindow.index(of: 2, in: all, among: [("Notes", one)]) == nil, "which of the two it is can't be told")
    }

    @Test("Shrunk into Stage Manager's strip, by a name only one has")
    func strip() {
        let all = [window(1, "Notes", CGRect(x: 4, y: 200, width: 160, height: 120)), window(2, "Plans", one)]
        #expect(AppWindow.index(of: 1, in: all, among: [("Plans", one), ("Notes", two)]) == 1)
    }

    @Test("An app that tells Accessibility another name than the window list has: by a place only one has")
    func otherName() {
        let all = [window(1, "", CGRect(x: 0, y: 40, width: 800, height: 80)), window(2, "Plans: the whole of it", one)]
        #expect(AppWindow.index(of: 2, in: all, among: [("Plans", one)]) == 0)
        #expect(AppWindow.index(of: 2, in: all + [window(3, "Notes", one)], among: [("Harbour", one)]) == nil, "two are there: one may be on another desktop")
        #expect(AppWindow.index(of: 2, in: all, among: [("Tides", one), ("Tables", one)]) == nil)
        let both = [window(1, "Plans", one), window(2, "Tables", one)], told = [("Tables - Harbour", one), ("Plans - Harbour", one)]
        #expect(AppWindow.index(of: 1, in: both, among: told) == 1, "two in one place: by how its name begins")
        #expect(AppWindow.index(of: 1, in: [window(1, "Plans", one), window(2, "Plan", one)], among: [("Plans - Harbour", one), ("Plan - Harbour", one)]) == nil, "begins like both")
    }

    @Test("Without names, by its place alone; and not there at all")
    func unnamed() {
        let all = [window(1, nil, one), window(2, nil, two)]
        #expect(AppWindow.index(of: 2, in: all, among: [("Notes", one), ("Plans", two)]) == 1)
        #expect(AppWindow.index(of: 2, in: all, among: [("Notes", one)]) == nil)
    }
}

@Suite("The nine places for a window")
struct DockPlaceTests {
    @Test("They divide what the bar and the dock leave, with nothing between")
    func places() {
        let room = CGRect(x: 100, y: 33, width: 1001, height: 801)
        func frame(_ place: DockPlace) -> CGRect { place.frame(in: room) }
        #expect(DockPlace.allCases.count == 9)
        #expect(frame(.full) == room)
        #expect(frame(.left) == CGRect(x: 100, y: 33, width: 500, height: 801))
        #expect(frame(.right) == CGRect(x: 600, y: 33, width: 501, height: 801))
        #expect(frame(.top) == CGRect(x: 100, y: 33, width: 1001, height: 400))
        #expect(frame(.bottomRight) == CGRect(x: 600, y: 433, width: 501, height: 401))
        #expect(frame(.topLeft).union(frame(.topRight)).union(frame(.bottomLeft)).union(frame(.bottomRight)) == room)
    }
}

@Suite("When a preview opens and closes")
struct DockRestingTests {
    @Test("Only after the pointer has rested")
    func opens() {
        var resting = DockResting()
        resting.pointer(.tile("a"), now: 0)
        #expect(resting.due == DockResting.open)
        resting.tick(now: 0.1)
        #expect(resting.showing == nil)
        resting.pointer(.tile("a"), now: 0.2)
        #expect(resting.due == DockResting.open, "moving within a tile is resting on it")
        resting.tick(now: DockResting.open)
        #expect(resting.showing == "a")
        #expect(resting.due == nil)
    }

    @Test("Passing over opens nothing")
    func passing() {
        var resting = DockResting()
        resting.pointer(.tile("a"), now: 0)
        resting.pointer(.tile("b"), now: 0.2)
        resting.tick(now: DockResting.open)
        #expect(resting.showing == nil)
        resting.pointer(.away, now: 0.5)
        #expect(resting.due == nil)
    }

    @Test("While one is open the next comes sooner, and the way up to it is open")
    func moves() {
        var resting = DockResting()
        resting.pointer(.tile("a"), now: 0)
        resting.tick(now: 1)
        resting.pointer(.tile("b"), now: 2)
        resting.tick(now: 2 + DockResting.next)
        #expect(resting.showing == "b")
        resting.pointer(.away, now: 3)
        resting.pointer(.panel, now: 3.1)
        resting.tick(now: 4)
        #expect(resting.showing == "b")
        resting.pointer(.away, now: 5)
        resting.tick(now: 5 + DockResting.close)
        #expect(resting.showing == nil)
    }

    @Test("A click closes it, and it stays closed until the pointer has left the tile")
    func clicked() {
        var resting = DockResting()
        resting.pointer(.tile("a"), now: 0)
        resting.tick(now: 1)
        resting.stop()
        #expect(resting.showing == nil)
        resting.pointer(.tile("a"), now: 1.1)
        resting.tick(now: 9)
        #expect(resting.showing == nil)
        resting.pointer(.away, now: 10)
        resting.pointer(.tile("a"), now: 11)
        resting.tick(now: 12)
        #expect(resting.showing == "a")
    }
}

@Suite("Where the dock's own panel opens")
struct DockPanelPlaceTests {
    let display = DisplayInfo(id: 1, frame: CGRect(x: 1000, y: 0, width: 1470, height: 956), barHeight: 33)

    @Test("Over the middle of its tile, and within the display at either end")
    func along() {
        let layout = Dock.layout(tiles: 12, size: 48, on: display), top = layout.capsule.minY
        func place(_ x: CGFloat, _ height: CGFloat = 300) -> CGRect { Dock.panel(CGSize(width: 400, height: height), over: x, above: layout, gap: 14, on: display) }
        #expect(place(1700) == CGRect(x: 1500, y: top - 14 - 300, width: 400, height: 300))
        #expect(place(1010).minX == 1012)
        #expect(place(2460).maxX == 2458)
        #expect(place(1700, 2000).minY == 41, "never under the bar")
        #expect(place(1700, 2000).maxY == top - 14)
    }
}

@Suite("The badge on a tile")
struct DockBadgeTests {
    @Test("As the macOS Dock has it, short")
    func short() {
        #expect(["3", " 12 ", "", "1200", "9999+", "New"].map { Dock.badge($0) } == ["3", "12", nil, "999+", "999+", "New"])
        #expect(Dock.badge(nil) == nil)
        #expect(Dock.badge("Attention") == "•")
        #expect(["1,234", "1.234", "12 345"].map { Dock.badge($0) } == ["999+", "999+", "999+"])
    }

    @Test("An app folder has its apps' together")
    func folder() {
        #expect(Dock.badge(of: ["a": "3", "b": "999+", "c": "•"], for: ["a", "z"]) == "3")
        #expect(Dock.badge(of: ["a": "3", "b": "4"], for: ["a", "b"]) == "7")
        #expect(Dock.badge(of: ["a": "3", "b": "•"], for: ["a", "b"]) == "•")
        #expect(Dock.badge(of: ["a": "3"], for: ["z"]) == nil)
    }
}
