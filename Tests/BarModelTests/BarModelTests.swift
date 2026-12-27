// Tests for the pure model, using the two displays and the item positions measured in
// research 005 and 006. Third-party owners are placeholders.

import CoreGraphics
import Foundation
import Testing
@testable import BarModel

let external = DisplayInfo(id: 2, frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), barHeight: 30)
let builtIn = DisplayInfo(id: 1, frame: CGRect(x: -1470, y: 163, width: 1470, height: 956), barHeight: 33,
                          notch: -824.5 ... -645.5)
let displays = [external, builtIn]

let agent = "com.apple.MenuBarAgent"
func apple(_ name: String, _ x: CGFloat, _ width: CGFloat, on display: DisplayInfo = external) -> RawItem {
    RawItem(owner: agent, pid: 749, identifier: "com.apple.menuextra.\(name)",
            frame: CGRect(x: x, y: display.frame.minY, width: width, height: display.barHeight))
}
func other(_ owner: String, _ x: CGFloat, _ width: CGFloat, id: String? = nil, on display: DisplayInfo = external) -> RawItem {
    RawItem(owner: owner, pid: 100, identifier: id,
            frame: CGRect(x: x, y: display.frame.minY + 2, width: width, height: 24))
}

/// The external bar as `observe` read it: three Apple items and some others to their left.
let externalBar: [RawItem] = [
    other("com.example.far", 1877, 36),
    other("com.example.vpn", 2267, 36, id: "vpnItem"),
    other("com.example.tool", 2301, 34),
    apple("battery", 2342, 26),
    apple("controlcenter", 2384, 26),
    apple("clock", 2426, 114),
]

extension Item {
    func moved(by dx: CGFloat) -> Item {
        var copy = self
        copy.frame.origin.x += dx
        return copy
    }
}

func snapshots(_ raw: [RawItem], menus: [CGRect] = [],
               remembered: [UInt32: MenuSpans] = [:]) -> [BarSnapshot] {
    let ids = Identity.assign(raw, displays: displays)
    return Layout.snapshots(items: Array(zip(ids, raw)).map { (id: $0.0, raw: $0.1) }, menus: menus,
                            displays: displays, remembered: remembered)
}

@Suite struct IslandTests {
    /// Around the notch of the built-in display, from front to back as the window server lists them.
    @Test func theCoversGoUnderTheLowestIslandOnTheirBar() {
        let bar = BarSnapshot(display: builtIn, focused: true, items: [], menus: nil)
        let high = FloatingIsland(window: 7, frame: CGRect(x: -900, y: 163, width: 100, height: 32), covered: true), low = FloatingIsland(window: 5, frame: CGRect(x: -869, y: 163, width: 267, height: 32))
        let elsewhere = FloatingIsland(window: 3, frame: CGRect(x: 1100, y: 0, width: 267, height: 30), covered: true)
        #expect(Layout.island([high, low, elsewhere], on: bar)?.window == 5)
        // Whichever is hidden, all of ours go under the lowest.
        #expect(Layout.island([high, low, elsewhere], on: bar)?.covered == true)
        #expect(Layout.island([low, elsewhere], on: bar)?.covered == false)
        #expect(Layout.island([elsewhere], on: bar) == nil)
    }

    /// Before macOS 27 each app draws its icon in a window of its own, at that level too. A cover that went under it would show what is hidden.
    @Test func anIconIsNoIsland() {
        let bar = snapshots(externalBar)[0], icon = bar.items[1].frame
        #expect(Layout.island([FloatingIsland(window: 9, frame: CGRect(x: icon.minX, y: 0, width: icon.width, height: 30), covered: true)], on: bar) == nil)
        #expect(Layout.island([FloatingIsland(window: 9, frame: icon.insetBy(dx: -20, dy: 0))], on: bar) != nil)
    }
}

@Suite struct IdentityTests {
    @Test func usesTheIdentifierWhenThereIsOne() {
        let ids = Identity.assign(externalBar, displays: displays)
        #expect(ids[1] == ItemID(owner: "com.example.vpn", key: "vpnItem"))
        #expect(ids[5] == ItemID(owner: agent, key: "com.apple.menuextra.clock"))
    }

    @Test func countsUnnamedItemsOfOneOwnerFromTheLeft() {
        let raw = [other("com.example.a", 2000, 30), other("com.example.a", 1900, 30)]
        let ids = Identity.assign(raw, displays: displays)
        #expect(ids == [ItemID(owner: "com.example.a", key: "#1"), ItemID(owner: "com.example.a", key: "#0")])
    }

    @Test func countsInBarOrderAcrossDisplays() {
        // One item read on the built-in 300 pt from its edge, one on the external 100 pt from
        // its edge: the first is further left in bar order.
        let raw = [other("com.example.a", 2460, 30), other("com.example.a", -300, 30, on: builtIn)]
        let ids = Identity.assign(raw, displays: displays)
        #expect(ids.map(\.key) == ["#1", "#0"])
    }

    @Test func recognisesApplesItemsAndTheOverflowIndicator() {
        #expect(Identity.kind(of: ItemID(owner: agent, key: "com.apple.menuextra.battery")) == .battery)
        #expect(Identity.kind(of: ItemID(owner: agent, key: "menu-bar-overflow-indicator")) == .overflow(expanded: false))
        #expect(Identity.kind(of: ItemID(owner: agent, key: "menu-bar-overflow-indicator-expanded")) == .overflow(expanded: true))
        #expect(Identity.kind(of: ItemID(owner: "com.example.a", key: "com.apple.menuextra.clock")) == .thirdParty)
    }
}

@Suite struct LayoutTests {
    @Test func readsTheFocusedDisplayAndInfersTheOther() throws {
        let bars = snapshots(externalBar)
        let ext = try #require(bars.first { $0.display.id == external.id })
        let built = try #require(bars.first { $0.display.id == builtIn.id })
        #expect(ext.focused && !built.focused)
        #expect(ext.items.allSatisfy { $0.source == .read })

        // Same distance from the right edge (005 A).
        let clock = try #require(built.item(.clock))
        #expect(clock.source == .inferred)
        #expect(clock.frame.maxX == builtIn.frame.maxX - (2560 - 2540))
        #expect(clock.frame.midY == builtIn.frame.minY + builtIn.barHeight / 2)
    }

    @Test func dropsInferredItemsThatWouldSitInTheNotch() throws {
        let built = try #require(snapshots(externalBar).first { $0.display.id == builtIn.id })
        // 683 pt from the right edge lands at x -683, left of the notch's right edge.
        #expect(!built.items.contains { $0.id.owner == "com.example.far" })
        #expect(built.items.contains { $0.id.owner == "com.example.vpn" })
    }

    @Test func picksTheDisplayHoldingMostItems() throws {
        // 005 A: with focus on the built-in, most items moved there and two stayed behind.
        var raw = externalBar.suffix(3).map { item -> RawItem in
            var moved = item
            moved.frame.origin.x -= 2560
            moved.frame.origin.y = builtIn.frame.minY
            return moved
        }
        raw += [other("com.example.vpn", 2267, 36, id: "vpnItem"), other("com.example.tool", 2301, 34)]
        let bars = snapshots(raw)
        let built = try #require(bars.first { $0.display.id == builtIn.id })
        #expect(built.focused)
        #expect(built.item(.clock)?.source == .read)
        #expect(built.items.first { $0.id.key == "vpnItem" }?.source == .inferred)
    }

    @Test func carriesTheMenusFromTheLeftEdgeAndStopsAtTheNotch() throws {
        let short = snapshots(externalBar, menus: [CGRect(x: 10, y: 0, width: 34, height: 30),
                                                   CGRect(x: 584, y: 0, width: 49, height: 30)])
        #expect(short.first { $0.display.id == external.id }?.menus == 10...633)
        #expect(short.first { $0.display.id == builtIn.id }?.menus == -1460 ... -837)

        let long = snapshots(externalBar, menus: [CGRect(x: 10, y: 0, width: 890, height: 30)])
        #expect(long.first { $0.display.id == builtIn.id }?.menus == -1460 ... -824.5)
    }

    @Test func keepsTheMenusLastReadOnABarWithoutFocus() throws {
        // Each bar shows the app last active on its own display: the built-in keeps the menus
        // read there, while the external's read menus win on the external.
        let bars = snapshots(externalBar, menus: [CGRect(x: 10, y: 0, width: 623, height: 30)],
                             remembered: [builtIn.id: MenuSpans(all: -1460 ... -1100, app: -1427 ... -1100),
                                          external.id: MenuSpans(all: 10...300, app: nil)])
        let built = try #require(bars.first { $0.display.id == builtIn.id })
        #expect(built.menus == -1460 ... -1100 && built.appMenus == -1427 ... -1100 && built.menusSource == .read)
        #expect(bars.first { $0.display.id == external.id }?.menus == 10...633)
    }

    @Test func splitsTheAppleMenuFromTheAppsOwnTitles() throws {
        let bars = snapshots(externalBar, menus: testAppMenus)
        let ext = try #require(bars.first { $0.display.id == external.id })
        #expect(ext.menus == 10...265 && ext.appMenus == 43...265 && ext.menusSource == .read)
        // Carried to the built-in, which was never read there.
        let built = try #require(bars.first { $0.display.id == builtIn.id })
        #expect(built.appMenus == -1427 ... -1205 && built.menusSource == .inferred)
    }
}

/// The test app's titles from 007 A on the external: Apple, lab, File, Edit, View, Help.
let testAppMenus = [(10.0, 44.0), (43, 84), (83, 125), (124, 168), (167, 217), (216, 265)]
    .map { CGRect(x: $0.0, y: 0, width: $0.1 - $0.0, height: 30) }

@Suite struct PlanTests {
    func ext(_ raw: [RawItem]) -> BarSnapshot { snapshots(raw).first { $0.display.id == external.id }! }

    @Test func thePillCoversBatteryControlCenterAndClock() throws {
        let bar = ext(externalBar)
        let run = try #require(Plan.statusRun(bar))
        #expect(run.items.map(\.kind) == [.battery, .controlCenter, .clock])
        #expect(run.left?.id.owner == "com.example.tool")
    }

    @Test func anotherItemBetweenThemBreaksTheRun() throws {
        var raw = externalBar
        raw.append(other("com.example.between", 2372, 10))
        let run = try #require(Plan.statusRun(ext(raw)))
        #expect(run.items.map(\.kind) == [.controlCenter, .clock])
        #expect(run.left?.id.owner == "com.example.between")
    }

    @Test func thePillStaysOffItsNeighbour() throws {
        let bar = ext(externalBar)
        let run = try #require(Plan.statusRun(bar))
        var theme = Theme.classic
        theme.padding = 10
        let pill = Plan.pillFrame(bar, run: run, theme: theme)
        #expect(pill.minX == 2336) // the neighbour ends at 2335
        #expect(pill.maxX == 2550)
        #expect(pill.minY == theme.inset && pill.height == 30 - 2 * theme.inset)
    }

    @Test func groupsSplitAtWideGapsAndKeepClearOfThePill() throws {
        let bar = ext(externalBar)
        let theme = Theme.classic
        let pill = Plan.pillFrame(bar, run: Plan.statusRun(bar)!, theme: theme)
        let shapes = Plan.backdrop(bar, theme: theme, pill: pill)
        #expect(shapes.map(\.id) == ["items-0", "items-1"])
        // A strip is the bar's own fill, and nothing on it.
        #expect(Plan.backdrop(bar, theme: .strip, pill: pill).map(\.id) == ["bar"])
        let near = try #require(shapes.first { $0.id == "items-0" })
        #expect(near.rect.minX == 2267 - theme.padding)
        #expect(near.rect.maxX <= pill.minX - theme.gap)
        #expect(shapes.first { $0.id == "items-1" }?.rect.minX == 1877 - theme.padding)
    }

    @Test func itemsThatTouchShareAShape() {
        let items = [100.0, 118.0, 160.0].enumerated().map { index, x in
            Item(id: ItemID(owner: "com.example.\(index)", key: "#0"), pid: 1, title: "",
                 frame: CGRect(x: x, y: 0, width: 20, height: 24), source: .read, kind: .thirdParty)
        }
        // 100–120 and 118–138 overlap; 160 is 22 pt further on, inside the 24 pt gap.
        #expect(Plan.groups(items.map(\.frame)) == [100...180])
        #expect(Plan.groups((items.prefix(2) + [items[2].moved(by: 10)]).map(\.frame)) == [100...138, 170...190])
    }

