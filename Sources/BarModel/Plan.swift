// Where things are drawn, given a snapshot and a theme (docs/ENGINE.md 4.2, 4.3). Pure.

import CoreGraphics

/// A shape the backdrop draws behind the real items.
public struct BarShape: Hashable, Sendable, Identifiable {
    public enum Role: Hashable, Sendable { case bar, menus, items }

    public var id: String
    public var role: Role
    public var rect: CGRect

    public init(id: String, role: Role, rect: CGRect) {
        self.id = id
        self.role = role
        self.rect = rect
    }
}

/// The run of Apple's Battery, Control Center and Clock at the right of the bar, which the
/// status pill covers.
public struct StatusRun: Hashable, Sendable {
    public var items: [Item]
    /// The item just left of the run, which the pill must not cover.
    public var left: Item?
    /// The item just right of the run, if any.
    public var right: Item?

    public var rect: CGRect { items.map(\.frame).reduce(items[0].frame) { $0.union($1) } }
    public func item(_ kind: Kind) -> Item? { items.first { $0.kind == kind } }
}

/// The cover over the app's own menus and the "⋯" button on it (docs/ENGINE.md 4.7).
public struct MenusCover: Hashable, Sendable {
    public var rect: CGRect
    public var button: CGRect

    public init(rect: CGRect, button: CGRect) {
        self.rect = rect
        self.button = button
    }
}

public enum Plan {
    public static let pillKinds: Set<Kind> = [.battery, .controlCenter, .clock]
    public static let menusButtonWidth: CGFloat = 30
    /// Items further apart than this are drawn in separate shapes. Apple's items sit 16 pt
    /// apart; other apps' items touch.
    public static let groupGap: CGFloat = 24

    /// The rightmost item the pill replaces, and its neighbours of the same kinds. Anything
    /// else between them breaks the run, so a real item is never covered by accident.
    public static func statusRun(_ snapshot: BarSnapshot) -> StatusRun? {
        let items = snapshot.items
        guard let last = items.lastIndex(where: { pillKinds.contains($0.kind) }) else { return nil }
        var first = last
        while first > 0, pillKinds.contains(items[first - 1].kind) { first -= 1 }
        return StatusRun(
            items: Array(items[first...last]),
            left: first > 0 ? items[first - 1] : nil,
            right: last + 1 < items.count ? items[last + 1] : nil
        )
    }

    /// The pill: the run plus the theme's padding, kept off its neighbours and the edge.
    public static func pillFrame(_ snapshot: BarSnapshot, run: StatusRun, theme: Theme) -> CGRect {
        let bar = snapshot.display.barRect
        var lower = run.rect.minX - theme.padding
        var upper = run.rect.maxX + theme.padding
        if let left = run.left { lower = max(lower, left.frame.maxX + 1) }
        if let right = run.right { upper = min(upper, right.frame.minX - 1) }
        lower = max(lower, snapshot.display.itemArea.lowerBound)
        upper = min(upper, bar.maxX - 1)
        return CGRect(x: lower.rounded(.down), y: bar.minY + theme.inset,
                      width: (upper - lower).rounded(.up), height: bar.height - 2 * theme.inset)
    }

    /// The cover over the app's titles, leaving the Apple menu (4.7). It never reaches the
    /// notch or the first item to its right, so it steps back from anything the expanded
    /// overflow draws beside the menus (006 D), which Accessibility lists as items.
    ///
    /// On a theme with an opaque bar the cover is plain bar, so it takes all the room up to
    /// there: a longer menu never shows, even before it has been read. Otherwise it is a pill
    /// sized to the titles, drawn only where they were read (D5). The same goes for an opaque
    /// bar that may show items nobody listed: covering its "empty" part could hide them.
    public static func menusCover(_ snapshot: BarSnapshot, theme: Theme) -> MenusCover? {
        guard let app = snapshot.appMenus, let source = snapshot.menusSource else { return nil }
        let display = snapshot.display
        let bar = display.barRect
        let lower = app.lowerBound.rounded(.down)
        var free = bar.maxX
        if let notch = display.notch, notch.lowerBound > lower { free = min(free, notch.lowerBound) }
        if let first = snapshot.items.first(where: { $0.frame.maxX > lower }) {
            free = min(free, first.frame.minX - theme.padding - theme.gap)
        }
        var upper = free
        if !theme.opaqueBar || !snapshot.itemsComplete {
            guard source == .read else { return nil }
            upper = min(app.upperBound + theme.padding, free)
        }
        upper = upper.rounded(.down)
        guard upper - lower >= menusButtonWidth else { return nil }

        let top = bar.minY + theme.inset
        let height = bar.height - 2 * theme.inset
        let rect = theme.opaqueBar
            ? CGRect(x: lower, y: bar.minY, width: upper - lower, height: bar.height)
            : CGRect(x: lower, y: top, width: upper - lower, height: height)
        return MenusCover(rect: rect, button: CGRect(x: lower, y: top, width: menusButtonWidth, height: height))
    }

