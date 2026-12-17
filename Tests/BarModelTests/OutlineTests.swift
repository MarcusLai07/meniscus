import BarModel
import CoreGraphics
import Testing

@Suite struct OutlineTests {
    let display = DisplayInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), barHeight: 33, notch: 645.5 ... 824.5)
    func piece(_ x: CGFloat, _ width: CGFloat) -> CGRect { CGRect(x: x, y: 3, width: width, height: 27) }

    @Test func sidesFollowWhatIsBeside() {
        let all = [piece(4, 176), piece(411, 86), piece(1049, 193), piece(1246, 210)]
        #expect(Outline.sides(of: all, on: display) == [
            Sides(left: .wall(4), right: .flare), Sides(left: .flare, right: .flare),
            Sides(left: .flare, right: .joined(2)), Sides(left: .joined(2), right: .flare),
        ])
    }
    @Test func theirOrderDoesNotMatter() {
        let sides = Outline.sides(of: [piece(1246, 210), piece(1049, 193)], on: display)
        #expect(sides == [Sides(left: .joined(2), right: .flare), Sides(left: .flare, right: .joined(2))])
    }
    @Test func joinedPartsFillAnOddGap() {
        let sides = Outline.sides(of: [piece(900, 100), piece(1005, 100)], on: display)
        #expect(sides[0].right == .joined(2) && sides[1].left == .joined(3))
    }
    @Test func twentyPointsApartIsApart() {
        #expect(Outline.sides(of: [piece(900, 100), piece(1020, 100)], on: display)[0].right == .flare)
        #expect(Outline.sides(of: [piece(900, 100), piece(1019, 100)], on: display)[0].right == .joined(9))
    }
    @Test func noFlareReachesARealIcon() {
        let icon = CGRect(x: 1211, y: 0, width: 34, height: 33)
        let sides = Outline.sides(of: [piece(1246, 210)], on: display, bare: [icon])
        #expect(sides[0].left == .straight)
        #expect(!Outline.path(piece(1246, 210), sides[0], bar: display.barRect).boundingBoxOfPath.intersects(icon))
    }
    @Test func iconsUpToTheNotchRunIntoIt() {
        #expect(Outline.sides(of: [piece(828, 414)], on: display)[0].left == .wall(3.5))
    }
    @Test func theOutlineCoversItsPieceAndNothingElse() {
        let pill = piece(1246, 210), sides = Sides(left: .joined(2), right: .flare)
        let path = Outline.path(pill, sides, bar: display.barRect)
        // Also where it runs on into its neighbour, right down to their lower edge, which is one straight line.
        #expect([CGPoint(x: 1350, y: 0.5), CGPoint(x: 1350, y: 29.5), CGPoint(x: 1244.5, y: 10), CGPoint(x: 1244.5, y: 29.5), CGPoint(x: 1459, y: 0.5)].allSatisfy { path.contains($0) })
        // Under the flare, at the round corner, below the piece.
        #expect([CGPoint(x: 1459, y: 12), CGPoint(x: 1455.5, y: 29.5), CGPoint(x: 1350, y: 31)].allSatisfy { !path.contains($0) })
        #expect(path.boundingBoxOfPath == CGRect(x: 1244, y: 0, width: 222, height: 30))
        // Its window is no wider: it takes the clicks even where it is clear, and an icon may end a point before the pill.
        #expect(Outline.room(pill, sides, bar: display.barRect) == CGRect(x: 1244, y: 0, width: 222, height: 30))
    }
    @Test func aLowBarKeepsItsOutline() {
        let low = DisplayInfo(id: 2, frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), barHeight: 24)
        let tile = CGRect(x: 500, y: 3, width: 16, height: 18), path = Outline.path(tile, Sides(left: .flare, right: .flare), bar: low.barRect)
        #expect(path.contains(CGPoint(x: 508, y: 12)) && path.boundingBoxOfPath.maxY <= 21 && path.boundingBoxOfPath.minX >= 490)
        let joined = Outline.path(tile, Sides(left: .joined(2), right: .joined(2)), bar: low.barRect)
        #expect(joined.boundingBoxOfPath == CGRect(x: 498, y: 0, width: 20, height: 21) && joined.contains(CGPoint(x: 498.5, y: 20.5)))
    }

    @Test func aPieceOnItsWayIsOnItsOwn() {
        // The song comes to stand beside the desktops, and the pill stays joined to the icons.
        let pieces = [piece(411, 86), piece(501, 120), piece(1049, 193), piece(1246, 210)], next = Outline.sides(of: pieces, on: display)
        let apart = Outline.onTheWay(next, of: pieces, was: [Sides(left: .flare, right: .flare), Sides(left: .flare, right: .flare), next[2], next[3]], moving: [1])
        #expect(apart[0] == Sides(left: .flare, right: .straight) && apart[1] == Sides(left: .straight, right: .flare))
        #expect(apart[2] == next[2] && apart[3] == next[3])
    }

    @Test func aPieceThatLeavesLetsGoAtOnce() {
        let pieces = [piece(411, 86), piece(681, 120)], next = Outline.sides(of: pieces, on: display)
        let was = [Sides(left: .flare, right: .joined(2)), Sides(left: .joined(2), right: .flare)]
        #expect(Outline.onTheWay(next, of: pieces, was: was, moving: [1]) == [Sides(left: .flare, right: .straight), Sides(left: .straight, right: .flare)])
        // Once it is there, nothing holds its sides any more.
        #expect(Outline.onTheWay(next, of: pieces, was: was, moving: []) == next)
    }
}