    @Test func theCoverIsPlainBarUpToTheFirstItem() throws {
        let bar = try #require(snapshots(externalBar, menus: testAppMenus).first { $0.display.id == external.id })
        let theme = Theme.strip
        let cover = try #require(Plan.menusCover(bar, theme: theme))
        // From the bar's edge to the first item's shape, the bar's whole height.
        #expect(cover.rect == CGRect(x: 0, y: 0, width: 1877 - theme.padding - theme.gap, height: 30))
        #expect(cover.button == CGRect(x: 43, y: theme.inset, width: Plan.menusButtonWidth, height: 30 - 2 * theme.inset))
        #expect(cover.island == nil)
        // Without a filled bar, one piece from the logo to the button, in place of the menus' shape.
        #expect(Plan.menusCover(bar, theme: .classic)?.island == CGRect(x: theme.gap, y: theme.inset, width: 43 + Plan.menusButtonWidth - theme.gap, height: 30 - 2 * theme.inset))
        #expect(cover.apple.minX == 10 && cover.apple.maxX == 43)
        #expect(!Plan.backdrop(bar, theme: theme, pill: nil, cover: cover.rect).contains { $0.role == .menus })
    }

    @Test func theFirstTitlesStayWhereTheRealOnesAre() throws {
        let names = ["Apple", "Example", "File", "Edit", "View"], frames = [(10, 33), (43, 70), (112, 40), (151, 42), (192, 50)]
            .map { CGRect(x: $0.0, y: 0, width: $0.1, height: 30) }
        func cover(_ raw: [RawItem], _ theme: Theme) -> MenusCover? {
            let ids = Identity.assign(raw, displays: displays)
            let bars = Layout.snapshots(items: zip(ids, raw).map { (id: $0, raw: $1) }, menus: frames, names: names, displays: displays)
            // Another bar's app has other titles.
            #expect(bars.first { $0.display.id == builtIn.id }?.titles.isEmpty == true)
            return bars.first { $0.display.id == external.id }.flatMap { Plan.menusCover($0, theme: theme) }
        }
        for theme in [Theme.strip, .classic] {
            let cover = try #require(cover(externalBar, theme))
            #expect(cover.titles == [BarTitle(name: "Example", span: 43...113), BarTitle(name: "File", span: 112...152)])
            #expect(cover.button?.minX == 152)
        }
        // With an item close by there is only room for the name.
        #expect(cover([other("com.example.near", 170, 30)] + externalBar, .strip)?.titles.map(\.name) == ["Example"])
    }

    @Test func whereTheRealTitlesShowOnlyTheLogoIsDrawn() throws {
        let bar = try #require(snapshots(externalBar, menus: testAppMenus).first { $0.display.id == external.id })
        let cover = try #require(Plan.appleCover(bar, theme: .classic))
        #expect(cover.rect == CGRect(x: 10, y: 0, width: 33, height: 30))
        // On the piece the real titles have.
        #expect(cover.island == Plan.backdrop(bar, theme: .classic, pill: nil).first { $0.role == .menus }?.rect)
        #expect(cover.button == nil && cover.titles.isEmpty)
        #expect(Arrange.menusEnd(bar, cover: cover, theme: .classic) == 265 + Theme.classic.padding)
    }

    @Test func whereTheRealBarLandsItsStandInStepsAside() {
        // On the desktop that shows, the bar itself is there; on the others its stand-in waits for the next slide.
        #expect(Landing(here: [false, true, false]) == Landing(shows: [true, false, true], needsOne: false))
        // A desktop seen for the first time gets one.
        #expect(Landing(here: []) == Landing(shows: [], needsOne: true))
        #expect(Landing(here: [false, false]) == Landing(shows: [true, true], needsOne: true))
        // macOS puts the windows of a desktop that is removed on another, which has its own already.
        #expect(Landing(here: [true, true, false]) == Landing(shows: [false, nil, true], needsOne: false))
        // Where the bar comes and goes by itself, as over a full-screen app, none is made, and one that ended up there goes.
        #expect(Landing(here: [false, false], stays: false) == Landing(shows: [true, true], needsOne: false))
        #expect(Landing(here: [false, true], stays: false) == Landing(shows: [true, nil], needsOne: false))
        // The window list knows at the landing. macOS says it 50 ms later, and the bar was drawn twice until then (seen live
        // 2026-12-17). Only where the list has none of them here, what macOS says is waited for.
        #expect(Landing(here: [false, true], said: [true, false]) == Landing(shows: [true, false], needsOne: false))
        #expect(Landing(here: [false, false], said: [true, false]) == nil)
        #expect(Landing(here: [false, false], said: [false, false]) == Landing(shows: [true, true], needsOne: true))
    }

    @Test func aCoverKnowsWhereWordsShineThroughIt() throws {
        // The words start 10.5 points into their titles; past the last of them there is nothing to take back, however far the
        // cover goes on (seen live 2026-12-17: it did, and the cover was a dark slab).
        let names = ["Apple", "Example", "File"], frames = [(10, 33), (43, 70), (112, 40)].map { CGRect(x: $0.0, y: 0, width: $0.1, height: 30) }
        let ids = Identity.assign(externalBar, displays: displays)
        let bars = Layout.snapshots(items: zip(ids, externalBar).map { (id: $0, raw: $1) }, menus: frames, names: names, displays: displays)
        let bar = try #require(bars.first { $0.display.id == external.id })
        let cover = try #require(Plan.menusCover(bar, theme: .classic, showing: 0, reach: 600))
        #expect(cover.rect.maxX == 600)
        #expect(cover.haze.map(\.span) == [20.5 ... 32.5, 53.5 ... 102.5, 122.5 ... 141.5])
        // The logo and the app's bold name are whiter than a plain title.
        #expect(cover.haze[0].share > cover.haze[1].share && cover.haze[1].share > cover.haze[2].share)
        #expect(try #require(Plan.appleCover(bar, theme: .classic)).haze == [cover.haze[0]])
        // macOS draws a bar without focus at 60% (research 009 A).
        #expect(cover.haze[0].seen(focused: true) == cover.haze[0])
        #expect(abs(cover.haze[0].seen(focused: false).share - 0.6 * cover.haze[0].share) < 0.001 && cover.haze[0].seen(focused: false).span == cover.haze[0].span)
        // Titles whose names aren't known are one row of words.
        let nameless = try #require(snapshots(externalBar, menus: testAppMenus).first { $0.display.id == external.id })
        #expect(Plan.menusCover(nameless, theme: .classic)?.haze.map(\.span) == [20.5 ... 32.5, 53.5 ... 254.5])
    }

    @Test func withoutABarFillTheCoverIsAsLongAsTheTitles() throws {
        let bars = snapshots(externalBar, menus: testAppMenus)
        let theme = Theme.classic
        let ext = try #require(bars.first { $0.display.id == external.id })
        let cover = try #require(Plan.menusCover(ext, theme: theme))
        #expect(cover.rect == CGRect(x: 0, y: 0, width: 265 + theme.padding, height: 30))
        // The piece is only as long as what is on it, and widgets may sit on the rest.
        #expect(cover.island?.maxX == cover.button?.maxX && cover.button?.maxX == 43 + Plan.menusButtonWidth)
        // It goes on to where longer menus ended before, and no further than the first item.
        #expect(Plan.menusCover(ext, theme: theme, reach: 500)?.rect.maxX == 500)
        #expect(Plan.menusCover(ext, theme: theme, reach: 100)?.rect.maxX == 265 + theme.padding)
        #expect(try #require(Plan.menusCover(ext, theme: theme, reach: 9000)).rect.maxX < #require(ext.items.first).frame.minX)
        // Not where the titles were only carried over from another bar.
        let built = try #require(bars.first { $0.display.id == builtIn.id })
        #expect(Plan.menusCover(built, theme: theme) == nil)
        #expect(Plan.menusCover(built, theme: .strip) != nil)
    }

    @Test func theCoverStopsAtTheNotchAndBeforeExpandedOverflow() throws {
        let titles = [(-1460.0, -1426.0), (-1427, -1300), (-1301, -900)]
            .map { CGRect(x: $0.0, y: builtIn.frame.minY, width: $0.1 - $0.0, height: 33) }
        func built(_ raw: [RawItem]) -> BarSnapshot {
            snapshots(raw, menus: titles).first { $0.display.id == builtIn.id }!
        }
        let rightOfNotch = [apple("battery", -150, 26, on: builtIn), apple("clock", -100, 90, on: builtIn)]
        let plain = try #require(Plan.menusCover(built(rightOfNotch), theme: .strip))
        #expect(plain.rect.minX == builtIn.frame.minX && plain.rect.maxX == -825)
        // Expanded overflow draws hidden items left of the notch (006 D): the cover steps back.
        let revealed = rightOfNotch + [other("com.example.hidden", -1000, 30, on: builtIn)]
        let theme = Theme.strip
        #expect(Plan.menusCover(built(revealed), theme: theme)?.rect.maxX == -1000 - theme.padding - theme.gap)
        #expect(Plan.menusCover(built(revealed), theme: .classic)?.rect.maxX == -1000 - Theme.classic.padding - Theme.classic.gap)
    }

    @Test func noCoverWithoutTheAppsOwnTitles() throws {
        let bar = try #require(snapshots(externalBar, menus: Array(testAppMenus.prefix(1))).first { $0.display.id == external.id })
        #expect(bar.appMenus == nil)
        #expect(Plan.menusCover(bar, theme: .strip) == nil)
    }

    @Test func theMenusShapeStopsBeforeTheNotch() throws {
        let built = snapshots(externalBar, menus: [CGRect(x: 10, y: 0, width: 890, height: 30)])
            .first { $0.display.id == builtIn.id }!
        let menus = try #require(Plan.backdrop(built, theme: .classic, pill: nil).first { $0.role == .menus })
        #expect(menus.rect.maxX == -824.5 - Theme.classic.gap)
    }
}

@Suite struct ArrangeTests {
    let bar = snapshots(externalBar).first { $0.display.id == external.id }!
    func id(_ owner: String) -> ItemID { bar.items.first { $0.id.owner == owner }!.id }
    var battery: ItemID { bar.item(.battery)!.id }

    @Test func everythingButThePillAndTheOverflowIndicatorCanBeHidden() {
        let overflow = Item(id: ItemID(owner: agent, key: "menu-bar-overflow-indicator"), pid: 1, title: "",
                            frame: .zero, source: .read, kind: .overflow(expanded: false))
        #expect(Wishes.canHide(bar.items.first { $0.id.owner == "com.example.vpn" }!))
        #expect(!Wishes.canHide(bar.item(.battery)!))
        #expect(!Wishes.canHide(overflow))
        let wifi = Item(id: ItemID(owner: agent, key: "com.apple.menuextra.wifi"), pid: 1, title: "Wi-Fi",
                        frame: .zero, source: .read, kind: .apple("wifi"))
        #expect(Wishes.canHide(wifi))
    }

    @Test func wishesSurviveASaveAndLoad() throws {
        let wishes = Wishes(hidden: [id("com.example.vpn"), id("com.example.tool")])
        let data = try JSONEncoder().encode(wishes)
        #expect(try JSONDecoder().decode(Wishes.self, from: data) == wishes)
    }

    @Test func neighboursShareOneCoverAndThePillsItemsAreIgnored() throws {
        let wishes = Wishes(hidden: [id("com.example.vpn"), id("com.example.tool"), battery])
        let runs = Arrange.hiddenRuns(bar, wishes: wishes, theme: .strip)
        let run = try #require(runs.first)
        #expect(runs.count == 1)
        #expect(run.items.map(\.id.owner) == ["com.example.vpn", "com.example.tool"])
        // A little more at the end where the bar is empty, and the arrow at the other.
        let padding = Theme.strip.padding
        #expect(run.rect == CGRect(x: 2267 - padding, y: 0, width: 2335 - 2267 + padding, height: 30))
        #expect(run.handle.maxX == 2335 && run.handle.width == Plan.handleWidth)
    }