    /// The backdrop's shapes: the bar fill, the menus' shape and one shape per group of
    /// items the pill doesn't cover. With the app menus covered, the menus' shape keeps only
    /// the Apple menu; hidden items leave the groups, which re-form around their covers and
    /// keep a gap clear of them, as of the pill.
    public static func backdrop(_ snapshot: BarSnapshot, theme: Theme, pill: CGRect?, cover: CGRect? = nil,
                                hidden: [HiddenRun] = []) -> [BarShape] {
        let display = snapshot.display
        let bar = display.barRect
        let top = bar.minY + theme.inset
        let height = bar.height - 2 * theme.inset
        var shapes: [BarShape] = []

        if theme.barFill != nil {
            shapes.append(BarShape(id: "bar", role: .bar, rect: bar))
        }
        if theme.menusFill != nil, let menus = snapshot.menus {
            let lower = max(menus.lowerBound - theme.padding, bar.minX + theme.gap)
            var upper = menus.upperBound + theme.padding
            if let notch = display.notch { upper = min(upper, notch.lowerBound - theme.gap) }
            if let cover { upper = min(upper, cover.minX - theme.gap) }
            if upper - lower > 4 {
                shapes.append(BarShape(id: "menus", role: .menus,
                                    rect: CGRect(x: lower, y: top, width: upper - lower, height: height)))
            }
        }
        if theme.itemsFill != nil {
            let covered = Set(statusRun(snapshot)?.items.map(\.id) ?? [])
            let hiddenIDs = Set(hidden.flatMap { $0.items.map(\.id) })
            let rest = snapshot.items.filter { !covered.contains($0.id) && !hiddenIDs.contains($0.id) }
            for (index, group) in groups(rest).reversed().enumerated() {
                var lower = group.lowerBound - theme.padding
                var upper = group.upperBound + theme.padding
                if let notch = display.notch {
                    if group.lowerBound >= notch.upperBound { lower = max(lower, notch.upperBound) }
                    if group.upperBound <= notch.lowerBound { upper = min(upper, notch.lowerBound) }
                }
                if let pill, group.upperBound <= pill.minX { upper = min(upper, pill.minX - theme.gap) }
                // A cover meets its shown neighbour inside their 1–2 pt overlap.
                for run in hidden {
                    if group.upperBound <= run.rect.minX + 2 { upper = min(upper, run.rect.minX - theme.gap) }
                    if group.lowerBound >= run.rect.maxX - 2 { lower = max(lower, run.rect.maxX + theme.gap) }
                }
                lower = max(lower, bar.minX)
                upper = min(upper, bar.maxX)
                guard upper - lower > 4 else { continue }
                shapes.append(BarShape(id: "items-\(index)", role: .items,
                                    rect: CGRect(x: lower, y: top, width: upper - lower, height: height)))
            }
        }
        return shapes
    }

    /// Spans of items that sit together, split by gaps wider than `groupGap`. The notch
    /// (179 pt) is always wider, so items on either side of it never share a shape.
    static func groups(_ items: [Item]) -> [ClosedRange<CGFloat>] {
        var spans: [ClosedRange<CGFloat>] = []
        for item in items.sorted(by: { $0.frame.minX < $1.frame.minX }) {
            let frame = item.frame
            if let current = spans.last, frame.minX - current.upperBound <= groupGap {
                spans[spans.count - 1] = current.lowerBound...max(current.upperBound, frame.maxX)
            } else {
                spans.append(frame.minX...frame.maxX)
            }
        }
        return spans
    }
}
