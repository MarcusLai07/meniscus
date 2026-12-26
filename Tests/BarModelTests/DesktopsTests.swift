import BarModel
import CoreGraphics
import Testing

@Suite struct DesktopsFileTests {
    /// Shaped like the real one: the main display first, one that isn't connected, then the other.
    static func configuration(main: [(Int, Int)] = [(1, 0), (5, 0), (6, 0)], current: Int = 5) -> [String: Any] {
        func space(_ id: Int, _ type: Int = 0) -> [String: Any] { ["ManagedSpaceID": id, "type": type, "uuid": "u\(id)"] }
        return [
            "Management Data": ["Monitors": [
                ["Display Identifier": "Main", "Current Space": space(current), "Spaces": main.map { space($0.0, $0.1) }],
                ["Display Identifier": "Gone"],
                ["Display Identifier": "Side", "Current Space": space(9), "Spaces": [space(9)]],
            ] as [[String: Any]]],
            "Space Properties": [
                ["name": "u1", "windows": [100, 11]], ["name": "u5", "windows": [500, 51, 52]],
                ["name": "u6", "windows": [600]], ["name": "u9", "windows": [900, 91]],
            ] as [[String: Any]],
        ]
    }

    @Test func readsDesktopsInOrder() {
        let file = DesktopsFile(Self.configuration())
        #expect(file.desktops.map(\.id) == [1, 5, 6, 9])
        #expect(file.desktops.map(\.number) == [1, 2, 3, 4])
        #expect(file.desktops.map(\.display) == ["Main", "Main", "Main", "Side"])
        #expect(file.windows[5] == [500, 51, 52])
        #expect(file.showing == [5, 9])
    }

    @Test func aFullScreenAppHasNoNumber() {
        let file = DesktopsFile(Self.configuration(main: [(1, 0), (5, 4), (6, 0)]))
        #expect(file.desktops.map(\.number) == [1, nil, 2, 3])
    }

    @Test func surviveNonsense() {
        #expect(DesktopsFile([:]) == DesktopsFile())
        #expect(DesktopsFile(["Management Data": ["Monitors": [["Spaces": 3]]], "Space Properties": "x"]).desktops.isEmpty)
    }
}

@Suite struct DesktopsStateTests {
    let file = DesktopsFile(DesktopsFileTests.configuration())
    /// Each desktop's window behind everything is its id × 100. Windows 11, 51, 52 and 91 are apps'.
    let all = [100, 500, 600, 900].map { DesktopWindow(id: $0, app: 1, ordinary: false, behind: true) }
        + [DesktopWindow(id: 11, app: 20), DesktopWindow(id: 51, app: 30), DesktopWindow(id: 52, app: 20), DesktopWindow(id: 91, app: 40, display: "Side")]

    /// One reading, and another once everything stood still.
    func see(_ state: inout DesktopsState, _ onScreen: Set<Int>, _ windows: [DesktopWindow]? = nil, file other: DesktopsFile? = nil, at time: Double = 10) {
        for now in [time, time + 1] { _ = state.read(file: other ?? file, onScreen: onScreen, all: windows ?? all, now: now) }
    }

    func started() -> DesktopsState {
        var state = DesktopsState()
        see(&state, [500, 900, 51, 52, 91], at: 0)
        return state
    }

    @Test func showsAppsOnceAndInAStableOrder() {
        var state = started()
        #expect(state.tiles.map(\.apps) == [[20], [30, 20], [], [40]])
        #expect(state.tiles.filter(\.showing).map(\.id) == [5, 9])
        let changed = state.read(file: file, onScreen: [500, 900, 51, 52, 91], all: all.reversed(), now: 5)
        #expect(!changed)
        #expect(state.settled)
    }

    @Test func goesByTheScreenWhileTheFileIsLate() {
        var state = started()
        let changed = state.read(file: file, onScreen: [100, 900, 11, 91], all: all, now: 5)
        #expect(changed)
        #expect(state.showing == [1, 9])
        #expect(state.tiles.map(\.apps) == [[20], [30, 20], [], [40]])
    }

    @Test func waitsWhileOneSlidesIn() {
        var state = started()
        see(&state, [100, 500, 900, 11, 51, 52, 91])
        #expect(state.showing == [5, 9])
        #expect(state.tiles.map(\.apps) == [[20], [30, 20], [], [40]])
    }