    @Test func everyIconUnderACoverShinesThroughInItsOwnPlace() throws {
        let display = DisplayInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), barHeight: 33)
        func item(_ key: String, _ x: CGFloat, _ width: CGFloat) -> Item { Item(id: ItemID(owner: key, key: "#0"), pid: 1, title: "", frame: CGRect(x: x, y: 0, width: width, height: 33), source: .read, kind: .thirdParty) }
        let more = Item(id: ItemID(owner: "more", key: "#0"), pid: 1, title: "", frame: CGRect(x: 860, y: 0, width: 18, height: 33), source: .read, kind: .overflow(expanded: false))
        let run = HiddenRun(items: [item("a", 900, 34), item("b", 940, 60), item("narrow", 1000, 12)], rect: CGRect(x: 854, y: 0, width: 160, height: display.barHeight), more: more)
        #expect(run.haze.map(\.span) == [868 ... 870, 908 ... 926, 948 ... 992, 1005 ... 1007])
    }

    @Test func aCoverMeetsAShownNeighbourHalfwayThroughTheirOverlap() throws {
        // The VPN item ends at 2303 and the tool starts at 2301.
        let run = try #require(Arrange.hiddenRuns(bar, wishes: Wishes(hidden: [id("com.example.tool")]), theme: .strip).first)
        #expect(run.rect.minX == 2302 && run.rect.maxX == 2335)
    }

    @Test func macOSsOwnArrowGoesUnderTheCoverBesideIt() throws {
        func item(_ key: String, _ x: CGFloat, _ width: CGFloat, _ kind: Kind = .thirdParty) -> Item {
            Item(id: ItemID(owner: key, key: "#0"), pid: 1, title: "", frame: CGRect(x: x, y: 0, width: width, height: 33), source: .read, kind: kind)
        }
        // As on the notched display on 2026-12-16: the « stood alone, far from our own arrow.
        let display = DisplayInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), barHeight: 33, notch: 645.5 ... 824.5)
        func bar(expanded: Bool) -> BarSnapshot {
            BarSnapshot(display: display, focused: true, items: [item("more", 873, 18, .overflow(expanded: expanded)), item("a", 897, 34), item("b", 938, 34), item("shown", 970, 34)], menus: nil)
        }
        let theme = Theme.classic, wishes = Wishes(hidden: [ItemID(owner: "a", key: "#0"), ItemID(owner: "b", key: "#0")])
        let run = try #require(Arrange.hiddenRuns(bar(expanded: false), wishes: wishes, theme: theme).first)
        #expect(run.more?.id.owner == "more" && run.items.map(\.id.owner) == ["a", "b"])
        #expect(run.rect.minX == 873 - theme.padding && run.rect.maxX == 971)
        #expect(Plan.backdrop(bar(expanded: false), theme: theme, pill: nil, runs: [run]).filter { $0.role == .items }.count == 1)
        // Open, it closes what it opened, so it shows.
        let open = try #require(Arrange.hiddenRuns(bar(expanded: true), wishes: wishes, theme: theme).first)
        #expect(open.more == nil && open.rect.minX >= 891)
        // Open for the reveal bar, what it lets out is covered without a second arrow, wanted or not, from
        // the menus to the notch, which it slides out of.
        var full = bar(expanded: true)
        full.items = [item("c", 560, 34), item("d", 592, 34)] + full.items
        let all = Arrange.hiddenRuns(full, wishes: wishes, theme: theme, letOut: 502)
        #expect(all.map { $0.items.map(\.id.owner) } == [["a", "b"], ["c", "d"]])
        #expect(all.map(\.quiet) == [false, true] && all[0].more?.id.owner == "more")
        #expect(all[1].rect.minX == 502 && all[1].rect.maxX == 645.5)
        #expect(Plan.backdrop(full, theme: theme, pill: nil, runs: all).filter { $0.role == .items }.count == 1)
        // The cover is there before they are, and the one with the arrow comes first all the same.
        let early = Arrange.hiddenRuns(bar(expanded: false), wishes: wishes, theme: theme, letOut: 639)
        #expect(early.map(\.items.count) == [2, 0] && early[1].rect.width == 6.5)
        // Nothing else makes way for them.
        #expect(Arrange.withoutLetOut(full).items == bar(expanded: true).items)
        #expect(Arrange.withoutLetOut(bar(expanded: false)) == bar(expanded: false))
        // One of them whose menu is open isn't covered.
        let used = Arrange.hiddenRuns(full, wishes: wishes, theme: theme, uncovered: [ItemID(owner: "d", key: "#0")], letOut: 502)
        #expect(used.map { $0.items.map(\.id.owner) } == [["a", "b"], ["c"]])
        // With nothing hidden beside it, it stays with the icons that show.
        #expect(Arrange.hiddenRuns(bar(expanded: false), wishes: Wishes(), theme: theme).isEmpty)
    }

    @Test func anIconThatIsOutLeavesOneArrow() throws {
        func item(_ key: String, _ x: CGFloat) -> Item {
            Item(id: ItemID(owner: key, key: "#0"), pid: 1, title: "", frame: CGRect(x: x, y: 0, width: 34, height: 30), source: .read, kind: .thirdParty)
        }
        let display = DisplayInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), barHeight: 30), theme = Theme.classic
        let bar = BarSnapshot(display: display, focused: true, items: [item("a", 2000), item("b", 2034), item("c", 2068), item("d", 2102), item("shown", 2136)], menus: nil)
        let wishes = Wishes(hidden: Set(bar.items.prefix(4).map(\.id)))
        func runs(out key: String) -> [HiddenRun] { Arrange.hiddenRuns(bar, wishes: wishes, theme: theme, uncovered: [ItemID(owner: key, key: "#0")]) }
        // In the middle, it parted them in two with an arrow each (seen live 2026-12-17).
        let middle = runs(out: "b"), whole = try #require(Arrange.hiddenRuns(bar, wishes: wishes, theme: theme).first)
        #expect(middle.map { $0.items.map(\.id.owner) } == [["c", "d"], ["a"]] && middle.map(\.quiet) == [false, true])
        #expect(middle[0].handle == whole.handle)
        // It has a piece of its own.
        #expect(Plan.backdrop(bar, theme: theme, pill: nil, runs: middle).filter { $0.role == .items }.count == 2)
        // At either end there is one run, with its arrow.
        for key in ["a", "d"] { #expect(runs(out: key).map(\.quiet) == [false]) }
    }

    @Test func aDisplayThatMovesForgetsItsPlaces() throws {
        // The built-in display alone, then left of one that is plugged in.
        let alone = CGRect(x: 0, y: 0, width: 1470, height: 956), beside = alone.offsetBy(dx: -1470, dy: 163)
        var memory = Arrange.Memory()
        memory.follow(alone)
        memory.homes.settle(edge: 180, longer: 60)
        memory.saw(menusTo: 400)
        memory.follow(alone)
        #expect(memory.homes.start == 240 && memory.reach == 400)
        memory.follow(beside)
        #expect(memory.homes.start == nil && memory.reach < -1470)
        memory.homes.settle(edge: 180 - 1470, longer: 60)
        #expect(memory.homes.start == -1230)
        // Left of the primary display, the cover goes no further than the menus.
        let display = DisplayInfo(id: 1, frame: beside, barHeight: 33, notch: -824.5 ... -645.5)
        let bar = BarSnapshot(display: display, focused: true, items: [], menus: -1460 ... -1140, appMenus: -1427 ... -1140,
                              titles: [BarTitle(name: "Finder", span: -1427 ... -1370)], menusSource: .read)
        #expect(try #require(Plan.menusCover(bar, theme: .classic, reach: memory.reach)).rect.maxX < -1100)
    }

    @Test func aClickLandsUnderThePointer() {
        let clock = CGRect(x: 2426, y: 0, width: 114, height: 30)
        #expect(Arrange.clickPoint(on: clock, pointer: CGPoint(x: 2531, y: 14)) == CGPoint(x: 2531, y: 14))
        // Just past its end, it goes no further than it must; from afar, to the middle.
        #expect(Arrange.clickPoint(on: clock, pointer: CGPoint(x: 2542, y: 14)) == CGPoint(x: 2538, y: 14))
        #expect(Arrange.clickPoint(on: clock, pointer: CGPoint(x: 2100, y: 60)) == CGPoint(x: 2483, y: 15))
    }

    @Test func aShownItemOrAWideGapSplitsTheCovers() {
        let between = Arrange.hiddenRuns(bar, wishes: Wishes(hidden: [id("com.example.far"), id("com.example.tool")]), theme: .strip)
        #expect(between.map(\.items.count) == [1, 1])
        // Nothing between the far item and the VPN item, but 354 pt of bar.
        let apart = Arrange.hiddenRuns(bar, wishes: Wishes(hidden: [id("com.example.far"), id("com.example.vpn")]), theme: .strip)
        #expect(apart.count == 2)
    }

    @Test func onlyTheArrowOfHiddenItemsHasAShape() throws {
        let theme = Theme.classic
        let pill = Plan.pillFrame(bar, run: Plan.statusRun(bar)!, theme: theme)
        let runs = Arrange.hiddenRuns(bar, wishes: Wishes(hidden: [id("com.example.vpn")]), theme: theme)
        let run = try #require(runs.first)
        #expect(run.rect.minX == 2267 - theme.padding && run.rect.maxX == 2302)
        // It shares the shape of the item beside it, which starts inside the cover.
        let near = try #require(Plan.backdrop(bar, theme: theme, pill: pill, runs: runs).first { $0.id == "items-0" })
        #expect(near.rect.minX == run.handle.minX - theme.padding && near.rect.minX > run.rect.minX)
        #expect(near.rect.maxX <= pill.minX - theme.gap && near.rect.maxX > 2320)
        // With nothing beside it, it has one of its own.
        let far = Arrange.hiddenRuns(bar, wishes: Wishes(hidden: [id("com.example.far")]), theme: theme)
        let own = try #require(Plan.backdrop(bar, theme: theme, pill: pill, runs: far).last)
        #expect(own.rect.width == Plan.handleWidth + 2 * theme.padding)
    }

    @Test func freeSpansStepAroundTheMenusItemsAndThePill() {
        let theme = Theme.classic
        let pill = Plan.pillFrame(bar, run: Plan.statusRun(bar)!, theme: theme)
        let free = Arrange.freeSpans(bar, theme: theme, menusEnd: 300, pill: pill)
        #expect(free == [304...1873, 1917...2263])
    }

    @Test func freeSpansStepAroundOtherAppsWindowsOnTheBar() {
        let island = CGRect(x: 892, y: 0, width: 136, height: 29)
        let below = CGRect(x: 400, y: 200, width: 100, height: 40)
        let free = Arrange.freeSpans(bar, theme: .classic, menusEnd: 300, pill: nil, others: [island, below])
        #expect(free.prefix(2) == [304...888, 1032...1873])
    }

    @Test func freeSpansSkipMenusThatCarryOnPastTheNotch() {
        let built = BarSnapshot(display: builtIn, focused: true, items: [], menus: -1460 ... -500)
        let free = Arrange.freeSpans(built, theme: .classic, menusEnd: -1400, pill: nil)
        #expect(free.map { $0.lowerBound } == [-1396, -500 + Theme.classic.padding + Theme.classic.gap])
    }

    @Test func menusReadOffTheScreenAreNotThisBars() {
        // A desktop slides away with its menus; they crashed the app (2026-12-16).
        let away = [CGRect(x: -1430, y: 0, width: 34, height: 30), CGRect(x: -1397, y: 0, width: 62, height: 30)]
        #expect(Layout.readMenus(away, displays: [external]) == nil)
        let last = MenuSpans(all: 10 ... 300, app: 43 ... 300)
        let kept = Layout.snapshots(items: [], menus: away, displays: [external], remembered: [external.id: last])
        #expect(kept.first?.menus == 10 ... 300)
        // Up with a bar that hides itself, they are still in their place.
        #expect(Layout.readMenus([CGRect(x: 10, y: -30, width: 34, height: 30)], displays: [external])?.display == external.id)
    }

    @Test func freeSpansTakeMenusThatEndBeforeTheBar() {
        let free = Arrange.freeSpans(bar, theme: .classic, menusEnd: -900, pill: nil)
        #expect(free.first?.lowerBound == bar.display.frame.minX + Theme.classic.gap)
    }

    @Test func freeSpansSkipTheNotchAndTheRecordingDot() {
        let built = snapshots([]).first { $0.display.id == builtIn.id }!
        let free = Arrange.freeSpans(built, theme: .classic, menusEnd: -1400, pill: nil)
        #expect(free == [-1396 ... -828.5, -641.5 ... -32])
    }

    @Test func aWidgetTakesTheFirstGapThatHoldsItAndMovesWhenTheMenusGrow() throws {
        let theme = Theme.classic
        let pill = Plan.pillFrame(bar, run: Plan.statusRun(bar)!, theme: theme)
        func slot(_ width: CGFloat, menusEnd: CGFloat) -> CGRect? {
            Arrange.place(width: width, in: Arrange.freeSpans(bar, theme: theme, menusEnd: menusEnd, pill: pill),
                          snapshot: bar, theme: theme)
        }
        #expect(slot(35, menusEnd: 300) == CGRect(x: 304, y: theme.inset, width: 35, height: 30 - 2 * theme.inset))
        // Longer menus reach the far item: the widget goes to the next gap, never on top.
        #expect(slot(35, menusEnd: 1880)?.minX == 1917)
        // No gap holds it: it waits instead of covering something.
        #expect(slot(1600, menusEnd: 300) == nil)
    }

    @Test func theMenusEndWhereTheCoverOrTheTitlesDo() throws {
        let menus = try #require(snapshots(externalBar, menus: testAppMenus).first { $0.display.id == external.id })
        let plain = try #require(Plan.menusCover(menus, theme: .strip))
        #expect(Arrange.menusEnd(menus, cover: plain, theme: .strip) == plain.button?.maxX)
        let pill = try #require(Plan.menusCover(menus, theme: .classic))
        #expect(Arrange.menusEnd(menus, cover: pill, theme: .classic) == pill.button?.maxX)
        #expect(Arrange.menusEnd(menus, cover: nil, theme: .classic) == 265 + Theme.classic.padding)
        #expect(Arrange.menusEnd(bar, cover: nil, theme: .classic) == nil)
    }

    @Test func guessedMenusDontPlaceWidgets() throws {
        // The other display's bar was never read: its menus are the focused bar's, moved over,
        // and its own may be longer (seen live 2026-12-15: a pill over "Window" and "Help").
        let other = try #require(snapshots(externalBar, menus: testAppMenus).first { $0.display.id == builtIn.id })
        #expect(other.menusSource == .inferred)
        #expect(Arrange.menusEnd(other, cover: Plan.menusCover(other, theme: .classic), theme: .classic) == nil)
        // A plain bar over all the room up to the items covers whatever is there.
        let cover = try #require(Plan.menusCover(other, theme: .strip))
        #expect(Arrange.menusEnd(other, cover: cover, theme: .strip) == cover.button?.maxX)
    }
}

