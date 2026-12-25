// Turns one Accessibility read into a snapshot per display (docs/ENGINE.md 4.1). Pure.
//
// Accessibility describes only the display with focus (research 005 A). Every bar draws the
// same items at the same distances from its right edge, so the other bars' items are inferred
// from those distances. Menus differ: each bar shows the menus of the app last active on its
// own display (seen live 2026-12-14), so another bar uses the menus last read there, and only
// falls back to the focused bar's menus at the same distance from its left edge.

import CoreGraphics

/// A window that another app floats over a bar at the very level of our covers, such as an island around the notch.
public struct FloatingIsland: Equatable {
    /// Its number for the window server.
    public var window: Int
    public var frame: CGRect
    /// One of our covers lies over it.
    public var covered: Bool

    public init(window: Int, frame: CGRect, covered: Bool = false) { (self.window, self.frame, self.covered) = (window, frame, covered) }
}

public enum Layout {
    /// The one the covers of this bar go right under: the lowest, so that they hide none. `islands` are from front to back. Where
    /// macOS draws each icon in such a window too, those aren't islands: they are what a cover is for.
    public static func island(_ islands: [FloatingIsland], on snapshot: BarSnapshot) -> FloatingIsland? {
        let here = islands.filter { island in
            island.frame.intersects(snapshot.display.barRect)
                && !snapshot.items.contains { abs($0.frame.minX - island.frame.minX) < 3 && abs($0.frame.maxX - island.frame.maxX) < 3 }
        }
        guard var lowest = here.last else { return nil }
        lowest.covered = here.contains(where: \.covered)
        return lowest
    }

    /// - Parameter menus: the front app's titles as read, the Apple menu first.
    /// - Parameter names: the names of those titles.
    /// - Parameter remembered: menus last read on each display, by display id.
    /// - Parameter lastItems: items last read on each display, by display id.
    public static func snapshots(
        items: [(id: ItemID, raw: RawItem)], menus: [CGRect], names: [String] = [], displays: [DisplayInfo],
        remembered: [UInt32: MenuSpans] = [:], lastItems: [UInt32: [Item]] = [:]
    ) -> [BarSnapshot] {
        guard !displays.isEmpty else { return [] }
        let focused = focusedDisplay(items: items.map(\.raw.frame), menus: menus, displays: displays)
        let read = readMenus(menus, names: names, displays: displays)
        // The read menus moved to another bar at the same distance from its left edge, for
        // bars never read.
        func carried(to display: DisplayInfo) -> MenuSpans? {
            guard let read, let home = displays.first(where: { $0.id == read.display }) else { return nil }
            func move(_ span: ClosedRange<CGFloat>) -> ClosedRange<CGFloat>? {
                let lower = span.lowerBound - home.frame.minX + display.frame.minX
                var upper = span.upperBound - home.frame.minX + display.frame.minX
                if let notch = display.notch { upper = min(upper, notch.lowerBound) }
                return upper > lower ? lower...upper : nil
            }
            guard let all = move(read.spans.all) else { return nil }
            return MenuSpans(all: all, app: read.spans.app.flatMap(move))
        }

        return displays.map { display in
            var placed: [Item] = []
            var complete = true
            if display.id == focused?.id {
                for (id, raw) in items {
                    guard let home = home(of: raw.frame, in: displays) else { continue }
                    let source: Source = home.id == display.id ? .read : .inferred
                    let frame = source == .read ? raw.frame : place(raw.frame, from: home, on: display)
                    if source == .inferred, frame.minX < display.itemArea.lowerBound { continue }
                    placed.append(Item(id: id, pid: raw.pid, title: raw.title, frame: frame,
                                       source: source, kind: Identity.kind(of: id)))
                }
            } else {
                (placed, complete) = infer(items, on: display, displays: displays, last: lastItems[display.id])
            }
            var spans: MenuSpans?
            var source: Source?
            if let read, read.display == display.id {
                (spans, source) = (read.spans, .read)
            } else if let last = remembered[display.id] {
                (spans, source) = (last, .read)
            } else if let moved = carried(to: display) {
                (spans, source) = (moved, .inferred)
            }
            return BarSnapshot(display: display, focused: display.id == focused?.id, items: placed,
                               menus: spans?.all, appMenus: spans?.app, titles: spans?.titles ?? [], menusSource: source, itemsComplete: complete)
        }
    }