    /// Seen live: on its way out, desktop 5's windows pass over the other display.
    @Test func windowsThatSlideStayWhereTheyWere() {
        var state = started()
        for step in 0 ..< 10 {
            let sliding = all.map { window in
                var window = window
                if [51, 52].contains(window.id) { window.frame.origin.x = -200 * CGFloat(step); window.display = "Side" }
                return window
            }
            _ = state.read(file: file, onScreen: [500, 900, 51, 52, 91], all: sliding, now: 5 + 0.1 * Double(step))
            #expect(!state.settled)
        }
        #expect(state.tiles.map(\.apps) == [[20], [30, 20], [], [40]])
        see(&state, [600, 900, 91])
        #expect(state.tiles.map(\.apps) == [[20], [30, 20], [], [40]])
    }

    @Test func goesByTheFileWithoutWindowsToGoBy() {
        var state = DesktopsState()
        let apps = all.filter { !$0.behind }
        see(&state, [51, 52, 91], apps, at: 0)
        #expect(state.showing == [5, 9])
        see(&state, [91], apps, file: DesktopsFile(DesktopsFileTests.configuration(current: 6)))
        #expect(state.showing == [6, 9])
    }

    /// A full-screen app's desktop that the file doesn't know yet, or that has nothing behind its window.
    @Test func aFullScreenAppLeavesTheOthersAlone() {
        var state = started()
        let more = all + [DesktopWindow(id: 99, app: 50)]
        see(&state, [900, 91, 99], more)
        #expect(state.tiles.map(\.apps) == [[20], [30, 20], [], [40]])
        var known = DesktopsFile(DesktopsFileTests.configuration(main: [(1, 0), (5, 0), (6, 0), (7, 4)]))
        known.windows[7] = [99]
        see(&state, [900, 91, 99], more, file: known, at: 20)
        #expect(state.showing == [7, 9])
        #expect(state.tiles.map(\.apps) == [[20], [30, 20], [], [50], [40]])
    }

    /// Desktop 7 is a full-screen app's, whose window is 99. Window 3 is on every desktop.
    func fullScreen(_ windows: Set<Int>) -> DesktopsFile {
        var file = DesktopsFile(DesktopsFileTests.configuration(main: [(1, 0), (5, 0), (6, 0), (7, 4)]))
        file.windows[7] = windows
        for id in [1, 5, 6, 7] { file.windows[id]?.insert(3) }
        return file
    }

    /// Seen live 2026-12-17: an app ended while its window filled the screen, and macOS's file kept that desktop for an hour.
    @Test func aFullScreenAppThatEndedLeavesNoTile() {
        let more = all + [DesktopWindow(id: 3, app: 60), DesktopWindow(id: 99, app: 50)], ended = more.filter { $0.id != 99 }
        var state = DesktopsState()
        see(&state, [900, 91, 3, 99], more, file: fullScreen([99]), at: 0)
        #expect(state.tiles.map(\.id) == [1, 5, 6, 7, 9] && state.showing == [7, 9])
        // On another desktop it's still there, as long as its window is.
        see(&state, [500, 900, 3, 51, 52, 91], more, file: fullScreen([99]), at: 10)
        #expect(state.tiles.map(\.id) == [1, 5, 6, 7, 9])
        see(&state, [500, 900, 3, 51, 52, 91], ended, file: fullScreen([99]), at: 20)
        #expect(state.tiles.map(\.id) == [1, 5, 6, 9] && state.showing == [5, 9])
        // Nor when the file was written after the end, or is all there is to go by.
        see(&state, [100, 900, 3, 11, 91], ended, file: fullScreen([]), at: 30)
        #expect(state.tiles.map(\.id) == [1, 5, 6, 9])
        var fresh = DesktopsState()
        see(&fresh, [100, 900, 3, 11, 91], ended, file: fullScreen([]), at: 0)
        #expect(fresh.tiles.map(\.id) == [1, 5, 6, 9])
        // A full-screen app again: its window comes before the file knows of it.
        see(&state, [900, 91, 3, 99], more, file: fullScreen([]), at: 40)
        #expect(state.tiles.map(\.id) == [1, 5, 6, 7, 9] && state.showing == [7, 9])
    }