/// Each bar has its own overflow, as the live run of 2026-12-15 showed: with focus on the
/// notched bar, Accessibility lists only what that one has room for.
@Suite struct OwnOverflowTests {
    let indicator = RawItem(owner: agent, pid: 749, identifier: "menu-bar-overflow-indicator",
                            frame: CGRect(x: -600, y: builtIn.frame.minY, width: 18, height: 30))
    let wide = externalBar + [apple("wifi", 2000, 22)]
    /// The same items on the notched bar, which has room for the last few only.
    var narrow: [RawItem] {
        [indicator, other("com.example.tool", -259, 34, on: builtIn), apple("battery", -218, 26, on: builtIn),
         apple("controlcenter", -176, 26, on: builtIn), apple("clock", -134, 114, on: builtIn)]
    }

    func bars(_ raw: [RawItem], last: [UInt32: [Item]], menus: [CGRect] = []) -> (wide: BarSnapshot, narrow: BarSnapshot) {
        let ids = Identity.assign(raw, displays: displays)
        let all = Layout.snapshots(items: Array(zip(ids, raw)).map { (id: $0.0, raw: $0.1) }, menus: menus,
                                   displays: displays, lastItems: last)
        return (all.first { $0.display.id == external.id }!, all.first { $0.display.id == builtIn.id }!)
    }

    @Test func theWideBarKeepsItemsTheNarrowOneHasInOverflow() throws {
        let before = bars(wide, last: [:]).wide
        let after = bars(narrow, last: [external.id: before.items])
        #expect(after.narrow.focused)
        #expect(after.wide.items.map(\.id) == before.items.map(\.id))
        #expect(after.wide.item(.apple("wifi"))?.frame.minX == 2000)
        #expect(after.wide.overflow == .none && after.wide.itemsComplete)
        // Its menus cover still stops before the first of them.
        #expect(after.wide.items.first?.frame.minX == 1877)
    }

    @Test func expandingTheNarrowBarsOverflowLeavesTheWideBarAlone() throws {
        let before = bars(wide, last: [:]).wide
        var open = narrow
        open[0].identifier = "menu-bar-overflow-indicator-expanded"
        open += [other("com.example.far", -1200, 36, on: builtIn), apple("wifi", -1100, 22, on: builtIn)]
        let after = bars(open, last: [external.id: before.items]).wide
        #expect(after.items.map(\.id) == before.items.map(\.id))
        #expect(after.items.map(\.frame.minX) == before.items.map(\.frame.minX))
    }

    @Test func rememberedItemsMoveWithTheirNeighbours() throws {
        let before = bars(wide, last: [:]).wide
        // The tool grew by 10 pt since, so everything left of it moved over.
        let grown = narrow.map { item in
            var item = item
            if item.owner == "com.example.tool" { item.frame = CGRect(x: -269, y: item.frame.minY, width: 44, height: 24) }
            return item
        }
        let after = bars(grown, last: [external.id: before.items]).wide
        #expect(after.item(.apple("wifi"))?.frame.minX == 1990)
    }

    @Test func theNarrowBarKeepsItsOwnOverflow() throws {
        let before = bars(narrow, last: [:]).narrow
        let after = bars(wide, last: [builtIn.id: before.items]).narrow
        #expect(!after.focused && after.overflow == .collapsed)
        #expect(after.item(.apple("wifi")) == nil)
        #expect(after.items.map(\.id) == before.items.map(\.id))
    }

    @Test func aBarNeverReadIsNotTrustedNearItsNotchOrAsEmpty() throws {
        // -640 is right of the notch (-645.5) but within the room overflow would need; on the
        // wide bar that is 1920. The far item (1877) doesn't fit at all.
        let first = bars(externalBar + [apple("wifi", 1920, 22)], last: [:]).narrow
        #expect(first.item(.apple("wifi")) == nil)
        #expect(first.items.first?.id.owner == "com.example.vpn")
        // The other way round, the wide bar may show more than was listed: no cover over its
        // "empty" part, and no widget there.
        let titles = [(-1460.0, -1426.0), (-1427, -1300)].map { CGRect(x: $0.0, y: 163, width: $0.1 - $0.0, height: 33) }
        let unknown = bars(narrow, last: [:], menus: titles).wide
        #expect(!unknown.itemsComplete)
        #expect(Plan.menusCover(unknown, theme: .strip) == nil)
        #expect(Arrange.menusEnd(unknown, cover: nil, theme: .strip) == nil)
    }

    @Test func aReadThatCaughtTwoBarsIsTorn() {
        let apple = CGRect(x: 10, y: 0, width: 34, height: 30)
        let file = CGRect(x: 83, y: 0, width: 42, height: 30)
        let moved = CGRect(x: -1427, y: 163, width: 80, height: 33)
        #expect(!Layout.torn(items: externalBar.map(\.frame), menus: [apple, file], displays: displays))
        #expect(Layout.torn(items: [], menus: [apple, moved], displays: displays))
        #expect(Layout.torn(items: externalBar.map(\.frame), menus: [moved], displays: displays))
        // An item parked below the bar on another display says nothing about focus.
        let parked = CGRect(x: -500, y: 600, width: 30, height: 24)
        #expect(!Layout.torn(items: [parked], menus: [apple], displays: displays))
    }

    @Test func aBarSlidingWithItsSpaceIsNotAway() {
        let wide = CGRect(x: 0, y: 0, width: 1920, height: 1080), narrow = CGRect(x: 1920, y: 64, width: 1470, height: 956)
        let other = CGRect(x: 1920, y: 64, width: 1470, height: 33)
        func place(_ bars: [(CGFloat, CGFloat)]) -> Layout.BarPlace {
            Layout.barPlace(of: wide, bars: bars.map { CGRect(x: $0.0, y: $0.1, width: 1920, height: 30) } + [other],
                            displays: [wide, narrow])
        }
        #expect(place([(0, 0)]) == .home(dy: 0))
        // The last step of a slide: the next bar is home, but the one before hasn't left, and ours with it.
        #expect(Layout.slides(by: wide, bars: [(0, 0), (-1984, 0)].map { CGRect(x: $0.0, y: $0.1, width: 1920, height: 30) }, displays: [wide, narrow]))
        #expect(!Layout.slides(by: wide, bars: [CGRect(x: 0, y: 0, width: 1920, height: 30)], displays: [wide, narrow]))
        #expect(place([(0, -12)]) == .home(dy: -12))
        #expect(place([(-2422, 0), (-438, 0), (1546, 0)]) == .passing)
        #expect(place([]) == .away)
        // A second display of the same size beside it is at home, not passing.
        let twin = CGRect(x: 1920, y: 0, width: 1920, height: 1080)
        #expect(Layout.barPlace(of: wide, bars: [CGRect(x: 1920, y: 0, width: 1920, height: 30)], displays: [wide, twin]) == .away)
    }

    @Test func displaysOneAboveTheOtherKeepTheirOwnBars() {
        let low = CGRect(x: 0, y: 0, width: 1920, height: 1080), high = CGRect(x: 0, y: -1080, width: 1920, height: 1080)
        let lowBar = CGRect(x: 0, y: 0, width: 1920, height: 30), highBar = CGRect(x: 0, y: -1080, width: 1920, height: 30)
        func place(_ display: CGRect, _ bars: CGRect...) -> Layout.BarPlace { Layout.barPlace(of: display, bars: bars, displays: [low, high]) }
        #expect(place(low, highBar, lowBar) == .home(dy: 0))
        #expect(place(high, highBar, lowBar) == .home(dy: 0))
        #expect(place(low, highBar) == .away)
        #expect(place(high, lowBar) == .away)
        // The lower one sliding out crosses the foot of the upper display.
        #expect(place(low, highBar, lowBar.offsetBy(dx: 0, dy: -12)) == .home(dy: -12))
        #expect(place(high, lowBar.offsetBy(dx: 0, dy: -12)) == .away)
    }

    /// The wide bar's items with the named ones moved to the left end, as a read there.
    func gathered(_ owners: String...) -> [RawItem] {
        // far, wifi, vpn, tool, battery, controlcenter, clock: repacked from the right.
        let sorted = wide.sorted { $0.frame.minX < $1.frame.minX }
        func matches(_ item: RawItem) -> Bool { owners.contains(item.owner) || owners.contains(where: { item.identifier?.hasSuffix($0) == true }) }
        var cursor: CGFloat = 2548
        return (sorted.filter(matches) + sorted.filter { !matches($0) }).reversed().map { item in
            let room: CGFloat = item.owner == agent ? 8 : -1
            var item = item
            item.frame.origin.x = cursor - room - item.frame.width
            cursor = item.frame.minX - room
            return item
        }
    }

    func items(_ raw: [RawItem]) -> [Item] {
        zip(Identity.assign(raw, displays: displays), raw).map {
            Item(id: $0, pid: $1.pid, title: "", frame: $1.frame, source: .read, kind: Identity.kind(of: $0))
        }
    }

    @Test func anItemMovedOnOneBarHasMovedOnTheOther() throws {
        // Packed as the bar packs them, so what moves back must land on the point.
        let wideNow = items(gathered()).sorted { $0.frame.minX < $1.frame.minX }
        // The narrow bar, expanded, now lists the tool first.
        var open = narrow.filter { $0.owner != "com.example.tool" }
        open[0].identifier = "menu-bar-overflow-indicator-expanded"
        open += [other("com.example.tool", -1240, 34, on: builtIn), other("com.example.far", -1208, 36, on: builtIn),
                 apple("wifi", -1165, 22, on: builtIn), other("com.example.vpn", -1136, 36, id: "vpnItem", on: builtIn)]
        let after = Layout.reordered(wideNow, on: external, by: items(open), on: builtIn)
        let expected = items(gathered("com.example.tool")).sorted { $0.frame.minX < $1.frame.minX }
        #expect(after.map(\.id) == expected.map(\.id))
        #expect(after.map(\.frame.minX) == expected.map(\.frame.minX))
        // An app that keeps room around its icon still has it when others pass it.
        let roomy = [wideNow[0].moved(by: -8)] + wideNow.dropFirst()
        var apart = open
        for index in apart.indices {
            if apart[index].owner == "com.example.tool" { apart[index].frame.origin.x -= 16 }
            if apart[index].owner == "com.example.far" { apart[index].frame.origin.x -= 8 }
        }
        let passed = Layout.reordered(roomy, on: external, by: items(apart), on: builtIn)
        #expect(passed.map(\.id) == after.map(\.id))
        #expect(passed[1].frame.minX == after[1].frame.minX - 8)
        #expect(passed[0].frame.minX == after[0].frame.minX - 16)
        // Collapsed, the tool isn't listed: it is left of everything that is.
        let closed = narrow.filter { $0.owner != "com.example.tool" } + [other("com.example.vpn", -259, 36, id: "vpnItem", on: builtIn)]
        let guess = Layout.reordered(wideNow, on: external, by: items(closed), on: builtIn)
        #expect(guess.map(\.id.owner).prefix(4) == ["com.example.far", agent, "com.example.tool", "com.example.vpn"])
        // The same order changes nothing.
        #expect(Layout.reordered(after, on: external, by: items(open), on: builtIn) == after)
    }

    @Test func aBarWithItsOwnOverflowShowsWhatFitsInTheNewOrder() throws {
        let before = bars(narrow, last: [:]).narrow.items
        // The tool now sits left of an item that has no room here.
        let moved = wide.map { item in
            var item = item
            if item.owner == "com.example.tool" { item.frame.origin.x = 1840 }
            if item.owner == "com.example.vpn" { item.frame.origin.x = 2299 }
            return item
        }
        let after = Layout.reordered(before, on: builtIn, by: items(moved), on: external)
        // The tool went left, into the overflow, and the items beside it moved up.
        #expect(!after.contains { $0.id.owner == "com.example.tool" })
        #expect(after.contains { $0.id.owner == "com.example.vpn" })
        let first = try #require(after.first)
        #expect(first.kind == .overflow(expanded: false) && after[1].frame.minX - first.frame.minX == 24)
        // The order it already has leaves it as it was read.
        #expect(Layout.reordered(before, on: builtIn, by: items(wide), on: external) == before)
    }