    /// How near the notch an inferred item is no longer trusted on a bar that ran out of
    /// room: the system then needs space for its own indicator. Seen on 2026-12-15: an item
    /// 40 pt from the notch had gone into overflow, one 69 pt from it had stayed.
    static let overflowRoom: CGFloat = 64

    /// The items of a bar without focus. Each bar has its own overflow (seen live: the notched
    /// bar kept nine items in it that the wide one showed), so the read bar's list is neither
    /// all of this bar's items nor only those: what this bar showed when it was last read
    /// fills both gaps.
    private static func infer(_ items: [(id: ItemID, raw: RawItem)], on display: DisplayInfo, displays: [DisplayInfo],
                              last: [Item]?) -> (items: [Item], complete: Bool)
    {
        var placed: [Item] = []
        var ranOut = false
        // Expanded, the read bar draws its overflow left of the indicator, where positions say
        // nothing about another bar; collapsed, those items aren't listed at all.
        let indicator = items.first { if case .overflow = Identity.kind(of: $0.id) { true } else { false } }
        let readHidesSome = indicator != nil
        for (id, raw) in items {
            let kind = Identity.kind(of: id)
            if let indicator, raw.frame.minX <= indicator.raw.frame.minX { continue }
            guard let home = home(of: raw.frame, in: displays) else { continue }
            let frame = place(raw.frame, from: home, on: display)
            guard frame.minX >= display.itemArea.lowerBound else {
                ranOut = true
                continue
            }
            placed.append(Item(id: id, pid: raw.pid, title: raw.title, frame: frame, source: .inferred, kind: kind))
        }

        let overflowed = last?.contains { if case .overflow = $0.kind { true } else { false } } ?? false
        if overflowed, let last {
            let shown = Set(last.map(\.id))
            placed.removeAll { !shown.contains($0.id) }
        } else if ranOut {
            placed.removeAll { $0.frame.minX < display.itemArea.lowerBound + overflowRoom }
        }
        guard let last else { return (placed, !readHidesSome) }

        // Add what this bar showed and the read one doesn't list, moved along with the
        // leftmost item both have. An item the read bar would list if it still existed is gone.
        let here = Set(placed.map(\.id))
        let read = Set(items.map(\.id))
        var shift: CGFloat = 0
        if let anchor = last.filter({ here.contains($0.id) }).min(by: { $0.frame.minX < $1.frame.minX }),
           let now = placed.first(where: { $0.id == anchor.id }) {
            shift = now.frame.minX - anchor.frame.minX
        }
        for item in last where !here.contains(item.id) {
            let isIndicator = if case .overflow = item.kind { true } else { false }
            guard isIndicator || readHidesSome || (overflowed && read.contains(item.id)) else { continue }
            var moved = item
            moved.source = .inferred
            moved.frame.origin.x += shift
            placed.append(moved)
        }
        return (placed, true)
    }

