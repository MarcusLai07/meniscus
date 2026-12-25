import BarModel
import CoreGraphics
import Testing

@Suite("What waits on the person brings the dock up")
struct DockCallsTests {
    @Test("Up once for each thing that waits, and gone when it is dealt with")
    func onceForEach() {
        var calls = DockCalls()
        calls.follow([], now: 0)
        #expect(!calls.isUp)
        calls.follow(["question 1"], now: 10)
        #expect(calls.isUp)
        calls.follow([], now: 11)
        #expect(!calls.isUp, "answered")
        // Asked again, it is another one.
        calls.follow(["question 1"], now: 20)
        #expect(calls.isUp)
        calls.tick(now: 20.5, touched: 20.5, pointed: false)
        calls.tick(now: 28.5, touched: 28.4, pointed: false)
        #expect(!calls.isUp, "seen for long enough")
        // It still waits, and isn't told of twice.
        calls.follow(["question 1"], now: 60)
        #expect(!calls.isUp)
        calls.follow(["question 1", "reminder"], now: 61)
        #expect(calls.isUp)
        // Up for the reminder, not for the question that was put aside.
        calls.follow(["question 1"], now: 62)
        #expect(!calls.isUp)
    }

    @Test("It stays while nobody touches the Mac, and while the pointer is on it")
    func waitsForThePerson() {
        var calls = DockCalls()
        calls.follow(["question"], now: 100)
        for now in stride(from: 101.0, to: 400, by: 1) { calls.tick(now: now, touched: 95, pointed: false) }
        #expect(calls.isUp)
        calls.tick(now: 400, touched: 399.5, pointed: false)
        calls.tick(now: 407, touched: 406, pointed: false)
        #expect(calls.isUp)
        calls.tick(now: 407.4, touched: 407, pointed: true)
        calls.tick(now: 414, touched: 414, pointed: false)
        #expect(calls.isUp)
        calls.tick(now: 415.5, touched: 414, pointed: false)
        #expect(!calls.isUp)
    }

    @Test("A click elsewhere puts it away, but not one made as it comes")
    func clicks() {
        var calls = DockCalls()
        calls.follow(["question"], now: 100)
        calls.clickedElsewhere(now: 100.4)
        #expect(calls.isUp)
        calls.clickedElsewhere(now: 103.5)
        #expect(!calls.isUp)
        calls.follow(["question", "another"], now: 110)
        calls.putAway()
        #expect(!calls.isUp)
        calls.follow(["question", "another"], now: 111)
        #expect(!calls.isUp)
    }