/// The sides of everything on one bar, with the built-in display's real sizes.
@Suite struct BarPiecesTests {
    let display = DisplayInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), barHeight: 33, notch: 645.5 ... 824.5)
    let theme = Theme(.named("ocean"), style: .liquid, opacity: 0.4)

    func snapshot() -> BarSnapshot {
        // Five icons, of which the first three are hidden, then Battery, Control Center and Clock.
        let icons: [(CGFloat, CGFloat)] = [(994, 24), (1018, 34), (1052, 34), (1108, 59), (1165, 80)]
        let status: [(CGFloat, CGFloat, Kind)] = [(1252, 26, .battery), (1294, 26, .controlCenter), (1333, 114, .clock)]
        func item(_ name: String, _ x: CGFloat, _ width: CGFloat, _ kind: Kind) -> Item {
            Item(id: ItemID(owner: name, key: "#0"), pid: 1, title: "", frame: CGRect(x: x, y: 3, width: width, height: 24), source: .read, kind: kind)
        }
        let items = icons.enumerated().map { item("icon.\($0)", $1.0, $1.1, .thirdParty) } + status.enumerated().map { item("status.\($0)", $1.0, $1.1, $1.2) }
        return BarSnapshot(display: display, focused: true, items: items, menus: 10 ... 430, appMenus: 43 ... 430, menusSource: .read)
    }

    func pieces(_ theme: Theme, cover: MenusCover? = nil, widgets: [BarPieces.ID: CGRect] = [:]) -> BarPieces {
        let bar = snapshot(), pill = Plan.pillFrame(bar, run: Plan.statusRun(bar)!, theme: theme)
        let runs = Arrange.hiddenRuns(bar, wishes: Wishes(hidden: Set(bar.items.prefix(3).map(\.id))), theme: theme)
        let shapes = Plan.backdrop(bar, theme: theme, pill: pill, cover: cover?.rect, runs: runs)
        return BarPieces(bar, shapes: shapes, cover: cover, pill: pill, runs: runs, widgets: widgets)
    }

    @Test func iconsAndPillAreOneBody() {
        let sides = pieces(theme).sides
        #expect(sides[.menus] == Sides(left: .wall(4), right: .flare))
        // What lies behind the icons draws the whole gap: the pill's window would take the clicks of the last one's edge.
        #expect(sides[.icons("items-0")] == Sides(left: .flare, right: .joined(4)))
        #expect(sides[.pill] == Sides(left: .joined(0), right: .flare))
    }

    @Test func whatIsOnAnotherBarIsNotInTheWay() {
        // A window that floats over the bar of a display above this one, beside the pill's end.
        let bar = snapshot(), pill = Plan.pillFrame(bar, run: Plan.statusRun(bar)!, theme: theme)
        func right(_ other: CGRect) -> Side? { BarPieces(bar, shapes: [], cover: nil, pill: pill, runs: [], widgets: [:], others: [other]).sides[.pill]?.right }
        #expect(right(CGRect(x: pill.maxX + 2, y: -900, width: 40, height: 30)) == .flare)
        #expect(right(CGRect(x: pill.maxX + 2, y: 0, width: 40, height: 30)) == .straight)
    }

    @Test func withoutTheirPieceTheIconsAreLeftAlone() {
        // The last icon ends a point before the pill, and macOS has filled the bar.
        #expect(pieces(theme.withoutBackdrop).sides[.pill] == Sides(left: .straight, right: .flare))
    }

    @Test func theMenusPieceStaysInItsCover() {
        func cover(_ width: CGFloat) -> MenusCover {
            MenusCover(rect: CGRect(x: 0, y: 0, width: width, height: 33), apple: CGRect(x: 10, y: 3, width: 33, height: 27),
                       button: CGRect(x: 146, y: 3, width: 30, height: 27), island: CGRect(x: 4, y: 3, width: 172, height: 27))
        }
        let song: [BarPieces.ID: CGRect] = [.song: CGRect(x: 182, y: 3, width: 120, height: 27)]
        #expect(pieces(theme, cover: cover(436)).sides[.menus]?.right == .flare)
        #expect(pieces(theme, cover: cover(180)).sides[.menus]?.right == .straight)
        // Joined, unless the cover ends before the middle of the gap.
        #expect(pieces(theme, cover: cover(180), widgets: song).sides[.menus]?.right == .joined(3))
        let short = pieces(theme, cover: cover(178), widgets: song).sides
        #expect(short[.menus]?.right == .straight && short[.song]?.left == .straight)
    }
}