    @Test func aWindowBackFromFullScreenLeavesNoTile() {
        let more = all + [DesktopWindow(id: 99, app: 50)]
        var state = DesktopsState()
        see(&state, [900, 91, 99], more, file: fullScreen([99]), at: 0)
        see(&state, [500, 900, 51, 52, 91, 99], more, file: fullScreen([99]), at: 10)
        #expect(state.tiles.map(\.id) == [1, 5, 6, 9])
        #expect(state.tiles[1].apps == [30, 20, 50])
        // Nor once another desktop shows.
        see(&state, [100, 900, 11, 91], more, file: fullScreen([99]), at: 20)
        #expect(state.tiles.map(\.id) == [1, 5, 6, 9])
        // A background app's window has no icon, but is seen all the same.
        var background = DesktopsState()
        see(&background, [500, 900, 51, 52, 91, 99], all + [DesktopWindow(id: 99, app: 50, ordinary: false)], file: fullScreen([99]), at: 0)
        #expect(background.tiles.map(\.id) == [1, 5, 6, 9])
    }

    /// The file lists it under every desktop, and its window stands on the other display.
    @Test func aWindowOnEveryDesktopKeepsNoTile() {
        var everywhere = fullScreen([99])
        everywhere.windows[9]?.insert(3)
        var state = DesktopsState()
        see(&state, [500, 900, 51, 52, 91, 3], all + [DesktopWindow(id: 3, app: 60, display: "Side")], file: everywhere, at: 0)
        #expect(state.tiles.map(\.id) == [1, 5, 6, 9])
    }

    @Test func aFullScreenAppKeepsItsTile() {
        let more = all + [DesktopWindow(id: 99, app: 50)]
        var state = DesktopsState()
        see(&state, [500, 900, 51, 52, 91], more, file: fullScreen([99]), at: 0)
        // Half a swipe towards it, a rest, and back.
        see(&state, [500, 900, 51, 52, 91, 99], more, file: fullScreen([99]), at: 10)
        see(&state, [500, 900, 51, 52, 91], more, file: fullScreen([99]), at: 20)
        #expect(state.tiles.map(\.id) == [1, 5, 6, 7, 9])
        // Hidden: the file leaves its window out.
        see(&state, [500, 900, 51, 52, 91], more, file: fullScreen([]), at: 30)
        #expect(state.tiles.map(\.id) == [1, 5, 6, 7, 9])
        // The list of windows came back empty once, with nothing on the desktop that shows.
        let few = more.filter { ![91, 51, 52].contains($0.id) }
        see(&state, [600, 900], few, file: fullScreen([99]), at: 40)
        _ = state.read(file: fullScreen([99]), onScreen: [], all: [], now: 50)
        #expect(state.tiles.map(\.id) == [1, 5, 6, 7, 9])
    }

    /// Of an app without a place in the Dock: no icon, but a desktop all the same.
    @Test func aFullScreenWindowOfABackgroundAppKeepsItsTile() {
        var state = DesktopsState()
        let more = all + [DesktopWindow(id: 99, app: 50, ordinary: false)]
        see(&state, [500, 900, 51, 52, 91], more, file: fullScreen([99]), at: 0)
        #expect(state.tiles.map(\.id) == [1, 5, 6, 7, 9])
    }

    @Test func aNewWindowGoesWhereItShows() {
        var state = started()
        let more = all + [DesktopWindow(id: 99, app: 50, display: "Side")]
        see(&state, [500, 900, 51, 52, 91, 99], more)
        #expect(state.tiles.map(\.apps) == [[20], [30, 20], [], [40, 50]])
        // It stays while the file doesn't know it yet, also once another desktop shows.
        see(&state, [100, 900, 11, 91, 99], more, at: 20)
        #expect(state.tiles.map(\.apps) == [[20], [30, 20], [], [40, 50]])
    }

    @Test func aWindowMovedToTheOtherDisplayGoesAlong() {
        var state = started()
        see(&state, [500, 900, 51, 52, 91], all.filter { $0.id != 51 } + [DesktopWindow(id: 51, app: 30, display: "Side")])
        #expect(state.tiles.map(\.apps) == [[20], [20], [], [30, 40]])
    }