    @Test("One press of the hotkey puts it away, whatever else holds it up")
    func hotkey() {
        func press(_ hiding: inout DockHiding, _ calls: inout DockCalls) -> Bool {
            if calls.hotkey(otherwise: hiding.shows(fullScreen: false, pointer: .away)) { hiding.hotkey(fullScreen: false) }
            return hiding.shows(fullScreen: false, pointer: .away, busy: calls.isUp)
        }
        var hiding = DockHiding(hides: true), calls = DockCalls()
        calls.follow(["question"], now: 0)
        // Up for the question alone: the key isn't also to hold it up.
        do { let up = press(&hiding, &calls); #expect(!up && !hiding.heldUp) }
        do { let up = press(&hiding, &calls); #expect(up && hiding.heldUp) }
        // Held up by the key, and then a question.
        calls.follow(["question", "another"], now: 1)
        do { let up = press(&hiding, &calls); #expect(!up) }
        // Always shown.
        hiding = DockHiding(hides: false)
        #expect(!hiding.isAway(fullScreen: false) && hiding.isAway(fullScreen: true))
        calls.follow([], now: 2)
        calls.follow(["question"], now: 3)
        do { let up = press(&hiding, &calls); #expect(!up && hiding.isAway(fullScreen: false)) }
    }
}

@Suite("When the dock shows and when it hides")
struct DockHidingTests {
    @Test("Always shown stays")
    func alwaysShownStays() {
        let dock = DockHiding(hides: false)
        #expect(dock.shows(fullScreen: false, pointer: .away))
    }

    @Test("Hidden, it comes up at the edge and stays while the pointer is on it or it is busy")
    func hiddenComesUpAtTheEdgeAndStaysUnderThePointer() {
        let dock = DockHiding(hides: true)
        #expect(!dock.shows(fullScreen: false, pointer: .away))
        #expect(dock.shows(fullScreen: false, pointer: .atEdge))
        #expect(dock.shows(fullScreen: false, pointer: .onDock))
        #expect(dock.shows(fullScreen: false, pointer: .away, busy: true))
    }

    @Test("A full-screen app hides it until the edge")
    func fullScreenHidesItUntilTheEdge() {
        let dock = DockHiding(hides: false)
        #expect(!dock.shows(fullScreen: true, pointer: .away))
        #expect(dock.shows(fullScreen: true, pointer: .atEdge))
    }

    @Test("The hotkey puts an always-shown dock away, and brings it back")
    func theHotkeyPutsAnAlwaysShownDockAway() {
        var dock = DockHiding(hides: false)
        dock.hotkey(fullScreen: false)
        #expect(!dock.shows(fullScreen: false, pointer: .atEdge))
        dock.clickedElsewhere()
        #expect(!dock.shows(fullScreen: false, pointer: .away))
        dock.hotkey(fullScreen: false)
        #expect(dock.shows(fullScreen: false, pointer: .away))
    }

    @Test("The hotkey holds a hidden dock up until a click elsewhere")
    func theHotkeyHoldsAHiddenDockUpUntilAClickElsewhere() {
        var dock = DockHiding(hides: true)
        dock.hotkey(fullScreen: false)
        #expect(dock.shows(fullScreen: false, pointer: .away))
        dock.clickedElsewhere()
        #expect(!dock.shows(fullScreen: false, pointer: .away))
    }

    @Test("The hotkey in full screen brings it up, and doesn't leave it put away")
    func theHotkeyInFullScreenDoesNotPutItAway() {
        var dock = DockHiding(hides: false)
        dock.hotkey(fullScreen: true)
        #expect(dock.shows(fullScreen: true, pointer: .away))
        dock.clickedElsewhere()
        #expect(dock.shows(fullScreen: false, pointer: .away))
    }

    @Test("The edge under the capsule calls it up, and only the edge while it is hidden")
    func pointer() {
        let builtIn = DisplayInfo(id: 1, frame: CGRect(x: 1920, y: 60, width: 1470, height: 956), barHeight: 32)
        // The capsule is 180 × 68 at (2565, 938); the display ends at 1016.
        let layout = Dock.layout(tiles: 3, size: 48, on: builtIn)
        func at(_ x: CGFloat, _ y: CGFloat, shown: Bool) -> DockPointer {
            Dock.pointer(at: CGPoint(x: x, y: y), in: layout, on: builtIn, shown: shown)
        }
        #expect(at(2600, 1015, shown: false) == .atEdge)
        #expect(at(2500, 1015, shown: false) == .away)
        #expect(at(2600, 950, shown: false) == .away)
        #expect(at(2600, 950, shown: true) == .onDock)
        #expect(at(2600, 1010, shown: true) == .onDock)
        #expect(at(2600, 1010, shown: false) == .away)
        #expect(at(2600, 930, shown: true) == .away)
        // The right end, and a display below.
        #expect(at(2744, 1015, shown: false) == .atEdge)
        #expect(at(2745, 1015, shown: false) == .away)
        #expect(at(2600, 1016, shown: true) == .away)
    }

    @Test("Shown, the dock reaches up to the top of a lifted tile")
    func reach() {
        let builtIn = DisplayInfo(id: 1, frame: CGRect(x: 1920, y: 60, width: 1470, height: 956), barHeight: 32)
        let layout = Dock.layout(tiles: 3, size: 48, on: builtIn)
        func at(_ y: CGFloat, shown: Bool) -> DockPointer {
            Dock.pointer(at: CGPoint(x: 2600, y: y), in: layout, on: builtIn, shown: shown, reach: 10)
        }
        #expect(at(930, shown: true) == .onDock)
        #expect(at(927, shown: true) == .away)
        #expect(at(930, shown: false) == .away)
    }
}
