// Where things are drawn, given a snapshot and a theme (docs/ENGINE.md 4.2, 4.3). Pure.

import CoreGraphics

/// A shape the backdrop draws behind the real items.
public struct BarShape: Hashable, Sendable, Identifiable {
    public enum Role: Hashable, Sendable { case bar, menus, items }

    public var id: String
    public var role: Role
    public var rect: CGRect
    /// What is beside it, for a look whose pieces follow that (`BarPieces`); nil for a plain box.
    public var sides: Sides?
    /// It isn't see-through while a panel pours out of it, or out of what it runs together with.
    public var solid = false

    public init(id: String, role: Role, rect: CGRect) {
        self.id = id
        self.role = role
        self.rect = rect
    }

    public func offsetBy(dx: CGFloat, dy: CGFloat) -> BarShape {
        var shape = self
        shape.rect = rect.offsetBy(dx: dx, dy: dy)
        return shape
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

/// What is white under the glass of a cover: a title or an icon, as wide as what is drawn of it, and how much of the colour
/// above it is its white, once the glass has spread it (research 024).
public struct Haze: Hashable, Sendable {
    public var span: ClosedRange<CGFloat>
    public var share: Double

    public init(span: ClosedRange<CGFloat>, share: Double) {
        self.span = span
        self.share = share
    }

    /// Of something that has `room` left and right of it, in a place of its own.
    init(_ place: ClosedRange<CGFloat>, room: CGFloat, share: Double) {
        let middle = (place.lowerBound + place.upperBound) / 2
        self.init(span: min(place.lowerBound + room, middle - 1) ... max(place.upperBound - room, middle + 1), share: share)
    }

    /// On a bar without focus macOS draws everything fainter (research 009 A).
    public func seen(focused: Bool) -> Haze { Haze(span: span, share: focused ? share : share * 0.6) }

    public func offsetBy(_ dx: CGFloat) -> Haze { Haze(span: span.lowerBound + dx ... span.upperBound + dx, share: share) }
}

/// What is drawn over the left of the bar (4.7): the Apple logo, and with the app menus shortened, the
/// titles that stay and the "⋯" button with the rest.
public struct MenusCover: Hashable, Sendable {
    public var rect: CGRect
    /// The logo's place, the real one's.
    public var apple: CGRect
    /// The titles drawn, each where the real one is, since its menu opens there.
    public var titles: [BarTitle]
    /// Nil when the app's real titles show, and only the logo is drawn.
    public var button: CGRect?
    /// The piece these are drawn on; nil where they lie on what is there already.
    public var island: CGRect?
    /// The island's, as a `BarShape` has them.
    public var sides: Sides?
    /// The real logo and titles under it, all of them.
    public var haze: [Haze]

    public init(rect: CGRect, apple: CGRect, titles: [BarTitle] = [], button: CGRect? = nil, island: CGRect? = nil, haze: [Haze] = []) {
        self.rect = rect
        self.apple = apple
        self.titles = titles
        self.button = button
        self.island = island
        self.haze = haze
    }
}

public enum Plan {
    public static let pillKinds: Set<Kind> = [.battery, .controlCenter, .clock]
    public static let menusButtonWidth: CGFloat = 30
    /// The arrow that stands for a run of hidden items.
    public static let handleWidth: CGFloat = 16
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

    /// The cover over the app's titles and the Apple menu (4.7), with the first few titles drawn on it
    /// and the rest behind "⋯". It never reaches the notch or the first item to its right, so it steps
    /// back from anything the expanded overflow draws beside the menus (006 D), which Accessibility
    /// lists as items.
    ///
    /// What it draws sits on one piece; past that the cover looks like the bar itself. On a theme
    /// with an opaque bar that is plain bar, so it takes all the room up to there: a longer menu
    /// never shows, even before it has been read. Otherwise it is frosted glass (research 016),
    /// as long as the titles and only where they were read (D5). The same goes for an opaque
    /// bar that may show items nobody listed: covering its "empty" part could hide them.
    ///
    /// `reach` is how far the longest menus seen on this bar went: the glass goes on to there, so that
    /// another app's longer menus don't show for the moment before they are read.
    public static func menusCover(_ snapshot: BarSnapshot, theme: Theme, showing count: Int = 2, reach: CGFloat = -.infinity) -> MenusCover? {
        guard let app = snapshot.appMenus, let source = snapshot.menusSource, let apple = appleSpan(snapshot) else { return nil }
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
            upper = min(max(app.upperBound + theme.padding, snapshot.itemsComplete ? reach : -.infinity), free)
        }
        upper = upper.rounded(.down)
        guard upper - lower >= menusButtonWidth else { return nil }

        var titles = Array(snapshot.titles.prefix(count))
        while let last = titles.last, last.span.upperBound.rounded(.up) + menusButtonWidth > upper { titles.removeLast() }
        func piece(_ lower: CGFloat, _ upper: CGFloat) -> CGRect {
            CGRect(x: lower, y: bar.minY + theme.inset, width: upper - lower, height: bar.height - 2 * theme.inset)
        }
        let end = titles.last?.span.upperBound.rounded(.up) ?? lower
        let button = piece(end, end + menusButtonWidth)
        return MenusCover(
            rect: CGRect(x: bar.minX, y: bar.minY, width: upper - bar.minX, height: bar.height),
            apple: piece(apple.lowerBound, apple.upperBound), titles: titles, button: button,
            island: theme.menusFill == nil ? nil : piece(bar.minX + theme.gap, button.maxX),
            haze: [logoHaze(apple)] + haze(snapshot.titles, in: app)
        )
    }

    /// Where the app's real titles show, only the Apple logo is drawn over, on the menus' own shape.
    public static func appleCover(_ snapshot: BarSnapshot, theme: Theme) -> MenusCover? {
        guard let apple = appleSpan(snapshot) else { return nil }
        let bar = snapshot.display.barRect
        let rect = CGRect(x: apple.lowerBound, y: bar.minY, width: apple.upperBound - apple.lowerBound, height: bar.height)
        return MenusCover(rect: rect, apple: rect.insetBy(dx: 0, dy: theme.inset), island: menusShape(snapshot, theme: theme), haze: [logoHaze(apple)])
    }

    /// macOS leaves this much beside the words of a title.
    private static let titleRoom: CGFloat = 10.5

    private static func logoHaze(_ apple: ClosedRange<CGFloat>) -> Haze { Haze(apple, room: titleRoom, share: 0.14) }

    /// The app's name comes first, in bold. Without the names the titles are one row, with the gaps between them.
    private static func haze(_ titles: [BarTitle], in menus: ClosedRange<CGFloat>) -> [Haze] {
        guard !titles.isEmpty else { return [Haze(menus, room: titleRoom, share: 0.06)] }
        return titles.enumerated().map { index, title in Haze(title.span, room: titleRoom, share: index == 0 ? 0.1 : 0.08) }
    }

    /// The piece the real titles sit on.
    private static func menusShape(_ snapshot: BarSnapshot, theme: Theme) -> CGRect? {
        guard theme.menusFill != nil, let menus = snapshot.menus else { return nil }
        let bar = snapshot.display.barRect
        let lower = max(menus.lowerBound - theme.padding, bar.minX + theme.gap)
        var upper = menus.upperBound + theme.padding
        if let notch = snapshot.display.notch { upper = min(upper, notch.lowerBound - theme.gap) }
        guard upper - lower > 4 else { return nil }
        return CGRect(x: lower, y: bar.minY + theme.inset, width: upper - lower, height: bar.height - 2 * theme.inset)
    }

    /// From the Apple menu's own edge to the app's name.
    private static func appleSpan(_ snapshot: BarSnapshot) -> ClosedRange<CGFloat>? {
        guard let all = snapshot.menus else { return nil }
        let upper = snapshot.appMenus?.lowerBound ?? all.upperBound
        return upper - all.lowerBound > 10 ? all.lowerBound...upper : nil
    }

    /// The backdrop's shapes: the bar fill, the menus' shape and one shape per group of
    /// items the pill doesn't cover. With the app menus covered, the cover stands in for the
    /// menus' shape. Hidden items have no shape but their arrow, which joins the items beside it.
    public static func backdrop(_ snapshot: BarSnapshot, theme: Theme, pill: CGRect?, cover: CGRect? = nil,
                                runs: [HiddenRun] = []) -> [BarShape] {
        let display = snapshot.display
        let bar = display.barRect
        let top = bar.minY + theme.inset
        let height = bar.height - 2 * theme.inset
        var shapes: [BarShape] = []

        if theme.barFill != nil {
            shapes.append(BarShape(id: "bar", role: .bar, rect: bar))
        }
        if cover == nil, let menus = menusShape(snapshot, theme: theme) {
            shapes.append(BarShape(id: "menus", role: .menus, rect: menus))
        }
        if theme.itemsFill != nil {
            let covered = Set((statusRun(snapshot)?.items ?? []).map(\.id) + runs.flatMap { $0.items + [$0.more].compactMap { $0 } }.map(\.id))
            let rest = snapshot.items.filter { !covered.contains($0.id) }.map(\.frame) + runs.filter { !$0.quiet }.map(\.handle)
            for (index, group) in groups(rest).reversed().enumerated() {
                var lower = group.lowerBound - theme.padding
                var upper = group.upperBound + theme.padding
                if let notch = display.notch {
                    if group.lowerBound >= notch.upperBound { lower = max(lower, notch.upperBound) }
                    if group.upperBound <= notch.lowerBound { upper = min(upper, notch.lowerBound) }
                }
                if let pill, group.upperBound <= pill.minX { upper = min(upper, pill.minX - theme.gap) }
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
    static func groups(_ frames: [CGRect]) -> [ClosedRange<CGFloat>] {
        var spans: [ClosedRange<CGFloat>] = []
        for frame in frames.sorted(by: { $0.minX < $1.minX }) {
            if let current = spans.last, frame.minX - current.upperBound <= groupGap {
                spans[spans.count - 1] = current.lowerBound...max(current.upperBound, frame.maxX)
            } else {
                spans.append(frame.minX...frame.maxX)
            }
        }
        return spans
    }
}
