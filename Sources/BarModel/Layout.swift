// Turns one Accessibility read into a snapshot per display (docs/ENGINE.md 4.1). Pure.
//
// Accessibility describes only the display with focus (research 005 A). Every bar draws the
// same items at the same distances from its right edge, so the other bars' items are inferred
// from those distances. Menus differ: each bar shows the menus of the app last active on its
// own display (seen live 2026-12-14), so another bar uses the menus last read there, and only
// falls back to the focused bar's menus at the same distance from its left edge.

import CoreGraphics

public enum Layout {
    /// - Parameter menus: the front app's titles as read, the Apple menu first.
    /// - Parameter remembered: menus last read on each display, by display id.
    /// - Parameter lastItems: items last read on each display, by display id.
    public static func snapshots(
        items: [(id: ItemID, raw: RawItem)], menus: [CGRect], displays: [DisplayInfo],
        remembered: [UInt32: MenuSpans] = [:], lastItems: [UInt32: [Item]] = [:]
    ) -> [BarSnapshot] {
        guard !displays.isEmpty else { return [] }
        let focused = focusedDisplay(items: items.map(\.raw.frame), menus: menus, displays: displays)
        let read = readMenus(menus, displays: displays)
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
                               menus: spans?.all, appMenus: spans?.app, menusSource: source, itemsComplete: complete)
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

    public static func barPlace(of display: CGRect, bars: [CGRect], displays: [CGRect]) -> BarPlace {
        func sits(_ bar: CGRect, on frame: CGRect) -> Bool {
            abs(bar.minX - frame.minX) < 1 && abs(bar.width - frame.width) < 1
        }
        if let bar = bars.first(where: { sits($0, on: display) }) { return .home(dy: bar.minY - display.minY) }
        let passing = bars.contains { bar in
            abs(bar.width - display.width) < 1 && abs(bar.minY - display.minY) < 1 && !displays.contains { sits(bar, on: $0) }
        }
        return passing ? .passing : .away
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
    /// Apple menu (007 A); the rest are the app's own.
    public static func readMenus(_ menus: [CGRect], displays: [DisplayInfo])
        -> (display: UInt32, spans: MenuSpans)?
    {
        guard let first = menus.first, let home = home(of: first, in: displays),
              let all = span(menus)
        else { return nil }
        return (home.id, MenuSpans(all: all, app: span(Array(menus.dropFirst()))))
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
