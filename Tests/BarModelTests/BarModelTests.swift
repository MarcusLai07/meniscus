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
               remembered: [UInt32: ClosedRange<CGFloat>] = [:]) -> [BarSnapshot] {
    let ids = Identity.assign(raw, displays: displays)
    return Layout.snapshots(items: Array(zip(ids, raw)).map { (id: $0.0, raw: $0.1) }, menus: menus,
                            displays: displays, remembered: remembered)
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
                             remembered: [builtIn.id: -1460 ... -1100, external.id: 10...300])
        #expect(bars.first { $0.display.id == builtIn.id }?.menus == -1460 ... -1100)
        #expect(bars.first { $0.display.id == external.id }?.menus == 10...633)
    }
}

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
        let theme = Theme.nord
        let pill = Plan.pillFrame(bar, run: Plan.statusRun(bar)!, theme: theme)
        let shapes = Plan.backdrop(bar, theme: theme, pill: pill)
        #expect(shapes.map(\.id) == ["bar", "items-0", "items-1"])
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
        #expect(Plan.groups(items) == [100...180])
        #expect(Plan.groups(Array(items.prefix(2)) + [items[2].moved(by: 10)]) == [100...138, 170...190])
    }

    @Test func theMenusShapeStopsBeforeTheNotch() throws {
        let built = snapshots(externalBar, menus: [CGRect(x: 10, y: 0, width: 890, height: 30)])
            .first { $0.display.id == builtIn.id }!
        let menus = try #require(Plan.backdrop(built, theme: .nord, pill: nil).first { $0.role == .menus })
        #expect(menus.rect.maxX == -824.5 - Theme.nord.gap)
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
    @Test func everyPillIsOpaqueAndEveryIDUnique() {
        #expect(Theme.all.allSatisfy { $0.pillFill.alpha == 1 })
        #expect(Set(Theme.all.map(\.id)).count == Theme.all.count)
    }

    @Test func unknownNamesFallBackToClassic() {
        #expect(Theme.named("nope") == .classic)
        #expect(Theme.named(nil) == .classic)
        #expect(Theme.named("nord") == .nord)
    }
}
