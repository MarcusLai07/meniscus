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
        #expect(tray(row).map(\.kind) == [.calls, .mail, .agents, .system, .weather, .tools])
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
        #expect(tiles == [TrayTile(.agents, live: 146), TrayTile(.mail), TrayTile(.calls)])
        #expect(Tray.tiles([.mail], live: [.calls: 122]) == [TrayTile(.mail)])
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
        #expect(tiles == [TrayTile(.mail, live: 120), TrayTile(.system, wide: 162)])
        #expect(Tray.tiles([.system], live: [.system: 104], wide: [.system: 162]) == [TrayTile(.system, live: 104)])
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
