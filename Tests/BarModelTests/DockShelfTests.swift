import BarModel
import CoreGraphics
import Testing

/// The laptop's display: 1470 wide, so 1446 of room between the margins.
private let laptop = DisplayInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), barHeight: 33)
private let both = Shelf(left: [.desktops(3)], right: [.music], tube: false)

struct DockShelfTests {
    @Test func withNothingAtTheDockItIsTheDockAsBefore() {
        let row = Dock.row(tiles: 16, size: 48, on: laptop, shelf: .none)
        #expect(row.dock == Dock.layout(tiles: 16, size: 48, on: laptop))
        #expect(row.pieces.isEmpty)
        #expect(row.tube == nil)
        #expect(row.span == row.dock.capsule)
    }

    @Test func widgetsStandBesideTheDockAtItsHeightAndTheRowIsCentred() {
        let row = Dock.row(tiles: 16, size: 48, on: laptop, shelf: both)
        // 204 + 12 + 908 + 12 + 280 = 1416, from x 27.
        #expect(row.dock.icon == 48)
        #expect(row.pieces.map(\.frame) == [CGRect(x: 27, y: 878, width: 204, height: 68), CGRect(x: 1163, y: 878, width: 280, height: 68)])
        #expect(row.pieces.map(\.widget) == [.desktops(3), .music])
        #expect(row.pieces.allSatisfy { !$0.small })
        #expect(row.dock.capsule == CGRect(x: 243, y: 878, width: 908, height: 68))
        #expect(row.span == CGRect(x: 27, y: 878, width: 1416, height: 68))
    }

    @Test func theTubeLiftsTheRowAndRunsBeneathAllOfIt() {
        let row = Dock.row(tiles: 16, size: 48, on: laptop, shelf: Shelf(left: [.desktops(3)], right: [.music], tube: true))
        #expect(row.dock.capsule.minY == 842)
        #expect(row.pieces.allSatisfy { $0.frame.minY == 842 })
        #expect(row.tube == CGRect(x: 27, y: 920, width: 1416, height: 28))
        // Windows stop 122 pt above the edge.
        let usable = Dock.clear(CGRect(x: 0, y: 33, width: 1470, height: 923), of: row.dock)
        #expect(laptop.frame.maxY - usable.maxY == 122)
    }

    @Test func theTubeAloneIsAsWideAsTheDock() {
        let row = Dock.row(tiles: 16, size: 48, on: laptop, shelf: Shelf(left: [], right: [], tube: true))
        #expect(row.tube == CGRect(x: row.dock.capsule.minX, y: 920, width: 908, height: 28))
    }

    @Test func musicGivesWayFirstThenTheDesktopsAndOnlyThenTheIcons() {
        // 17 tiles: 964 wide, and 1472 with both whole.
        let music = Dock.row(tiles: 17, size: 48, on: laptop, shelf: both)
        #expect(music.dock.icon == 48)
        #expect(music.pieces.map(\.small) == [false, true])
        #expect(music.pieces[1].frame.size == CGSize(width: 68, height: 68))
        // 21 tiles: 1188, which fits only with the desktops small too: 1188 + 108 + 68 + 24.
        let desktops = Dock.row(tiles: 21, size: 48, on: laptop, shelf: both)
        #expect(desktops.dock.icon == 48)
        #expect(desktops.pieces.map(\.small) == [true, true])
        #expect(desktops.pieces[0].frame.width == 108)
        let icons = Dock.row(tiles: 26, size: 48, on: laptop, shelf: both)
        #expect(icons.dock.icon < 48)
        #expect(icons.dock.overflow == 0)
        #expect(icons.span.width <= 1446)
        #expect(Dock.row(tiles: 26, size: icons.dock.icon + 1, on: laptop, shelf: both).dock.icon == icons.dock.icon)
    }

    @Test func manyAppsStillScrollAndTheWidgetsKeepTheirPlace() {
        let row = Dock.row(tiles: 80, size: 48, on: laptop, shelf: both)
        #expect(row.dock.icon == 28)
        #expect(row.dock.overflow > 0)
        #expect(row.span.minX == 12)
        #expect(row.span.width == 1446)
        #expect(row.pieces.count == 2)
    }

    @Test func twoOnOneSideGoNearestTheDockFirst() {
        let row = Dock.row(tiles: 10, size: 48, on: laptop, shelf: Shelf(left: [], right: [.desktops(2), .music], tube: false))
        #expect(row.pieces.map(\.widget) == [.desktops(2), .music])
        #expect(row.pieces[0].frame.minX == row.dock.capsule.maxX + 12)
        #expect(row.pieces[1].frame.minX == row.pieces[0].frame.maxX + 12)
        let left = Dock.row(tiles: 10, size: 48, on: laptop, shelf: Shelf(left: [.desktops(2), .music], right: [], tube: false))
        // From left to right: the outer one first.
        #expect(left.pieces.map(\.widget) == [.music, .desktops(2)])
        #expect(left.pieces[1].frame.maxX == left.dock.capsule.minX - 12)
        #expect(left.pieces[0].frame.maxX == left.pieces[1].frame.minX - 12)
    }

    @Test func aDisplayWithNoDesktopsReadHasNoDesktopsPiece() {
        let row = Dock.row(tiles: 10, size: 48, on: laptop, shelf: Shelf(left: [.desktops(0)], right: [], tube: false))
        #expect(row.pieces.isEmpty)
        #expect(row.dock == Dock.layout(tiles: 10, size: 48, on: laptop))
    }

    @Test func everythingFollowsTheDocksSize() {
        let row = Dock.row(tiles: 10, size: 36, on: laptop, shelf: both)
        #expect(row.pieces.allSatisfy { $0.frame.height == row.dock.capsule.height })
        #expect(row.pieces[1].frame.width == 210)
        #expect(row.pieces[1].frame.minX == row.dock.capsule.maxX + 9)
    }

    /// Found in review: desktops too many to fit even as dots left the dock a negative width.
    @Test func theDockKeepsRoomForAnIconHoweverManyDesktopsThereAre() {
        let narrow = DisplayInfo(id: 2, frame: CGRect(x: 0, y: 0, width: 800, height: 600), barHeight: 24)
        let row = Dock.row(tiles: 10, size: 48, on: narrow, shelf: Shelf(left: [.desktops(60)], right: [.music], tube: false))
        #expect(row.dock.capsule.width >= row.dock.icon + row.dock.capsule.height - row.dock.icon)
        #expect(row.dock.capsule.width > 0)
    }
}