/// What to draw while pieces move about, by the time that has passed.
@Suite struct PiecesOnTheirWayTests {
    let display = DisplayInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), barHeight: 33, notch: 645.5 ... 824.5)
    let lasting = 0.42

    /// Desktops at 411, and the song at `song`.
    func pieces(song: CGFloat, width: CGFloat = 100) -> BarPieces {
        BarPieces(BarSnapshot(display: display, focused: true, items: [], menus: nil), shapes: [], cover: nil, pill: nil, runs: [],
                  widgets: [.desktops: CGRect(x: 411, y: 3, width: 86, height: 27), .song: CGRect(x: song, y: 3, width: width, height: 27)])
    }

    @Test func itJoinsOnceItIsThere() {
        var moves = PieceMoves()
        #expect(moves.go(to: pieces(song: 535), at: 10, animated: true, lasting: lasting).arrives == nil)
        let leaves = moves.go(to: pieces(song: 501), at: 11, animated: true, lasting: lasting)
        #expect(leaves.animated && leaves.arrives == 11.42)
        #expect(leaves.sides[.desktops]?.right == .straight && leaves.sides[.song]?.left == .straight)
        let there = moves.go(to: pieces(song: 501), at: 11.42, animated: true, lasting: lasting)
        #expect(there.sides[.desktops]?.right == .joined(2) && there.sides[.song]?.left == .joined(2) && there.arrives == nil)
    }

    @Test func anotherMoveOnTheWayTakesItsOwnTime() {
        var moves = PieceMoves()
        _ = moves.go(to: pieces(song: 535), at: 10, animated: true, lasting: lasting)
        _ = moves.go(to: pieces(song: 501), at: 11, animated: true, lasting: lasting)
        // Back before it was there: it was never joined, and isn't until the second move has had its time.
        #expect(moves.go(to: pieces(song: 535), at: 11.1, animated: true, lasting: lasting).arrives == 11.52)
        #expect(moves.go(to: pieces(song: 535), at: 11.45, animated: false, lasting: lasting).sides[.song]?.left == .flare)
        _ = moves.go(to: pieces(song: 501), at: 11.5, animated: true, lasting: lasting)
        #expect(moves.go(to: pieces(song: 501), at: 11.6, animated: false, lasting: lasting).sides[.song]?.left == .straight)
        #expect(moves.go(to: pieces(song: 501), at: 11.92, animated: false, lasting: lasting).sides[.song]?.left == .joined(2))
    }

    @Test func aFewPointsAreDoneAtOnce() {
        var moves = PieceMoves()
        _ = moves.go(to: pieces(song: 501), at: 10, animated: true, lasting: lasting)
        // As when the clock gets wider with its digits: the real icons jump along too.
        let wider = moves.go(to: pieces(song: 501, width: 107), at: 11, animated: true, lasting: lasting)
        #expect(!wider.animated && wider.still && wider.arrives == nil && wider.sides[.song]?.left == .joined(2))
        // But not in the middle of a move, which would end there.
        _ = moves.go(to: pieces(song: 535, width: 107), at: 12, animated: true, lasting: lasting)
        #expect(moves.go(to: pieces(song: 535), at: 12.1, animated: true, lasting: lasting).animated)
    }

    @Test func withReduceMotionEverythingIsThereAtOnce() {
        var moves = PieceMoves()
        _ = moves.go(to: pieces(song: 535), at: 10, animated: true, lasting: 0)
        let there = moves.go(to: pieces(song: 501), at: 11, animated: true, lasting: 0)
        #expect(there.arrives == nil && there.sides[.song]?.left == .joined(2))
    }
}