    @Test func anItemStaysRememberedWhenItsAppRestarts() {
        let tool = items(narrow).filter { $0.id.owner == "com.example.tool" }
        #expect(Layout.living(tool, apps: [(100, "com.example.tool")]) == tool)
        #expect(Layout.living(tool, apps: [(101, "com.example.tool")]).map(\.pid) == [101])
        #expect(Layout.living(tool, apps: [(101, "com.example.other")]).isEmpty)
    }

    @Test func anItemWhoseAppDroppedItIsForgotten() {
        let before = bars(wide, last: [:]).wide
        // The narrow bar lists everything it has (no overflow), so wifi is really gone.
        let after = bars(Array(narrow.dropFirst()), last: [external.id: before.items]).wide
        #expect(after.item(.apple("wifi")) == nil)
    }
}

@Suite struct OrderTests {
    /// A bar from names, left to right, 30 pt each; `clock` and `«` are Apple's.
    func bar(_ names: String) -> BarSnapshot {
        let items = names.split(separator: " ").enumerated().map { index, name -> Item in
            let frame = CGRect(x: 1000 + 30 * CGFloat(index), y: 3, width: 30, height: 24)
            if name == "clock" { return Item(id: id("clock"), pid: 1, title: "", frame: frame, source: .read, kind: .clock) }
            if name == "«" {
                return Item(id: ItemID(owner: agent, key: "menu-bar-overflow-indicator"), pid: 1, title: "", frame: frame,
                            source: .read, kind: .overflow(expanded: false))
            }
            return Item(id: id(String(name)), pid: 2, title: "", frame: frame, source: .read, kind: .thirdParty)
        }
        return BarSnapshot(display: external, focused: true, items: items, menus: nil)
    }

    /// `twin1` and `twin2` belong to one app and have no identifier.
    func id(_ name: String) -> ItemID {
        if name == "clock" { return ItemID(owner: agent, key: "com.apple.menuextra.clock") }
        if name.hasPrefix("twin") { return ItemID(owner: "twin", key: "#\(Int(name.dropFirst(4))! - 1)") }
        if name == "override" { return ItemID(owner: "com.apple.accessibility.AXVisualSupportAgent", key: "#0") }
        if name == "playing" { return ItemID(owner: agent, key: "live-activity-pill-com.apple.MediaRemoteUIService") }
        if name == "mic" { return ItemID(owner: agent, key: "av-module-pill-0C2D4E6F-1A3B-4C5D-8E9F-A1B2C3D4E5F6") }
        return ItemID(owner: name, key: "#0")
    }

    /// Carries out moves until none is left, and says where everything ended and how many it took.
    func settle(_ names: String, _ wishes: Wishes, stuck: Set<ItemID> = []) -> (order: String, moves: Int) {
        var order = names.split(separator: " ").map(String.init)
        for count in 0..<30 {
            guard let move = Order.next(bar(order.joined(separator: " ")), wishes: wishes, stuck: stuck) else {
                return (order.joined(separator: " "), count)
            }
            let name = order.first { id($0) == move.item }!
            order.removeAll { $0 == name }
            let anchor = order.firstIndex { id($0) == move.anchor }!
            order.insert(name, at: move.side == .before ? anchor : anchor + 1)
            #expect(move.isDone(in: order.filter { $0 != "«" }.map(id)))
        }
        return ("never settled", 30)
    }

    func hide(_ names: String...) -> Wishes { Wishes(hidden: Set(names.map(id))) }

    @Test func hiddenItemsGatherAtTheLeftAndKeepTheirOrder() {
        #expect(settle("a b c d clock", hide("b", "d")) == ("b d a c clock", 2))
        #expect(settle("a b c clock", hide("a", "b")) == ("a b c clock", 0))
        #expect(settle("a b clock", hide()) == ("a b clock", 0))
        #expect(settle("a b clock", hide("a", "b")) == ("a b clock", 0))
    }

    @Test func oneShownItemDroppedAmongHiddenOnesMovesInstead() {
        #expect(settle("a h1 h2 h3 b clock", hide("h1", "h2", "h3")) == ("h1 h2 h3 a b clock", 1))
    }

    @Test func theOverflowIndicatorIsNoNeighbour() {
        #expect(settle("a « h clock", hide("h")).order == "h a « clock")
        #expect(settle("h « a clock", hide("h")).moves == 0)
    }

    @Test func itemsKnownOnlyByTheirPlaceStayWhenTheirAppHasSeveral() {
        #expect(settle("a twin1 twin2 b clock", hide("twin2")).moves == 0)
        // Others still gather, past them.
        #expect(settle("a twin1 twin2 b clock", hide("twin2", "b")) == ("b a twin1 twin2 clock", 1))
    }

    @Test func aStuckItemStaysAndHoldsNothingUp() {
        #expect(settle("a s b h clock", hide("s", "h"), stuck: [id("s")]) == ("h a s b clock", 1))
        #expect(settle("s h a clock", hide("s", "h"), stuck: [id("s")]).moves == 0)
    }

    @Test func anItemShownAgainGoesBackWhereItWas() {
        // b was hidden from between a and c.
        let wishes = Wishes(hidden: [], homes: [id("b"): id("c")])
        #expect(settle("b a c clock", wishes) == ("a b c clock", 1))
        #expect(Order.settledHomes(bar("b a c clock"), wishes: wishes).isEmpty)
        #expect(Order.settledHomes(bar("a b c clock"), wishes: wishes) == [id("b")])
        // Last before the clock.
        #expect(settle("b a clock", Wishes(homes: [id("b"): id("clock")])) == ("a b clock", 1))
    }

    @Test func aHiddenNeighbourStandsForItsOwn() {
        // b then c were hidden from a b c d; b comes back first, then c.
        let homes = [id("b"): id("c"), id("c"): id("d")]
        #expect(settle("b c a d clock", Wishes(hidden: [id("c")], homes: homes)) == ("c a b d clock", 1))
        #expect(settle("c a b d clock", Wishes(homes: [id("c"): id("d")])) == ("a b c d clock", 1))
    }

    @Test func aHomeThatIsGoneIsForgottenUnlessTheOverflowMayHoldIt() {
        let wishes = Wishes(homes: [id("b"): id("gone")])
        #expect(settle("b a clock", wishes).moves == 0)
        #expect(Order.settledHomes(bar("b a clock"), wishes: wishes) == [id("b")])
        #expect(Order.settledHomes(bar("« b a clock"), wishes: wishes).isEmpty)
    }

    @Test func hidingRemembersTheNextShownItem() {
        #expect(Order.neighbour(of: id("a"), on: bar("a h b clock"), wishes: hide("h")) == id("b"))
        #expect(Order.neighbour(of: id("b"), on: bar("a b clock"), wishes: hide()) == id("clock"))
        #expect(Order.neighbour(of: id("x"), on: bar("a b clock"), wishes: hide()) == nil)
    }

    func order(_ names: String, hidden: Set<ItemID> = []) -> Wishes {
        Wishes(hidden: hidden, order: names.split(separator: " ").map { id(String($0)) })
    }

    @Test func itemsTakeTheOrderTheyWereGivenInTheFewestMoves() {
        #expect(settle("a b c d clock", order("d a b c")) == ("d a b c clock", 1))
        #expect(settle("a b c d clock", order("b c d a")) == ("b c d a clock", 1))
        #expect(settle("a b c d clock", order("d c b a")) == ("d c b a clock", 3))
        #expect(settle("a b clock", order("a b")).moves == 0)
        // One that has no place in it stays beside its neighbours, and one that is gone is no trouble.
        let end = settle("a new b c clock", order("a c gone b"))
        #expect(end.moves == 1 && end.order.replacingOccurrences(of: " new", with: "") == "a c b clock")
    }

    @Test func hiddenItemsGatherWhateverTheOrderAndReturnToTheirPlaceInIt() {
        #expect(settle("a b h c clock", order("c h b a", hidden: [id("h")])).order == "h c b a clock")
        #expect(settle("h c b a clock", order("c h b a")) == ("c h b a clock", 1))
        // Its old neighbour has no say once there is an order.
        var wishes = order("c h b a")
        wishes.homes = [id("h"): id("a")]
        #expect(settle("c h b a clock", wishes).moves == 0)
        #expect(Order.settledHomes(bar("c h b a clock"), wishes: wishes) == [id("h")])
    }

    /// macOS 27.3's icon for apps that control the Mac opens its panel when pressed, and a drag starts with a press: the
    /// panel came up by itself (2026-12-21). It is never dragged. Shown, the hidden items gather beside it; hidden, it is
    /// covered where it stands, and the others gather around it, shown ones moving past it where they must.
    @Test func macOSsWarningThatAppsControlTheMacIsNeverMovedButMayBeHiddenWhereItIs() {
        let warning = bar("override").items[0]
        #expect(Wishes.canHide(warning))
        #expect(!Order.canMove(warning, among: [warning]))
        let shown = Wishes(hidden: [id("h1"), id("h2"), id("h3")])
        #expect(settle("override h1 h2 h3 a clock", shown) == ("h1 h2 h3 override a clock", 3))
        let hidden = Wishes(hidden: [id("h1"), id("h2"), id("h3"), id("override")])
        #expect(settle("override h1 h2 h3 a clock", hidden) == ("override h1 h2 h3 a clock", 0))
        #expect(settle("h1 a override h2 clock", hidden) == ("h1 h2 override a clock", 2))
        #expect(settle("h1 a b override clock", hidden) == ("h1 override a b clock", 2))
        // All under one cover.
        let runs = Arrange.hiddenRuns(bar("override h1 h2 h3 a clock"), wishes: hidden, theme: .classic)
        #expect(runs.map { $0.items.map(\.id) } == [[id("override"), id("h1"), id("h2"), id("h3")]])
        // Shown again, it can't go home past what moved past it: that counts as home, and nothing waits for it.
        let back = Wishes(hidden: [id("h1")], homes: [id("override"): id("a")])
        #expect(Order.settledHomes(bar("h1 override b a clock"), wishes: back) == [id("override")])
        // A shown item before it that won't move stays, and nothing loops.
        #expect(settle("h1 b override clock", hidden, stuck: [id("b")]) == ("h1 b override clock", 0))
    }

    /// Its Now Playing pill comes and goes with the music, left of everything: hidden items gather after it, and it is
    /// never pressed.
    @Test func macOSsLiveActivitiesAreLeftOutOfTheOrder() {
        let playing = bar("playing").items[0]
        #expect(!Wishes.canHide(playing))
        let wishes = Wishes(hidden: [id("h1"), id("h2")])
        #expect(Order.next(bar("playing « h1 h2 a clock"), wishes: wishes) == nil)
        #expect(settle("playing « h1 a h2 clock", wishes) == ("playing « h1 h2 a clock", 1))
    }

    /// Its microphone and camera pill comes with a call, left of everything, and macOS takes it back there: dragged past
    /// the hidden items, as an icon, it was dragged again and again (seen live 2026-12-24). Its name changes with each call.
    @Test func macOSsMicrophonePillIsLeftAloneToo() {
        let mic = bar("mic").items[0]
        #expect(Wishes.isLiveActivity(mic) && !Wishes.canHide(mic))
        // Apple's icons are never taken for one, whatever they are called.
        var icon = bar("a").items[0]
        icon.id = ItemID(owner: agent, key: "com.apple.menuextra.some-pill-icon")
        #expect(!Wishes.isLiveActivity(icon))
        let wishes = Wishes(hidden: [id("h1"), id("h2")])
        #expect(Order.next(bar("mic h1 h2 a clock"), wishes: wishes) == nil)
        #expect(Order.placed(bar("mic h1 a clock")).map(\.id) == [id("h1"), id("a"), id("clock")])
        // An order of one's own has no place for it either.
        #expect(settle("mic a b clock", order("b a clock")) == ("mic b a clock", 1))
        #expect(settle("mic h1 a h2 clock", wishes) == ("mic h1 h2 a clock", 1))
    }

