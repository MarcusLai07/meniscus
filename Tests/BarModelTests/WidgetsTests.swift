import CoreGraphics
import Testing
@testable import BarModel

@Suite struct WidgetsTests {
    private let laptop = DisplayInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), barHeight: 33)

    private func row(_ tray: [TrayTile], tiles: Int = 10, desktops: Int = 3) -> DockRow {
        Dock.row(tiles: tiles, size: 48, on: laptop, shelf: Shelf(left: [.desktops(desktops)], right: [.tray(tray), .music], tube: false))
    }
    private func tray(_ row: DockRow) -> [TrayTile] {
        for piece in row.pieces { if case let .tray(tiles) = piece.widget { return tiles } }
        return []
    }
    private let six: [WidgetKind] = [.mail, .calls, .agents, .system, .weather, .tools]

    @Test func sixTilesFitBesideTenIconsWithTheWholeSong() {
        let row = row(Tray.tiles(six, live: [:]))
        #expect(row.dock.icon == 48)
        #expect(tray(row).count == 6)
        #expect(row.pieces.allSatisfy { !$0.small })
        #expect(row.span.minX >= 12 && row.span.maxX <= 1458)
    }

    @Test func theSongGivesWayToALiveTile() {
        let row = row(Tray.tiles(six, live: [.calls: 122]))
        #expect(row.dock.icon == 48)
        #expect(tray(row).map(\.kind) == six)
        #expect(row.pieces.first { $0.widget == .music }?.small == true)
    }

    @Test func theTrayLosesTilesBeforeTheIconsShrink() {
        let full = row(Tray.tiles(WidgetKind.allCases, live: [:]), tiles: 14)
        #expect(full.dock.icon == 48)
        #expect((1 ..< 10).contains(tray(full).count))
        #expect(tray(full).first?.kind == .mail)
        // The live one stays whatever goes.
        let crowded = row(Tray.tiles(WidgetKind.allCases, live: [.agents: 146]), tiles: 24)
        #expect(crowded.dock.icon < 48)
        #expect(tray(crowded).map(\.kind) == [.agents])
        #expect(crowded.dock.overflow == 0 || crowded.dock.icon == 28)
    }

    @Test func onlyTheMostUrgentOpens() {
        let tiles = Tray.tiles([.mail, .calls, .agents], live: [.mail: 158, .agents: 146, .calls: 122])
        #expect(tiles == [TrayTile(.mail), TrayTile(.calls), TrayTile(.agents, live: 146)], "where it stands: nothing changes places")
        #expect(Tray.tiles([.mail], live: [.calls: 122]) == [TrayTile(.mail)])
        // A call goes on by itself, and a reminder that has come due waits.
        let waits = Tray.tiles([.reminders, .calls, .agents], live: [.reminders: 130, .calls: 122], waiting: [.reminders])
        #expect(waits.map(\.live) == [130, nil, nil])
        #expect(Tray.tiles([.reminders, .agents], live: [.reminders: 130, .agents: 146], waiting: [.reminders, .agents]).map(\.live) == [nil, 146])
    }

    /// The whole row jumped sideways each time a question came or went (2026-12-25).
    @Test func aTileThatOpensUpLeavesTheAppsWhereTheyAre() {
        for side in [ShelfSide.left, .right] {
            func row(_ live: [WidgetKind: CGFloat], tiles: Int = 10) -> DockRow {
                let choice = ShelfChoice(music: .right, tray: Tray.tiles([.weather, .agents, .mail], live: live), traySide: side)
                return Dock.row(tiles: tiles, size: 48, on: laptop, shelf: choice.shelf(on: laptop.id, main: laptop.id, desktops: 0))
            }
            func at(_ row: DockRow, _ kind: WidgetKind) -> CGRect {
                let piece = row.pieces.first { if case .tray = $0.widget { true } else { false } }!, tiles = tray(row)
                return Tray.frames(tiles, icon: 48)[tiles.firstIndex { $0.kind == kind }!].offsetBy(dx: piece.frame.minX, dy: 0)
            }
            let quiet = row([:]), open = row([.agents: 146])
            #expect(open.dock == quiet.dock)
            #expect(open.span.width == quiet.span.width + 98)
            // What is between it and the apps stays too; it opens away from them.
            let (near, far): (WidgetKind, WidgetKind) = side == .left ? (.mail, .weather) : (.weather, .mail)
            #expect(at(open, near) == at(quiet, near))
            #expect(at(open, far).minX == at(quiet, far).minX + (side == .left ? -98 : 98))
            // With too little room at its side, the row moves as far as it must and no farther.
            let (full, crowded) = (row([:], tiles: 15), row([.agents: 146], tiles: 15))
            #expect(crowded.span.minX >= 12 && crowded.span.maxX <= 1458)
            #expect(crowded.dock.icon == full.dock.icon)
            #expect(side == .left ? crowded.span.minX == 12 : crowded.span.maxX == 1458)
        }
    }

    @Test func aTileIsWhereThePieceSaysItIs() {
        let tiles = [TrayTile(.calls, live: 120), TrayTile(.mail)]
        let frames = Tray.frames(tiles, icon: 48)
        #expect(frames == [CGRect(x: 10, y: 10, width: 120, height: 48), CGRect(x: 138, y: 10, width: 48, height: 48)])
        #expect(Tray.width(tiles, icon: 48) == 196)
        #expect(Tray.frames(tiles, icon: 24)[0].width == 60)
    }

    @Test func theTrayIsNextToTheDockOnEitherSide() {
        for side in [ShelfSide.left, .right] {
            let choice = ShelfChoice(desktops: side, music: side, tray: [TrayTile(.system)], traySide: side)
            let row = Dock.row(tiles: 4, size: 48, on: laptop, shelf: choice.shelf(on: laptop.id, main: laptop.id, desktops: 3))
            let dock = row.dock.capsule.midX
            let nearest = row.pieces.min { abs($0.frame.midX - dock) < abs($1.frame.midX - dock) }
            #expect(row.pieces.count == 3 && nearest?.widget == .tray([TrayTile(.system)]))
        }
    }

    @Test func aWideTileGetsNarrowBeforeATileGoes() {
        let wide = TrayTile(.system, wide: 162)
        #expect(abs(Tray.width([wide], icon: 48) - 182) < 0.01)
        #expect(ShelfWidget.tray([wide, TrayTile(.tools)]).fewer == .tray([TrayTile(.system), TrayTile(.tools)]))
        #expect(ShelfWidget.tray([wide]).fewer == .tray([TrayTile(.system)]))
        #expect(ShelfWidget.tray([TrayTile(.system)]).fewer == nil)
        // Something to say is more than figures.
        let tiles = Tray.tiles([.system, .mail], live: [.mail: 120], wide: [.system: 162])
        #expect(tiles == [TrayTile(.system, wide: 162), TrayTile(.mail, live: 120)])
        let both = Tray.tiles([.system], live: [.system: 104], wide: [.system: 162])
        #expect(abs(Tray.width(both, icon: 48) - 124) < 0.01)
    }

    @Test func anEmptyTrayIsNoPiece() {
        #expect(!row([]).pieces.contains { if case .tray = $0.widget { true } else { false } })
    }

    @Test func aStoredOrderKeepsUnknownOnesOutAndNewOnesLast() {
        let order = Tray.order(stored: ["tools", "teapot", "mail", "tools"])
        #expect(order.prefix(2) == [.tools, .mail])
        #expect(order.count == WidgetKind.allCases.count)
    }
}