    /// Seen live 2026-12-27: two apps filled desktop 3, and Stage Manager had put the one behind away past the display's left edge,
    /// which is where the other display is.
    @Test func aWindowPutAwayPastTheEdgeStaysOnItsDesktop() {
        func away(_ id: Int, _ app: Int32) -> DesktopWindow { DesktopWindow(id: id, app: app, display: "Side", past: ["Main"]) }
        var state = started()
        let put = all.filter { $0.id != 51 } + [away(51, 30)]
        see(&state, [500, 900, 51, 52, 91], put)
        #expect(state.tiles.map(\.apps) == [[20], [30, 20], [], [40]])
        // Also once another desktop shows, and when the app starts like that.
        see(&state, [100, 900, 11, 91], put, at: 20)
        #expect(state.tiles.map(\.apps) == [[20], [30, 20], [], [40]])
        var fresh = DesktopsState()
        see(&fresh, [500, 900, 51, 52, 91], put, at: 0)
        #expect(fresh.tiles.map(\.apps) == [[20], [30, 20], [], [40]])
        // One the file doesn't have yet: where it stood before it was put away.
        see(&state, [500, 900, 51, 52, 91, 99], put + [DesktopWindow(id: 99, app: 50)], at: 30)
        see(&state, [500, 900, 51, 52, 91, 99], put + [away(99, 50)], at: 40)
        #expect(state.tiles.map(\.apps) == [[20], [30, 20, 50], [], [40]])
    }

    /// A small window of the other display, beside the edge: the file says so.
    @Test func aSmallWindowBesideTheEdgeStaysOnItsDisplay() {
        var state = started()
        see(&state, [500, 900, 51, 52, 91], all.filter { $0.id != 91 } + [DesktopWindow(id: 91, app: 40, display: "Side", past: ["Main"])])
        #expect(state.tiles.map(\.apps) == [[20], [30, 20], [], [40]])
    }

    /// The two displays and the window of that day.
    @Test func knowsWhatIsPutAwayPastAnEdge() {
        let displays = [("Main", CGRect(x: 0, y: 0, width: 2560, height: 1440)), ("Side", CGRect(x: -1470, y: 163, width: 1470, height: 956))]
        func past(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> Set<String> {
            DesktopWindow.past(CGRect(x: x, y: y, width: width, height: height), displays)
        }
        #expect(past(-307, 655, 205, 161) == ["Main"])
        // In the strip that shows.
        #expect(past(-1454, 577, 136, 161).isEmpty)
        // The strip is on the right with macOS's Dock on the left.
        #expect(past(102, 600, 136, 161) == ["Side"])
        // An ordinary window, and a small one further in.
        #expect(past(-900, 356, 800, 575).isEmpty)
        #expect(past(-700, 356, 205, 161).isEmpty)
        // Above or below the display.
        #expect(past(-307, 1500, 205, 161).isEmpty)
    }

    @Test func aWindowTakenAlongLeavesItsDesktop() {
        var state = started()
        see(&state, [100, 900, 11, 51, 91])
        #expect(state.tiles.map(\.apps) == [[20, 30], [20], [], [40]])
    }

    @Test func aWindowOnEveryDesktopStaysOnAll() {
        var everywhere = file
        for id in [1, 5, 6] { everywhere.windows[id]?.insert(51) }
        var state = DesktopsState()
        see(&state, [500, 900, 51, 52, 91], file: everywhere)
        #expect(state.tiles.map(\.apps) == [[20, 30], [30, 20], [30], [40]])
    }

    /// Seen live: the second screen was unplugged, every desktop got new windows behind it, and macOS
    /// left its file as it was. Window 7 is behind all of them.
    @Test func staysRightWhileTheFileIsOld() {
        func behind(_ id: Int) -> DesktopWindow { DesktopWindow(id: id, app: 1, ordinary: false, behind: true) }
        let windows = [7, 71, 75, 76].map(behind) + all.filter { !$0.behind }.map { DesktopWindow(id: $0.id, app: $0.app) }
        var state = DesktopsState()
        // Desktop 5 by its apps' windows, then desktop 1; 6 is empty, and the only one left.
        see(&state, [7, 75, 51, 52], windows, at: 0)
        #expect(state.showing.contains(5))
        see(&state, [7, 71, 11], windows, at: 10)
        #expect(state.showing.contains(1))
        see(&state, [7, 76], windows, at: 20)
        #expect(state.showing.contains(6))
        #expect(state.tiles.prefix(3).map(\.apps) == [[20], [30, 20], []])
        // Known from now on by what is behind, also when a window was taken along.
        see(&state, [7, 71, 11, 51], windows, at: 30)
        #expect(state.showing.contains(1))
        #expect(state.tiles.prefix(3).map(\.apps) == [[20, 30], [20], []])
        // One only the file doesn't have: nothing new is behind it, so the last one stays.
        see(&state, [7, 91], windows, at: 40)
        #expect(state.showing.contains(1))
        // Started anew, on the empty one: the others' windows would be on screen.
        var fresh = DesktopsState()
        see(&fresh, [7, 76], windows, at: 0)
        #expect(fresh.showing.contains(6))
        // New windows behind again: learned again from the apps' windows.
        let newer = [8, 81, 85, 86].map(behind) + windows.filter { !$0.behind }
        see(&state, [8, 85, 52], newer, at: 50)
        #expect(state.showing.contains(5))
    }

    /// Minimised, hidden or closed: some closed windows stay in the list.
    @Test func aWindowPutAwayGoes() {
        var state = started()
        see(&state, [500, 900, 52, 91])
        #expect(state.tiles[1].apps == [20])
    }

    /// Seen live.
    @Test func oneEmptyReadingChangesNothing() {
        var state = started()
        let before = state.tiles
        let changed = state.read(file: file, onScreen: [], all: [], now: 5)
        #expect(!changed)
        let unread = state.read(file: DesktopsFile(), onScreen: [500, 900, 51, 52, 91], all: all, now: 5.05)
        #expect(!unread)
        see(&state, [500, 900, 51, 52, 91], at: 5.1)
        #expect(state.tiles == before)
    }

    @Test func aClosedWindowElsewhereGoes() {
        var state = started()
        see(&state, [500, 900, 51, 52, 91], all.filter { $0.id != 11 })
        #expect(state.tiles[0].apps.isEmpty)
    }

    @Test func aRemovedDesktopGoes() {
        var state = started()
        see(&state, [500, 900, 51, 52, 91], file: DesktopsFile(DesktopsFileTests.configuration(main: [(1, 0), (5, 0)])))
        #expect(state.tiles.map(\.id) == [1, 5, 9])
        #expect(state.tiles.map(\.desktop.number) == [1, 2, 3])
    }
}

@Suite struct DesktopRouteTests {
    let tiles = [1, 2, 3, 4].map {
        DesktopTile(desktop: Desktop(id: $0 * 10, display: $0 == 4 ? "Side" : "Main", number: $0 == 3 ? nil : $0), apps: [], showing: $0 == 2 || $0 == 4)
    }