    /// An icon beside it grew, and macOS put the leftmost shown one into its overflow, which lists nothing while it is
    /// closed. Settings still lists it, known from an earlier read or the order, as long as its app is running.
    @Test func anIconWithNoRoomIsStillKnown() {
        let running: Set<String> = ["x", "y", "h", "a", "b", id("override").owner, agent]
        let wishes = hide("h")
        var left: [ItemID: [ItemID]] = [:]
        Order.remember([bar("« h x a b clock")], in: &left)
        #expect(left[id("x")] == [id("h")] && left[id("b")] == [id("h"), id("x"), id("a")])
        #expect(Order.crowdedOut([bar("« a b clock")], left: left, running: running, wishes: wishes) == [id("x")])
        // Two at once, from the left; the hidden one is listed anyway.
        #expect(Order.crowdedOut([bar("« b clock")], left: left, running: running, wishes: wishes) == [id("x"), id("a")])
        // With room for all, an icon that isn't listed isn't on the bar.
        #expect(Order.crowdedOut([bar("a b clock")], left: left, running: running, wishes: wishes).isEmpty)
        // Nor while the overflow is open, as everything is listed then.
        var open = bar("« a b clock")
        open.items[0].kind = .overflow(expanded: true)
        #expect(Order.crowdedOut([open], left: left, running: running, wishes: wishes).isEmpty)
        // Listed, it has room, here or on another bar.
        var other = bar("x")
        other.focused = false
        #expect(Order.crowdedOut([bar("« a b clock"), other], left: left, running: running, wishes: wishes).isEmpty)
        // Only the bar with focus is read; another one's overflow says nothing.
        var unfocused = bar("« a b clock")
        unfocused.focused = false
        #expect(Order.crowdedOut([unfocused, bar("a b clock")], left: left, running: running, wishes: wishes).isEmpty)
        // Its app quit.
        #expect(Order.crowdedOut([bar("« a b clock")], left: left, running: ["a", "b"], wishes: wishes).isEmpty)
    }

    /// macOS's overflow takes the leftmost, so what sat left of an icon goes first. An icon gone from among others that
    /// are still there has left the bar: its app shows it only at times, or it was switched off.
    @Test func anIconThatLeftFromAmongOthersHasNotRunOutOfRoom() {
        let running: Set<String> = ["x", "a", "b", id("override").owner]
        var left: [ItemID: [ItemID]] = [:]
        Order.remember([bar("« override a x b clock")], in: &left)
        #expect(Order.crowdedOut([bar("« override a b clock")], left: left, running: running, wishes: Wishes()).isEmpty)
        // macOS's warning stays where it is, so it says nothing.
        Order.remember([bar("« override x a b clock")], in: &left)
        #expect(Order.crowdedOut([bar("« override a b clock")], left: left, running: running, wishes: Wishes()) == [id("x")])
        // Never read in this run, the order says what sits left of it.
        let arranged = order("a x b")
        #expect(Order.crowdedOut([bar("« a b clock")], left: [:], running: running, wishes: arranged).isEmpty)
        #expect(Order.crowdedOut([bar("« b clock")], left: [:], running: running, wishes: arranged) == [id("a"), id("x")])
    }

    /// macOS's own come and go with what they show, so they aren't guessed at.
    @Test func macOSsOwnIconsAreNotGuessedAt() {
        let wifi = ItemID(owner: agent, key: "com.apple.menuextra.wifi"), siri = ItemID(owner: "com.apple.Siri", key: "#0")
        let left: [ItemID: [ItemID]] = [wifi: [], siri: [], id("override"): []]
        let running: Set<String> = [agent, "com.apple.Siri", id("override").owner]
        #expect(Order.crowdedOut([bar("« a clock")], left: left, running: running, wishes: Wishes()).isEmpty)
    }

    @Test func withoutGatheringHiddenItemsAreArrangedToo() {
        let wishes = order("c h a", hidden: [id("h")])
        #expect(Order.next(bar("a h c clock"), wishes: wishes, gather: false) != nil)
        #expect(Order.next(bar("c h a clock"), wishes: wishes, gather: false) == nil)
    }

    @Test func theOrderFollowsAHandOnTheBar() {
        func ids(_ names: String) -> [ItemID] { names.split(separator: " ").map { id(String($0)) } }
        // Away has kept its place; new came in after c.
        #expect(Order.adopting(ids("c new a b"), into: ids("a away b c")) == ids("c new away a b"))
        #expect(Order.adopting(ids("a b"), into: []) == ids("a b"))
        #expect(Order.arranged(ids("a x b c"), by: ids("c gone b a")) == ids("c x b a"))
    }

    @Test func wishesSavedBeforeHomesStillLoad() throws {
        let old = Data(##"{"hidden":[{"owner":"a","key":"#0"}]}"##.utf8)
        #expect(try JSONDecoder().decode(Wishes.self, from: old) == hide("a"))
        let new = Wishes(hidden: [id("a")], homes: [id("a"): id("b")], order: [id("b"), id("a")])
        #expect(try JSONDecoder().decode(Wishes.self, from: JSONEncoder().encode(new)) == new)
    }
}

@Suite struct InkTests {
    let green = RGBA(0x00FF00)
    /// Premultiplied pixels, tinted.
    func tint(_ pixels: [[UInt8]], strength: Double = 1) -> [[UInt8]] {
        var bytes = pixels.flatMap { $0 }
        Ink.tint(&bytes, ink: green, strength: strength)
        return stride(from: 0, to: bytes.count, by: 4).map { Array(bytes[$0..<$0 + 4]) }
    }

    @Test func plainIconsTakeTheInkAndKeepTheirEdges() {
        // White, a half-clear edge and nothing: how the bar draws icons on a dark wallpaper.
        #expect(tint([[255, 255, 255, 255], [128, 128, 128, 128], [0, 0, 0, 0]])
            == [[0, 255, 0, 255], [0, 128, 0, 128], [0, 0, 0, 0]])
        // Black, on a light one.
        #expect(tint([[0, 0, 0, 255], [0, 0, 0, 128]]) == [[0, 255, 0, 255], [0, 128, 0, 128]])
    }

    @Test func darkDetailsOnALightIconStayDark() {
        let white: [UInt8] = [255, 255, 255, 255]
        #expect(tint([white, white, white, [0, 0, 0, 255]])[3] == [0, 0, 0, 255])
    }

    @Test func colouredPartsKeepTheirColour() {
        let red: [UInt8] = [255, 59, 48, 255]
        #expect(tint([red, [255, 255, 255, 255]]) == [red, [0, 255, 0, 255]])
    }

    @Test func aBarWithoutFocusIsBroughtToFullStrength() {
        // Half clear, as its strongest pixel says.
        #expect(Ink.strength([0, 0, 0, 0, 102, 102, 102, 102]) == 0.4)
        #expect(tint([[102, 102, 102, 102], [52, 52, 52, 52], [102, 0, 0, 102]], strength: 0.4)
            == [[0, 255, 0, 255], [0, 130, 0, 130], [255, 0, 0, 255]])
    }

    /// The reveal bar lays icons out by what is drawn, not by the room each app took on the bar (2026-12-21).
    @Test func whereSomethingIsDrawnFromLeftToRight() {
        let clear: [UInt8] = [0, 0, 0, 0], faint: [UInt8] = [10, 10, 10, 10], ink: [UInt8] = [255, 255, 255, 255]
        // Two rows of six: drawn in columns 1 to 3, in one row or the other.
        let rows = [clear, ink, clear, clear, clear, faint] + [clear, clear, clear, ink, clear, clear]
        #expect(Ink.drawn(rows.flatMap { $0 }, width: 6) == 1 ..< 4)
        #expect(Ink.drawn([clear, faint].flatMap { $0 }, width: 2) == nil)
        #expect(Ink.drawn([], width: 0) == nil)
    }
}

@Suite struct AppMenuTests {
    @Test func readsShortcutsTheWayAccessibilityGivesThem() {
        // 007 A: Ping A is ⇧⌘K, reported as "K" with shift.
        #expect(MenuShortcut(char: "K", glyph: nil, modifiers: 1) == MenuShortcut(key: "k", modifiers: [.command, .shift]))
        // Lock Screen ⌃⌘Q: letters come in upper case without shift too.
        #expect(MenuShortcut(char: "Q", glyph: nil, modifiers: 4) == MenuShortcut(key: "q", modifiers: [.command, .control]))
        // Force Quit ⌥⌘⎋, Escape given as its symbol.
        #expect(MenuShortcut(char: "⎋", glyph: nil, modifiers: 2) == MenuShortcut(key: "\u{1B}", modifiers: [.command, .option]))
        // Emoji & Symbols, fn-E: no command (8) and fn (16).
        #expect(MenuShortcut(char: "E", glyph: nil, modifiers: 24) == MenuShortcut(key: "e", modifiers: [.function]))
        #expect(MenuShortcut(char: "?", glyph: nil, modifiers: 0)?.key == "?")
    }

    @Test func readsGlyphsAndSkipsPictures() {
        #expect(MenuShortcut(char: "", glyph: 0x17, modifiers: 0) == MenuShortcut(key: "\u{8}", modifiers: [.command]))
        #expect(MenuShortcut(char: nil, glyph: 0x6F, modifiers: 8)?.key == "\u{F704}") // F1
        #expect(MenuShortcut(char: nil, glyph: 0x89, modifiers: 8)?.key == "\u{F712}") // F15
        #expect(MenuShortcut(char: nil, glyph: 0x92, modifiers: 8)?.key == "\u{F716}") // F19
        // Start Dictation's microphone isn't a key.
        #expect(MenuShortcut(char: "🎤", glyph: nil, modifiers: 8) == nil)
        #expect(MenuShortcut(char: "", glyph: nil, modifiers: 0) == nil)
    }

    func tidy(_ entries: [MenuEntry]) -> [MenuEntry] {
        MenuEntries.tidy(entries.map { (entry: $0, payload: 0) }).map(\.entry)
    }

    @Test func tidiesSeparatorsAndDropsWhatItCantShow() {
        let field = MenuEntry(kind: .other, title: "")
        let one = MenuEntry(title: "One")
        let two = MenuEntry(title: "Two")
        let out = tidy([.separator, field, one, .separator, .separator, two, .separator])
        #expect(out.map(\.title) == ["One", "", "Two"])
        #expect(out.map(\.kind) == [.item, .separator, .item])
    }

    /// An entry as Accessibility gives it: title, `AXMenuItemCmdChar`, `AXMenuItemCmdModifiers`.
    func read(_ title: String, _ char: String, _ bits: Int, glyph: Int? = nil) -> MenuEntry {
        MenuEntry(title: title, shortcut: MenuShortcut(char: char, glyph: glyph, modifiers: bits),
                  modifiers: MenuShortcut.modifiers(bits))
    }

    @Test func marksAlternatesThatAddOptionOrRepeatTheTitle() {
        // Part of Finder's File menu, read through Accessibility on 2026-12-15.
        let file = [
            read("New Finder Window", "N", 0), read("New Folder", "N", 1), read("New Folder with Selection", "N", 4),
            read("Open With", "", 8), read("Always Open With", "", 10),
            read("Close Window", "W", 0), read("Close All", "W", 2), .separator,
            read("Get Info", "I", 0), read("Show Inspector", "I", 2),
            read("Rename", "", 8), read("Compress", "", 8), read("Compress", "", 10),
            read("Duplicate", "D", 0), read("Duplicate Exactly", "D", 3),
            read("Move to Trash", "", 0, glyph: 0x17), read("Delete Immediately…", "", 2, glyph: 0x17),
            read("Eject", "E", 0), read("Eject", "E", 4), read("Eject", "E", 2),
        ]
        let alternates = tidy(file).filter(\.alternate).map(\.title)
        #expect(alternates == ["Always Open With", "Close All", "Show Inspector", "Compress", "Duplicate Exactly",
                               "Delete Immediately…", "Eject", "Eject"])
        // A separator between them ends the pairing.
        #expect(tidy([read("Close Window", "W", 0), .separator, read("Close All", "W", 2)]).map(\.alternate) == [false, false, false])
    }
}

@Suite struct BatteryHistoryTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    func sample(_ minutes: Double, _ percent: Int) -> BatterySample {
        BatterySample(time: start.addingTimeInterval(minutes * 60), percent: percent, watts: 6, charging: false, pluggedIn: false)
    }

    @Test func closeSamplesReplaceTheLastOne() {
        var history = BatteryHistory()
        history.append(sample(0, 80))
        history.append(sample(0.5, 79))
        history.append(sample(1, 78))
        #expect(history.samples.map(\.percent) == [79, 78])
    }

    @Test func keepsOnlyTheSpan() {
        var history = BatteryHistory()
        history.span = 3600
        for minute in stride(from: 0.0, through: 120, by: 1) { history.append(sample(minute, 50)) }
        #expect(history.samples.count == 61)
        #expect(history.samples.first?.time == start.addingTimeInterval(60 * 60))
    }

    @Test func ignoresSamplesFromThePast() {
        var history = BatteryHistory()
        history.append(sample(10, 50))
        history.append(sample(5, 60))
        #expect(history.samples.map(\.percent) == [50])
    }
}

