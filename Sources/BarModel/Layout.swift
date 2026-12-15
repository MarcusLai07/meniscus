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
    public static func snapshots(
        items: [(id: ItemID, raw: RawItem)], menus: [CGRect], displays: [DisplayInfo],
        remembered: [UInt32: MenuSpans] = [:]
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
            for (id, raw) in items {
                guard let home = home(of: raw.frame, in: displays) else { continue }
                let source: Source = home.id == display.id ? .read : .inferred
                let frame = source == .read ? raw.frame : place(raw.frame, from: home, on: display)
                // A narrower bar may have pushed an inferred item behind the notch or into
                // overflow; don't pretend to know where it is (4.1).
                if source == .inferred, frame.minX < display.itemArea.lowerBound { continue }
                placed.append(Item(id: id, pid: raw.pid, title: raw.title, frame: frame,
                                   source: source, kind: Identity.kind(of: id)))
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
                               menus: spans?.all, appMenus: spans?.app, menusSource: source)
        }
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
    static func focusedDisplay(items: [CGRect], menus: [CGRect], displays: [DisplayInfo]) -> DisplayInfo? {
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