    /// What a bar without focus showed when it was last read, in the order just read on the
    /// bar with focus: every bar shares one order (research 010 C), so an item moved on one
    /// has moved on all. `read` is everything read, in any order.
    public static func reordered(_ last: [Item], on display: DisplayInfo, by read: [Item], on focused: DisplayInfo) -> [Item] {
        func isIndicator(_ item: Item) -> Bool { if case .overflow = item.kind { true } else { false } }
        let listed = read.filter { Arrange.onBar($0, focused.barRect) }.sorted { $0.frame.minX < $1.frame.minX }
        let mine = last.filter { !isIndicator($0) }.sorted { $0.frame.minX < $1.frame.minX }
        if let indicator = last.first(where: isIndicator) {
            // This bar has an overflow of its own, so it shows the last items of the order, and
            // a move can change which those are. Only a bar that shows everything says so.
            guard !listed.contains(where: isIndicator),
                  listed.suffix(mine.count).map(\.id) != mine.map(\.id) else { return last }
            var shown = listed.map { item -> Item in
                var item = item
                (item.frame, item.source) = (place(item.frame, from: focused, on: display), .inferred)
                return item
            }
            shown.removeAll { $0.frame.minX < display.itemArea.lowerBound + overflowRoom }
            if let first = shown.first, shown.count < listed.count {
                var mark = indicator
                mark.frame.origin.x = first.frame.minX - indicatorStep
                shown.insert(mark, at: 0)
            }
            return shown
        }

        let shared = Set(listed.map(\.id)).intersection(mine.map(\.id))
        var inOrder = listed.map(\.id).filter(shared.contains)
        var next = mine.map(\.id).map { shared.contains($0) ? inOrder.removeFirst() : $0 }
        // A collapsed overflow holds the leftmost items, so one that isn't listed is left of all that are.
        if listed.contains(where: { $0.kind == .overflow(expanded: false) }), let first = next.firstIndex(where: shared.contains) {
            let late = next[first...].filter { !shared.contains($0) }
            next.removeAll(where: late.contains)
            next.insert(contentsOf: late, at: first)
        }
        guard next != mine.map(\.id) else { return last }

        // Only what lies between the items that kept their places moves. Some apps keep room
        // around their icon, so a gap seen on either bar is better than the rule.
        let items = Dictionary(uniqueKeysWithValues: mine.map { ($0.id, $0) })
        var result = next.map { items[$0]! }
        func gap(_ left: Item, _ right: Item) -> CGFloat {
            for bar in [listed, mine] {
                guard let at = bar.firstIndex(where: { $0.id == left.id }), at + 1 < bar.count, bar[at + 1].id == right.id
                else { continue }
                let seen = bar[at + 1].frame.minX - bar[at].frame.maxX
                // More than that is the notch.
                if seen < 40 { return seen }
            }
            return margin(left) + margin(right)
        }
        var upper = mine.count
        while upper > 0, next[upper - 1] == mine[upper - 1].id { upper -= 1 }
        var lower = 0
        while lower < upper, next[lower] == mine[lower].id { lower += 1 }
        for index in (lower..<upper).reversed() {
            let end = index + 1 < result.count ? result[index + 1].frame.minX - gap(result[index], result[index + 1])
                : mine[index].frame.maxX
            result[index].frame.origin.x = end - result[index].frame.width
            result[index].source = .inferred
        }
        return result
    }

    /// The remembered items whose apps run. One that restarted has a new process and the same
    /// items, which another bar's overflow may keep us from reading (seen live 2026-12-15).
    public static func living(_ last: [Item], apps: [(pid: Int32, owner: String)]) -> [Item] {
        let alive = Set(apps.map(\.pid))
        return last.compactMap { item in
            if alive.contains(item.pid) { return item }
            guard let app = apps.first(where: { $0.owner == item.id.owner }) else { return nil }
            var item = item
            item.pid = app.pid
            return item
        }
    }

    /// The room an item usually keeps on each side: Apple's sit 16 pt apart, other apps'
    /// overlap by 2 pt, and one of each is 7 pt apart.
    private static func margin(_ item: Item) -> CGFloat {
        if case .apple = item.kind { 8 } else { -1 }
    }

    /// How far left of the first item the overflow indicator starts.
    private static let indicatorStep: CGFloat = 24

    /// Where a display's bar is now, from the system's bar windows.
    public enum BarPlace: Equatable, Sendable {
        /// On its display; `dy` is negative while an auto-hidden bar slides in or out.
        case home(dy: CGFloat)
        /// Sliding sideways with its Space (seen live 2026-12-15: for about 0.9 s the bar
        /// windows of every Space pass by). The system carries our windows along, so there is
        /// nothing to do until one lands.
        case passing
        /// Not on screen: auto-hidden, or a full-screen Space without a bar.
        case away
    }

    /// Whether a bar is a display's own: at its top, or sliding in or out just above that. Another display can
    /// be above with the same left edge.
    public static func sits(_ bar: CGRect, on display: CGRect) -> Bool {
        abs(bar.minX - display.minX) < 1 && abs(bar.width - display.width) < 1
            && bar.minY > display.minY - bar.height - 1 && bar.minY < display.minY + 1
    }