@Suite struct ThemeTests {
    @Test("On a card in Settings the second text reads, also in a tab's track, and what is marked can be seen")
    func settingsCards() {
        let own = [0xF1ECE2, 0x777777, 0x0000FF, 0xFF5CAA].map { Palette(base: RGBA(UInt32($0)), accent: RGBA(0xFF5CAA)) }
        for palette in Palette.all + own {
            let theme = Theme(palette, style: .liquid), name = "\(palette.id) \(palette.base.hex)"
            for ground in [theme.panelFill, theme.cardFill, theme.wellFill] {
                let most = theme.text.contrast(with: ground)
                for words in [theme.quiet, theme.link] { #expect(words.contrast(with: ground) >= min(4.5, most) - 0.001, "\(name)") }
                for mark in theme.marks + [theme.mark, theme.focus] { #expect(mark.contrast(with: ground) >= min(3, most) - 0.001, "\(name)") }
            }
            #expect(theme.cardFill == theme.panelFill.mixed(with: theme.text, 0.07))
        }
        // Where a palette's own colours do, they stay.
        let ours = Theme(.named("meniscus"), style: .liquid)
        #expect(ours.quiet == ours.secondaryText && ours.mark == ours.liquid[0] && ours.marks.count == ours.liquid.count)
    }

    @Test func everyPillIsOpaqueAndEveryIDUnique() {
        #expect(Theme.all.allSatisfy { $0.pillFill.alpha == 1 })
        #expect(Set(Theme.all.map(\.id)).count == Theme.all.count)
    }

    /// Five styles that differed in their edges alone became one on 2026-12-23.
    @Test func theFiveOlderStylesAreClassic() {
        for old in ["islands", "neon", "solid", "outline", "flat", "classic"] { #expect(BarStyle(stored: old) == .classic) }
        #expect(BarStyle(stored: "liquid") == .liquid && BarStyle(stored: "wobbly") == nil)
        #expect(Look.trial("neon/nord", over: Look())?.style == .classic)
        #expect(BarStyle.classic.kit == .standard)
    }

    @Test func sixStylesAreCut() {
        #expect(BarStyle.allCases.map(\.rawValue) == ["liquid", "classic", "console", "instrument", "matrix", "blocks", "sticker", "broadsheet"])
        for style in BarStyle.allCases {
            let theme = Theme(.named("ocean"), style: style)
            #expect((theme.cut != nil) == (theme.kit == .cut) && BarStyle(stored: style.rawValue) == style)
            #expect((theme.barFill != nil) == (theme.cut?.isStrip == true) && (theme.menusFill == nil) == (theme.barFill != nil))
        }
    }

    @Test func wordsReadOnWhatACutStyleFillsWith() {
        let own = ([0x0000FF, 0x8000FF, 0x006400, 0xFF5CAA, 0x808080] as [UInt32]).map { Palette(base: RGBA(0x17132A), accent: RGBA($0)) }
        for style in BarStyle.allCases where style.cut != nil {
            for palette in Palette.all + own {
                let theme = Theme(palette, style: style)
                for colour in theme.liquid { #expect(theme.onLiquid.contrast(with: colour) >= 4.5, "\(style) \(palette.id)") }
                for index in 0 ..< 3 {
                    let field = theme.onField(index)
                    #expect(field.text.contrast(with: field.panelFill) >= 4.5 && field.secondaryText.contrast(with: field.panelFill) >= 4.5, "\(style) \(palette.id)")
                }
                #expect(theme.outline.contrast(with: theme.liquid[0]) >= 3 || theme.outline == theme.text, "\(style) \(palette.id)")
            }
        }
    }

    @Test func figuresAreMadeOfDots() {
        let one = DotFigures.dots("1")
        #expect(one?.width == 5 && one?.lit.count == 10)
        // A colon takes one column, and each has one free beside it.
        #expect(DotFigures.dots("10:09")?.width == 4 * 5 + 1 + 4)
        #expect(DotFigures.dots("9.4 W") == nil && DotFigures.dots("") == nil)
        for figure in "0123456789:%.°-–/" { #expect(DotFigures.rows[figure]?.count == 7) }
    }

    @Test func noonIsTheMiddleOfAnyDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        // An even day, one of 23 hours and one of 25.
        for (month, day) in [(6, 1), (3, 29), (10, 25)] {
            func at(_ hour: Int, _ minute: Int = 0) -> Double { Cut.gone(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!, calendar) }
            #expect(at(0) == 0 && at(12) == 0.5 && at(18) == 0.75 && at(23, 59) < 1)
        }
    }

    @Test func valuesAreReadInColumns() {
        #expect(Cut.columns([0, 1], 2) == [0.25, 0.75] && Cut.columns([0.4], 3) == [0.4, 0.4, 0.4])
        #expect(Cut.columns([], 3).isEmpty && Cut.columns([1, 2], 0).isEmpty)
        #expect(Cut.hills([10, 20]) == [0.35, 0.95] && Cut.hills([15, 15]) == [0.35, 0.35] && Cut.hills([]).isEmpty)
    }

    @Test func aPanelKeepsItsFieldAndReadsOnIt() {
        #expect(Theme.field(of: "Photos") == Theme.field(of: "Photos") && Set(["Mail", "Tools", "Heat"].map(Theme.field)).count == 3 && Theme.field(of: "") == 0)
        for palette in Palette.all {
            for style in [BarStyle.blocks, .sticker] {
                for index in 0 ..< 3 {
                    let field = Theme(palette, style: style).onField(index)
                    #expect(field.text.contrast(with: field.panelFill) >= 4.5 && field.secondaryText.contrast(with: field.panelFill) >= 4.5, "\(palette.id) \(style) \(index)")
                }
            }
        }
    }

    @Test func settingsListsEveryWidgetOnce() {
        let all = WidgetEntry.groups.flatMap(\.entries)
        #expect(Set(all).count == all.count && Set(all.map(\.symbol)).count == all.count)
        #expect(Set(all) == Set([.music, .workspaces, .timeline, .visualizer] + WidgetKind.allCases.map(WidgetEntry.tray)))
        // Longer ones would be cut off, or smaller than the rest, in letters of one width.
        #expect(all.allSatisfy { $0.line.count <= 26 && $0.title.count <= 20 })
    }

    @Test func aFigureWithItsUnitIsSplit() {
        #expect(DotFigures.split("58°C") == ("58°", "C") && DotFigures.split("11.4 GB") == ("11.4", "GB") && DotFigures.split("34%") == ("34%", ""))
        #expect(DotFigures.split("Hot") == ("", "Hot") && DotFigures.split("–") == ("–", ""))
    }

    @Test func aLevelReadsAsWordsToo() {
        let paper = Look(palette: "custom", style: .console, base: RGBA(0xFAF4E8), accent: RGBA(0x2A6FDB)).theme
        for theme in [paper, Theme(.named("gruvbox"), style: .console)] {
            for colour in [RGBA(0xFFD60A), RGBA(0x30D158), RGBA(0xFF453A)] { #expect(theme.legible(colour).contrast(with: theme.panelFill) >= 4.5) }
        }
        // What reads already stays as it is.
        #expect(Theme(.named("gruvbox"), style: .console).legible(RGBA(0xFFD60A)) == RGBA(0xFFD60A))
    }

    @Test func aPastIsReadInColumns() {
        let now = Date(timeIntervalSince1970: 100_000)
        func at(_ minutes: Double, _ value: Double) -> (time: Date, value: Double) { (now.addingTimeInterval(-minutes * 60), value) }
        #expect(Past([], until: now, span: 3600, top: 100, columns: 60).columns(4).isEmpty)
        let level = Past((0 ... 60).reversed().map { at(Double($0), 40) }, until: now, span: 3600, top: 100, columns: 60).columns(6)
        #expect(level.count == 6 && level.allSatisfy { $0.known && abs($0.height - 0.4) < 0.001 })
        // It climbs from left to right, and the half hour that nobody measured is told apart.
        let climbing = Past((0 ... 30).reversed().map { at(Double($0), 100 - Double($0)) }, until: now, span: 3600, top: 100, columns: 60).columns(4)
        #expect(climbing.map(\.known) == [false, false, true, true] && climbing[2].height < climbing[3].height)
    }

    @Test func textReadsOnLiquid() {
        let own = ([0x0000FF, 0x8000FF, 0x006400, 0xFF5CAA, 0x808080] as [UInt32]).map { Look(palette: "custom", style: .liquid, accent: RGBA($0)).theme }
        for theme in Palette.all.map({ Theme($0, style: .liquid) }) + own {
            for colour in theme.liquid { #expect(theme.onLiquid.contrast(with: colour) >= 4.5, "\(theme.name)") }
        }
        // A palette whose text reads already keeps its own glow.
        #expect(Theme(.named("ocean"), style: .liquid).liquid == Palette.named("ocean").glow)
    }

    /// Once, the first time a version that has it runs: the main design, in the colours there were.
    @Test func theSwitchToLiquidKeepsTheColoursAndHappensOnce() {
        func meet(_ palette: String?, _ style: String?, _ met: Bool = false) -> Look.Met? { Look.meeting(palette: palette, style: style, met: met) }
        #expect(meet("ocean", "neon") == .init(palette: "ocean", style: .liquid))
        #expect(meet("custom", nil) == .init(palette: "custom", style: .liquid))
        // A style without colours was Classic's.
        #expect(meet(nil, "flat") == .init(palette: "classic", style: .liquid))
        // A first start has the app's own colours.
        #expect(meet(nil, nil) == .init(palette: "meniscus", style: .liquid))
        // Who goes back to Neon stays there, through every later version.
        #expect(meet("ocean", "neon", true) == nil && meet(nil, nil, true) == nil)
    }

    /// An event's row fills with its calendar's colour, and the week with liquid, under words in the theme's own text.
    @Test func textReadsOnWhatFillsUp() {
        let calendars = ([0xFF3B30, 0xFF9500, 0xFFCC00, 0x34C759, 0x007AFF, 0xAF52DE, 0xA2845E, 0xFFFFFF, 0x000000] as [UInt32]).map { RGBA($0) }
        let own = ([0x0000FF, 0x006400, 0xFF5CAA, 0x808080] as [UInt32]).map { Look(palette: "custom", style: .liquid, accent: RGBA($0)).theme }
        for theme in Palette.all.map({ Theme($0, style: .liquid) }) + own {
            for (colours, under, most) in calendars.map({ ([$0], Theme.trayTint, 0.3) }) + [(theme.liquid, Theme.vesselTint, 0.34), (theme.liquid, 0, 0.42)] {
                reads(theme, theme.wash(colours, under: under, most: most), under, most)
            }
        }
        // As strong as it may be where there is room for it, and in its own colour.
        #expect(Theme(.named("meniscus"), style: .liquid).wash([RGBA(0x007AFF)], under: Theme.trayTint, most: 0.3) == [RGBA(0x007AFF, alpha: 0.3)])
    }

    @Test func theDayIsSeenOnAnyBackgroundOfOnesOwn() {
        for base in Self.grid {
            let theme = Look(palette: "custom", style: .liquid, base: base, accent: RGBA(0xFF5CAA)).theme
            reads(theme, theme.wash(theme.liquid, under: 0, most: 0.42), 0, 0.42)
        }
    }

    @Test func textReadsAllAlongTheLiquid() {
        for theme in Palette.all.map({ Theme($0, style: .liquid) }) + Self.grid.map({ Look(palette: "custom", style: .liquid, accent: $0).theme }) {
            for colour in along(theme.liquid) { #expect(theme.onLiquid.contrast(with: colour) >= 4.5, "\(theme.name) \(theme.accent.hex)") }
        }
    }

    /// 216 colours, from black to white.
    private static let grid: [RGBA] = stride(from: UInt32(0), through: 255, by: 51).flatMap { red in
        stride(from: UInt32(0), through: 255, by: 51).flatMap { green in stride(from: UInt32(0), through: 255, by: 51).map { RGBA(red << 16 | green << 8 | $0) } }
    }

    /// A gradient of these, from one end to the other.
    private func along(_ colours: [RGBA]) -> [RGBA] {
        colours + zip(colours, colours.dropFirst()).flatMap { one, next in stride(from: 0.03, to: 1, by: 0.03).map { one.mixed(with: next, $0) } }
    }

    /// Text reads on this wash, as well as it does beside it where that is less than it should, and the wash can be seen.
    private func reads(_ theme: Theme, _ wash: [RGBA], _ under: Double, _ most: Double) {
        let below = theme.panelFill.mixed(with: theme.text, under), least = min(4.5, theme.text.contrast(with: below)), name = "\(theme.name) \(theme.panelFill.hex)"
        for colour in along(wash) {
            #expect((0.08 ... most).contains(colour.alpha), "\(name): \(colour.alpha)")
            #expect(theme.text.contrast(with: below.mixed(with: colour.faded(1), colour.alpha)) >= least, "\(name)")
        }
    }

    @Test func liquidLeavesTheDesktopBetweenItsPieces() {
        let theme = Theme(.named("ocean"), style: .liquid, opacity: 0.4)
        #expect(theme.barFill == nil && theme.pillFill == Palette.named("ocean").base && theme.kit == .liquid)
        #expect(theme.inset == 3 && theme.padding == 6 && theme.gap == 4)
    }

    @Test func aLookToTryIsReadFromText() {
        let mine = Look(palette: "ocean", style: .classic, opacity: 0.4)
        #expect(Look.trial("liquid", over: mine) == Look(palette: "ocean", style: .liquid, opacity: 0.4))
        #expect(Look.trial("liquid/nord/1", over: mine) == Look(palette: "nord", style: .liquid, opacity: 1))
        #expect(Look.trial("wobbly", over: mine) == nil && Look.trial("liquid/nope", over: mine) == nil)
    }

    @Test func textOnTheAccentReads() {
        #expect(Theme.classic.onAccent == RGBA(0xFFFFFF))
        #expect(Theme.named("rose").onAccent == RGBA(0x000000))
        #expect(abs(RGBA(0xFFFFFF).contrast(with: RGBA(0x000000)) - 21) < 0.01)
        for theme in Theme.all {
            // On a button the glow runs across, its worst colour counts.
            for colour in theme.glow { #expect(theme.onGlow.contrast(with: colour) >= 4.5, "\(theme.name)") }
            #expect(theme.onAccent.contrast(with: theme.accent) >= 3.5, "\(theme.name)")
        }
        #expect(Theme.nord.onAccent == RGBA(0x000000))
        #expect(Theme.all.allSatisfy { !$0.opaqueBar })
    }

    @Test func textReadsInEveryPaletteAndStyle() {
        for palette in Palette.all {
            for style in BarStyle.allCases {
                let theme = Theme(palette, style: style)
                #expect(theme.text.contrast(with: theme.pillFill) >= 4.5, "\(palette.id) \(style)")
                #expect(theme.secondaryText.contrast(with: theme.pillFill) >= 4.5, "\(palette.id) \(style) \(theme.secondaryText.contrast(with: theme.pillFill))")
                // Every piece of the bar has the pill's colour, or none of its own.
                #expect([theme.menusFill, theme.itemsFill].allSatisfy { $0 == theme.pillFill || ($0 == nil && theme.barFill != nil) })
            }
        }
    }

    @Test func opacityReachesEveryPieceOnce() {
        for style in BarStyle.allCases {
            let solid = Theme(.named("synthwave"), style: style), clear = Theme(.named("synthwave"), style: style, opacity: 0.4)
            #expect(solid.tint(solid.pillFill) == solid.pillFill && !solid.isClear && solid.shade.alpha == 0)
            #expect(!clear.opaqueBar && clear.barFill?.alpha == solid.barFill.map { _ in 0.4 })
            // A piece of the bar's own colour would show twice as strong on it.
            #expect(clear.tint(clear.pillFill).alpha == (clear.barFill?.faded(1) == clear.pillFill ? 0 : 0.4), "\(style)")
            #expect(clear.shade.alpha > 0.5)
            // On a bar macOS has filled, the pieces over it stay and what is behind the items goes.
            let filled = clear.withoutBackdrop
            #expect(filled.barFill == nil && filled.itemsFill == nil && filled.menusFill == clear.menusFill)
            #expect(filled.tint(filled.pillFill).alpha == 0.4)
        }
    }

    /// Asked for on 2026-12-17: the words were too large and too bold.
    @Test func smallerTextStaysInOrderAndReadable() {
        let drawn: [CGFloat] = [8.5, 10, 10.5, 11, 12, 12.5, 13, 14, 14.5, 16, 17, 20, 28, 46, 56]
        let sizes = { (size: TextLook.Size) in drawn.map { TextLook(size: size).size($0) } }
        #expect(sizes(.large) == drawn)
        for size in [TextLook.Size.small, .medium] {
            #expect(sizes(size) == sizes(size).sorted())
            // What is small already stays as it is, and nothing goes below 9.5.
            #expect(sizes(size)[0] == 8.5 && sizes(size).dropFirst().allSatisfy { $0 >= 9.5 })
        }
        // The bar's words, and the battery's large figure, which gives up more.
        #expect(TextLook(size: .medium).size(13) == 12 && TextLook(size: .small).size(13) == 11)
        #expect(TextLook(size: .medium).size(56) == 46.5 && TextLook(size: .small).size(56) == 39)
    }

    @Test func lighterTextKeepsItsHeadings() {
        // From ultra light, 0, over regular, 3, and bold, 6, to black, 8. Liquid draws each a step heavier.
        let weights = { (bold: Bool, kit: Kit) in [3, 4, 5, 6, 7, 8].map { TextLook(isBold: bold).weight($0, kit) } }
        #expect(weights(true, .liquid) == [4, 5, 6, 7, 8, 8])
        #expect(weights(false, .liquid) == [3, 3, 4, 5, 5, 5])
        // So does every other style, which is as it was drawn without.
        for kit in [Kit.standard, .cut] {
            #expect(weights(true, kit) == [4, 5, 6, 7, 8, 8])
            #expect(weights(false, kit) == [3, 4, 5, 6, 7, 8])
        }
    }

    /// It leans on what a look is without any choice, and its window is dark.
    @Test func settingsHasOneLook() {
        let theme = Theme.settings
        #expect(theme.style == .liquid && theme.id == "meniscus" && theme.opacity == 1)
        #expect(theme.textLook == TextLook(size: .large, isBold: true))
        #expect(theme.panelFill.ink == RGBA(0xFFFFFF))
    }

    @Test func opacityStopsAtRoundNumbers() {
        #expect(Look(opacity: 0.4234).opacity == 0.4)
        #expect(Look(text: TextLook(size: .small, isBold: false)).theme.textLook == TextLook(size: .small, isBold: false))
        var look = Look()
        #expect(look.opacity == 1)
        look.opacity = 7
        #expect(look.opacity == 1)
        look.opacity = 0.049
        #expect(look.opacity == 0.05)
    }

    @Test func twoColoursMakeAWholePalette() {
        let dark = Look(palette: "custom", style: .classic, base: RGBA(0x101828), accent: RGBA(0xFF0000)).theme
        #expect(dark.pillFill == RGBA(0x101828) && dark.text.contrast(with: RGBA(0x000000)) > 15)
        #expect(Look(palette: "custom", base: RGBA(0xFAF4E8)).theme.text.contrast(with: RGBA(0xFFFFFF)) > 12)
        #expect(dark.glow[1] == RGBA(0xFF0000) && Set(dark.glow).count == 3)
    }

    @Test func coloursTurnAndSave() {
        #expect(RGBA(0xFF0000).turned(120) == RGBA(0x00FF00))
        #expect(RGBA(0xFF0000).turned(-120) == RGBA(0x0000FF))
        #expect(RGBA(0x808080).turned(90) == RGBA(0x808080))
        #expect(RGBA(hex: RGBA(0x17A2F0).hex) == RGBA(0x17A2F0))
        #expect(RGBA(hex: "nope") == nil && RGBA(hex: "12345") == nil)
    }

    @Test func aStyleOnceChosenOutlivesThePalette() {
        #expect(Look(palette: "nord").theme.style == .classic && Look(palette: "meniscus").theme.style == .liquid)
        #expect(Look(palette: "nord", style: .liquid).theme.style == .liquid)
    }

    @Test func unknownNamesFallBackToClassic() {
        #expect(Theme.named("nope") == .classic)
        #expect(Theme.named(nil) == .classic)
        #expect(Theme.named("nord") == .nord)
    }
}

@Suite struct PowerReadingTests {
    @Test func thePowerComesFromTheAdapterTheBatteryOrBoth() {
        let adapter = PowerReading.Adapter(watts: 13.5, limit: 15)
        #expect(PowerReading(system: 9, adapter: nil, battery: -9, charging: false).source == .battery)
        #expect(PowerReading(system: 11, adapter: adapter, battery: 40, charging: true).source == .adapter)
        #expect(PowerReading(system: 7, adapter: adapter, battery: -0.2, charging: false).source == .adapter)
        // A small adapter and a busy Mac (read 2026-12-16): 27.7 W used, 13.5 W coming in.
        #expect(PowerReading(system: 27.7, adapter: adapter, battery: -14.3, charging: false).source == .both)
    }

    @Test func aHistoryFromBeforeTemperaturesStillOpens() throws {
        let old = #"{"time":0,"percent":80,"watts":7.2,"charging":false,"pluggedIn":true}"#
        let sample = try JSONDecoder().decode(BatterySample.self, from: Data(old.utf8))
        #expect(sample.temperature == nil && sample.percent == 80)
    }
}

@Suite struct SpectrumTests {
    private func played(_ powers: [Double]?, for seconds: Double, from start: Spectrum = Spectrum()) -> Spectrum {
        var spectrum = start
        for _ in 0 ..< Int(seconds * 30) { spectrum.take(powers, after: 1.0 / 30) }
        return spectrum
    }

    @Test func everyBandHasStepsOfItsOwn() {
        for rate in [16000.0, 44100, 48000, 96000] {
            let steps = Spectrum.steps(rate: rate, size: 2048)
            #expect(steps.count == Spectrum.count)
            #expect(steps.allSatisfy { !$0.isEmpty && $0.lowerBound >= 1 && $0.upperBound <= 1024 }, "\(rate)")
            #expect(zip(steps, steps.dropFirst()).allSatisfy { $0.lowerBound <= $1.lowerBound })
        }
    }

    @Test func quietMusicFillsItLikeLoudMusic() {
        let loud = (0 ..< Spectrum.count).map { pow(10, -1 - Double($0) * 0.05) }, quiet = loud.map { $0 / 1000 }
        let one = played(loud, for: 3), other = played(quiet, for: 3)
        #expect(one.thirds[0] > 0.6 && one.presence > 0.95)
        #expect(zip(one.bands, other.bands).allSatisfy { abs($0 - $1) < 0.02 })
        #expect((one.bands + one.thirds).allSatisfy { (0 ... 1).contains($0) })
    }

    @Test func restsWhenNothingIsHeard() {
        #expect(Spectrum().isResting)
        // A hiss far below any music, and a tap that gives only zeros.
        #expect(played([Double](repeating: 1e-9, count: Spectrum.count), for: 5).isResting)
        let music = played([Double](repeating: 0.01, count: Spectrum.count), for: 2)
        #expect(!music.isResting)
        #expect(!played([Double](repeating: 0, count: Spectrum.count), for: 1, from: music).isResting)
        #expect(played(nil, for: 10, from: music).isResting)
    }

    @Test func aBeatJumpsAndFallsOff() {
        let soft = (0 ..< Spectrum.count).map { $0 < 8 ? 1e-5 : 1e-2 }, kick = (0 ..< Spectrum.count).map { _ in 1e-2 }
        var spectrum = played(soft, for: 3)
        #expect(spectrum.beat < 0.1)
        spectrum = played(kick, for: 0.1, from: spectrum)
        #expect(spectrum.beat > 0.4)
        #expect(played(kick, for: 2, from: spectrum).beat < 0.1)
    }

    @Test func theSeaRisesWithTheMusicAndLiesLowAfterIt() {
        #expect(Spectrum().sea == 0.07)
        let bass = (0 ..< Spectrum.count).map { $0 < 10 ? 0.1 : 1e-9 }
        // Weaker the higher it goes, as music is: every band is full then.
        let all = (0 ..< Spectrum.count).map { pow(10, -0.055 * Double($0)) }
        #expect(played(bass, for: 2).sea > 0.15)
        // Middle and treble lift it too, each by a good part.
        let noTreble = all.enumerated().map { $0 < 21 ? $1 : 1e-12 }
        #expect(played(noTreble, for: 4).sea > played(bass, for: 4).sea + 0.03)
        #expect(played(all, for: 4).sea > played(noTreble, for: 4).sea + 0.03)
        var spectrum = Spectrum(), before = spectrum.sea
        // Ten minutes as loud as it gets, then silence. It never jumps, at thirty pictures a second.
        for moment in 0 ..< 30 * 615 {
            spectrum.take(moment < 30 * 600 ? all : nil, after: 1.0 / 30)
            #expect((0.07 ... 0.30).contains(spectrum.sea) && abs(spectrum.sea - before) < 0.005)
            before = spectrum.sea
            if moment == 30 * 600 - 1 { #expect(spectrum.sea > 0.25) }
        }
        #expect(spectrum.isResting && spectrum.sea - 0.07 < 0.001)
        // And as soon as it counts as resting, as the picture stays from then on.
        spectrum = played(all, for: 5)
        while !spectrum.isResting { spectrum.take(nil, after: 1.0 / 30) }
        #expect(spectrum.sea - 0.07 < 0.001)
    }

    /// After the Mac slept, or with a clock set back.
    @Test func anOddPauseChangesNothingMuch() {
        var spectrum = played([Double](repeating: 0.01, count: Spectrum.count), for: 2)
        let before = spectrum
        spectrum.take([Double](repeating: 0.01, count: Spectrum.count), after: -40)
        spectrum.take([Double](repeating: 0.01, count: Spectrum.count), after: 9000)
        #expect(zip(before.bands, spectrum.bands).allSatisfy { abs($0 - $1) < 0.02 })
    }
}

private extension Theme {
    /// With a bar of its own colour, from one end to the other.
    static let strip = Theme(.named("nord"), style: .console)
}