    @Test func goesStraightWhereItCan() {
        #expect(DesktopRoute.next(to: 10, tiles: tiles, numbers: [1, 2], steps: true) == .number(1))
    }

    @Test func stepsOtherwise() {
        #expect(DesktopRoute.next(to: 10, tiles: tiles, numbers: [], steps: true) == .left)
        #expect(DesktopRoute.next(to: 30, tiles: tiles, numbers: [1, 2, 3, 4], steps: true) == .right)
    }

    @Test func knowsWhenThereIsNoWay() {
        #expect(DesktopRoute.next(to: 20, tiles: tiles, numbers: [2], steps: true) == nil)
        #expect(DesktopRoute.next(to: 10, tiles: tiles, numbers: [], steps: false) == nil)
        #expect(DesktopRoute.next(to: 99, tiles: tiles, numbers: [1], steps: true) == nil)
    }
}

@Suite struct DesktopStripTests {
    func tile(_ id: Int, _ apps: Int) -> DesktopTile {
        DesktopTile(desktop: Desktop(id: id, display: "Main", number: id), apps: (0 ..< Int32(apps)).map { $0 }, showing: false)
    }

    @Test func shrinksFromTheFullestTile() {
        let tiles = [tile(1, 2), tile(2, 4), tile(3, 0)]
        #expect(DesktopStrip.width(tiles[0], limit: 5) == 46)
        #expect(DesktopStrip.width(tiles[2], limit: 5) == DesktopStrip.dot)
        let widths = DesktopStrip.widths(tiles)
        #expect(widths == widths.sorted(by: >))
        #expect(widths.count == 5)
        #expect(widths.last == 3 * DesktopStrip.dot + 2 * DesktopStrip.gap)
        for width in widths { #expect(DesktopStrip.width(tiles, limit: DesktopStrip.limit(tiles, in: width)) == width) }
    }

    @Test func noDesktopsTakeNoRoom() { #expect(DesktopStrip.widths([]).isEmpty) }
}