    public static func barPlace(of display: CGRect, bars: [CGRect], displays: [CGRect]) -> BarPlace {
        if let bar = bars.first(where: { sits($0, on: display) }) { return .home(dy: bar.minY - display.minY) }
        return slides(by: display, bars: bars, displays: displays) ? .passing : .away
    }

    /// Whether a bar as wide as this display's is on its way past it, with a desktop that slides. At the last step the next one
    /// is home already.
    public static func slides(by display: CGRect, bars: [CGRect], displays: [CGRect]) -> Bool {
        bars.contains { bar in
            abs(bar.width - display.width) < 1 && abs(bar.minY - display.minY) < 1 && !displays.contains { sits(bar, on: $0) }
        }
    }

    /// True when one read caught two bars: Accessibility describes the bar with focus, and
    /// while focus moves, what is read first is still on the old one (seen live 2026-12-15:
    /// the Apple menu on one display and the other titles on the next). Items another menu
    /// bar manager parks away from the bars don't count.
    public static func torn(items: [CGRect], menus: [CGRect], displays: [DisplayInfo]) -> Bool {
        var homes: Set<UInt32> = []
        for frame in items + menus where frame.width > 0 {
            let centre = CGPoint(x: frame.midX, y: frame.midY)
            if let display = displays.first(where: { $0.barRect.contains(centre) }) { homes.insert(display.id) }
        }
        return homes.count > 1
    }

    /// The front app's menus as read, and the display they are on. The first title is the
    /// Apple menu (007 A); the rest are the app's own. Off the side of every display, as while a desktop
    /// slides away with its bar, they are none's: the menus read before stay.
    public static func readMenus(_ menus: [CGRect], names: [String] = [], displays: [DisplayInfo])
        -> (display: UInt32, spans: MenuSpans)?
    {
        guard let first = menus.first, let home = home(of: first, in: displays),
              (home.frame.minX ... home.frame.maxX).contains(first.midX), let all = span(menus)
        else { return nil }
        let titles = names.count == menus.count
            ? zip(names, menus).dropFirst().map { BarTitle(name: $0, span: $1.minX...$1.maxX) } : []
        return (home.id, MenuSpans(all: all, app: span(Array(menus.dropFirst())), titles: titles))
    }

    private static func span(_ frames: [CGRect]) -> ClosedRange<CGFloat>? {
        guard let lower = frames.map(\.minX).min(), let upper = frames.map(\.maxX).max(), upper > lower
        else { return nil }
        return lower...upper
    }

    /// The display a rectangle belongs to: the one holding its centre, else the nearest.
    static func home(of rect: CGRect, in displays: [DisplayInfo]) -> DisplayInfo? {
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        if let inside = displays.first(where: { $0.frame.contains(centre) }) { return inside }
        return displays.min { distance($0.frame, centre) < distance($1.frame, centre) }
    }

    /// The display Accessibility described: the one holding most items, else the menus'.
    public static func focusedDisplay(items: [CGRect], menus: [CGRect], displays: [DisplayInfo]) -> DisplayInfo? {
        var counts: [UInt32: Int] = [:]
        for frame in items {
            if let display = home(of: frame, in: displays) { counts[display.id, default: 0] += 1 }
        }
        if let best = counts.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }) {
            return displays.first { $0.id == best.key }
        }
        return menus.first.flatMap { home(of: $0, in: displays) }
    }

    /// Same distance from the right edge, same height within the bar.
    static func place(_ frame: CGRect, from home: DisplayInfo, on display: DisplayInfo) -> CGRect {
        let fromRight = home.frame.maxX - frame.minX
        let middle = (frame.midY - home.frame.minY) / max(home.barHeight, 1)
        let y = display.frame.minY + middle * display.barHeight - frame.height / 2
        return CGRect(x: display.frame.maxX - fromRight, y: y, width: frame.width, height: frame.height)
    }

    private static func distance(_ rect: CGRect, _ point: CGPoint) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return dx * dx + dy * dy
    }
}
