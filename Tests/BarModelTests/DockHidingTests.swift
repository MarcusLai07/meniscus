import BarModel
import CoreGraphics
import Testing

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
