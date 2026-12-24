// Arrangement (docs/ENGINE.md 3, stage 2): what the user wants hidden, the covers that hide
// it, and where widgets fit between what blocks them (4.4). Pure.

import CoreGraphics

/// What the user wants, kept between runs.
public struct Wishes: Codable, Hashable, Sendable {
    /// Items covered on the bar and listed in the reveal bar below it.
    public var hidden: Set<ItemID>
    /// What each hidden item sat before, to put it back there when it is shown again
    /// (`Order`). Kept until it is back.
    public var homes: [ItemID: ItemID]
    /// The order the person gave the items, from left to right, hidden ones included (`Order`). An
    /// item that isn't in it stays beside its neighbours. Empty leaves the order to macOS.
    public var order: [ItemID]

    public init(hidden: Set<ItemID> = [], homes: [ItemID: ItemID] = [:], order: [ItemID] = []) {
        self.hidden = hidden
        self.homes = homes
        self.order = order
    }

    /// Wishes saved before there were homes or an order have none.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        hidden = try values.decode(Set<ItemID>.self, forKey: .hidden)
        homes = try values.decodeIfPresent([ItemID: ItemID].self, forKey: .homes) ?? [:]
        order = try values.decodeIfPresent([ItemID].self, forKey: .order) ?? []
    }

    public func isHidden(_ item: Item) -> Bool {
        Self.canHide(item) && hidden.contains(item.id)
    }

    /// macOS's own warnings, which are never pressed, so never dragged: since macOS 27.3, the icon that says apps are
    /// controlling the Mac, whose panel a drag would open. One may be hidden where it stands.
    public static let warnings: Set<String> = ["com.apple.accessibility.AXVisualSupportAgent"]

    /// macOS's live activities, such as Now Playing: pills left of the items, which come and go with what they show. So
    /// are its other pills, such as the one for a microphone in use (`av-module-pill-` and an identifier new with each
    /// call), which macOS takes back to the left after a drag (2026-12-24). Its icons are `com.apple.menuextra.`.
    public static func isLiveActivity(_ item: Item) -> Bool {
        let key = item.id.key
        return item.id.owner == "com.apple.MenuBarAgent"
            && (key.hasPrefix("live-activity-") || (key.contains("-pill-") && !key.hasPrefix("com.apple.menuextra.")))
    }

    /// Everything but what the pill already covers, the system's overflow indicator and its live activities.
    public static func canHide(_ item: Item) -> Bool {
        if Plan.pillKinds.contains(item.kind) { return false }
        if case .overflow = item.kind { return false }
        return !isLiveActivity(item)
    }
}

/// Hidden items next to each other, under one cover.
public struct HiddenRun: Hashable, Sendable {
    public var items: [Item]
    public var rect: CGRect
    /// macOS's own « beside them, for what has no room on the bar: under the cover too, so that there is
    /// one arrow. The reveal bar has a button for it.
    public var more: Item?
    /// Without an arrow of its own: the icons macOS lets out while the reveal bar lists them, and what is
    /// left of an icon that is out from under its cover, as the arrow stays where it was.
    public var quiet: Bool

    public init(items: [Item], rect: CGRect, more: Item? = nil, quiet: Bool = false) {
        self.items = items
        self.rect = rect
        self.more = more
        self.quiet = quiet
    }

    /// Its icons, where they shine through its glass. Most are drawn a little smaller than their place, and lines more than solid.
    public var haze: [Haze] { ([more].compactMap { $0 } + items).map { Haze($0.frame.minX ... $0.frame.maxX, room: 8, share: 0.09) } }

    /// The arrow that opens the reveal bar, at the end next to the items that show.
    public var handle: CGRect {
        if quiet { return CGRect(x: rect.maxX, y: rect.minY, width: 0, height: rect.height) }
        let width = min(Plan.handleWidth, rect.width)
        return CGRect(x: rect.maxX - width, y: rect.minY, width: width, height: rect.height)
    }
}

public enum Arrange {
    /// The covers over hidden items (D1 a): one per run of hidden items with nothing shown
    /// between them and no wide gap (the notch is one). Items' frames overlap their
    /// neighbours' by a point or two, so a cover meets a shown neighbour halfway through the
    /// overlap; where the bar is empty beside it, it goes on a little, for its soft end. Like the
    /// menus cover, it looks like the bar itself, with only the arrow on it.
    ///
    /// `letOut` while macOS's overflow opens for our reveal bar, which lists all it lets out: that is covered
    /// too, so the bar looks as it did. On a notched bar the icons slide out of the notch, so a cover goes
    /// from there to `letOut`, where the one over the menus ends, also before they are read.
    public static func hiddenRuns(_ snapshot: BarSnapshot, wishes: Wishes, theme: Theme, uncovered: Set<ItemID> = [],
                                  letOut: CGFloat? = nil) -> [HiddenRun] {
        let bar = snapshot.display.barRect
        let items = snapshot.items.filter { onBar($0, bar) }
        let arrow = items.first { if case .overflow = $0.kind { true } else { false } }
        let out = letOut != nil ? Set(items.filter { Wishes.canHide($0) && $0.frame.minX < arrow?.frame.minX ?? -.infinity }.map(\.id)) : []
        let wishes = Wishes(hidden: wishes.hidden.union(out).subtracting(uncovered))
        var runs: [HiddenRun] = []
        var index = 0
        while index < items.count {
            guard wishes.isHidden(items[index]) else {
                index += 1
                continue
            }
            var end = index
            while end + 1 < items.count, wishes.isHidden(items[end + 1]),
                  items[end + 1].frame.minX - items[end].frame.maxX <= Plan.groupGap { end += 1 }
            var more: Item?
            if index > 0, items[index - 1].kind == .overflow(expanded: letOut != nil && snapshot.overflow == .expanded),
               items[index].frame.minX - items[index - 1].frame.maxX <= Plan.groupGap { more = items[index - 1] }
            var lower = more?.frame.minX ?? items[index].frame.minX
            var upper = items[end].frame.maxX
            let before = index - (more == nil ? 1 : 2)
            if before >= 0, items[before].frame.maxX > lower { lower = (lower + items[before].frame.maxX) / 2 }
            if end + 1 < items.count, items[end + 1].frame.minX < upper { upper = (upper + items[end + 1].frame.minX) / 2 }
            var edge = max(before >= 0 ? items[before].frame.maxX + theme.padding : bar.minX, snapshot.display.itemArea.lowerBound)
            if let menus = snapshot.menus { edge = max(edge, menus.upperBound) }
            lower = min(lower, max(lower - theme.padding, edge))
            var next = end + 1
            func joins() -> Bool { next < items.count && items[next].frame.minX - items[next - 1].frame.maxX <= Plan.groupGap }
            while joins(), uncovered.contains(items[next].id) { next += 1 }
            let parted = next > end + 1 && joins() && wishes.isHidden(items[next])
            // Whole points, as its window has: the hole in the backdrop must be the same size.
            (lower, upper) = (lower.rounded(), upper.rounded())
            let rect = CGRect(x: lower, y: bar.minY, width: upper - lower, height: bar.height)
            runs.append(HiddenRun(items: Array(items[index...end]), rect: rect, more: more, quiet: parted || out.contains(items[index].id)))
            index = end + 1
        }
        if let letOut, let notch = snapshot.display.notch, out.isDisjoint(with: uncovered) {
            let left = runs.filter { $0.rect.maxX <= notch.lowerBound }
            runs.removeAll { $0.rect.maxX <= notch.lowerBound }
            let rect = CGRect(x: min(letOut, notch.lowerBound), y: bar.minY, width: max(notch.lowerBound - letOut, 0), height: bar.height)
            runs.append(HiddenRun(items: left.flatMap(\.items), rect: rect, quiet: true))
        }
        // The ones with an arrow first: each keeps its window while those without come and go.
        return runs.filter { !$0.quiet } + runs.filter(\.quiet)
    }

    /// The bar without the icons macOS lets out left of the notch, which are covered, so that the cover over
    /// the menus and the widgets don't make way for them.
    public static func withoutLetOut(_ snapshot: BarSnapshot) -> BarSnapshot {
        guard snapshot.overflow == .expanded, let notch = snapshot.display.notch else { return snapshot }
        var calm = snapshot
        calm.items.removeAll { Wishes.canHide($0) && $0.frame.midX < notch.lowerBound }
        return calm
    }

    /// The spans of a bar that nothing uses, left to right, each kept `theme.gap` clear of
    /// what blocks it (4.4): the app menus up to `menusEnd` (the "⋯" button when they are
    /// covered), the notch, every item (hidden ones and what expanded overflow shows
    /// included, 006 D), the pill, the recording dot's place at the far right, and `others`:
    /// windows that other apps float over the bar.
    public static func freeSpans(_ snapshot: BarSnapshot, theme: Theme, menusEnd: CGFloat, pill: CGRect?,
                                 others: [CGRect] = []) -> [ClosedRange<CGFloat>] {
        let bar = snapshot.display.barRect
        var blocked: [ClosedRange<CGFloat>] = [bar.minX...max(bar.minX, menusEnd), (bar.maxX - recordingDot)...bar.maxX]
        if let notch = snapshot.display.notch {
            blocked.append(notch)
            // Long menus carry on past the notch, where no cover reaches (seen live 2026-12-15).
            if let menus = snapshot.menus, menus.upperBound > notch.upperBound {
                blocked.append(notch.upperBound...(menus.upperBound + theme.padding))
            }
        }
        if let pill { blocked.append(pill.minX...pill.maxX) }
        blocked += snapshot.items.filter { onBar($0, bar) }.map { $0.frame.minX...$0.frame.maxX }
        blocked += others.map { $0.intersection(bar) }.filter { !$0.isEmpty }.map { $0.minX...$0.maxX }

        var free: [ClosedRange<CGFloat>] = []
        var cursor = bar.minX
        for span in blocked.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            let lower = cursor + theme.gap
            let upper = span.lowerBound - theme.gap
            if upper > lower { free.append(lower...upper) }
            cursor = max(cursor, span.upperBound)
        }
        if bar.maxX - theme.gap > cursor + theme.gap { free.append((cursor + theme.gap)...(bar.maxX - theme.gap)) }
        return free
    }

    /// Where a widget `width` wide goes: at the start of the first free span after the menus
    /// that holds it, at the pill's height. Nil when none does: the widget waits rather than
    /// covering something (the LeftBar folded or hid instead of moving, SPEC 4.4).
    public static func place(width: CGFloat, in spans: [ClosedRange<CGFloat>], snapshot: BarSnapshot, theme: Theme) -> CGRect? {
        guard let span = spans.first(where: { $0.upperBound - $0.lowerBound >= width }) else { return nil }
        let bar = snapshot.display.barRect
        return CGRect(x: span.lowerBound.rounded(.up), y: bar.minY + theme.inset, width: width, height: bar.height - 2 * theme.inset)
    }

    /// Places several widgets, most wanted first. Each gives the widths it can take, widest first; one
    /// that fits nowhere gets nil and leaves its room to the rest.
    ///
    /// `homes` is where each belongs. A widget whose home is free is there, if need be narrower, and one
    /// that comes and goes never moves the others; only its last width, which shows next to nothing,
    /// makes it look elsewhere first. One whose home is taken goes to the nearest room, and one without
    /// a home to the first from `start` on. (It jumped with every app's menus; seen live 2026-12-16.)
    public static func place(widgets: [[CGFloat]], homes: [CGFloat?] = [], start: CGFloat? = nil, in spans: [ClosedRange<CGFloat>],
                             snapshot: BarSnapshot, theme: Theme) -> [CGRect?] {
        let bar = snapshot.display.barRect
        var free = spans
        var rects = [CGRect?](repeating: nil, count: widgets.count)
        func home(_ number: Int) -> CGFloat? { number < homes.count ? homes[number] : nil }
        func room(at x: CGFloat) -> CGFloat { free.first { $0.contains(x) }.map { $0.upperBound - x } ?? 0 }
        func take(_ number: Int, _ x: CGFloat, _ width: CGFloat) {
            rects[number] = CGRect(x: x, y: bar.minY + theme.inset, width: width, height: bar.height - 2 * theme.inset)
            guard let index = free.firstIndex(where: { $0.contains(x) }) else { return }
            let span = free[index], before = x - theme.gap, after = x + width + theme.gap
            free.replaceSubrange(index...index, with: (before > span.lowerBound ? [span.lowerBound...before] : [])
                + (after < span.upperBound ? [after...span.upperBound] : []))
        }
        for number in widgets.indices.filter({ home($0) != nil }).sorted(by: { home($0)! < home($1)! }) {
            let widths = widgets[number].count > 1 ? widgets[number].dropLast() : widgets[number][...], x = home(number)!
            if let width = widths.first(where: { $0 <= room(at: x) }) { take(number, x, width) }
        }
        for number in widgets.indices where rects[number] == nil {
            for width in widgets[number] {
                let places = free.map { $0.lowerBound.rounded(.up)...max($0.lowerBound.rounded(.up), $0.upperBound) }
                    .filter { $0.upperBound - $0.lowerBound >= width }
                func nearest(_ x: CGFloat, _ place: ClosedRange<CGFloat>) -> CGFloat {
                    min(max(x, place.lowerBound), (place.upperBound - width).rounded(.down)).clamped(to: place)
                }
                let x: CGFloat? = if let home = home(number) {
                    places.map { nearest(home, $0) }.min { abs($0 - home) < abs($1 - home) }
                } else if let start {
                    places.map { nearest(start, $0) }.first { $0 >= start } ?? places.last.map { nearest(start, $0) }
                } else {
                    places.first?.lowerBound
                }
                if let x {
                    take(number, x, width)
                    break
                }
            }
        }
        // With one left out, who is most wanted counts for more than who was where.
        let left = widgets.indices.first { rects[$0] == nil && !widgets[$0].isEmpty }
        if let left, homes.contains(where: { $0 != nil }), widgets.indices.contains(where: { $0 > left && rects[$0] != nil }) {
            return place(widgets: widgets, in: spans, snapshot: snapshot, theme: theme)
        }
        return rects
    }

    /// Where the widgets of one bar belong. The row starts after the "⋯" button with room left for the
    /// longest name of an app that runs, so that it stands still whichever app is in front. Only an app
    /// that reaches further still moves it, once. What is in the way for a moment doesn't: the widget
    /// goes aside and comes back.
    public struct Homes: Equatable, Sendable {
        public private(set) var start: CGFloat?
        public private(set) var each: [CGFloat?] = []

        public init() {}

        /// `edge` is where the menus leave room, and `longer` how much further the longest name reaches.
        public mutating func settle(edge: CGFloat, longer: CGFloat) {
            guard edge > start ?? -.infinity else { return }
            start = (start == nil ? edge + longer : edge).rounded(.up)
            each = each.map { home in home.flatMap { $0 < start! ? nil : $0 } }
        }

        /// After placing: `first` is the widget the row starts with, and belongs at its start. Another
        /// gets its home the first time it is shown while the row is in order.
        public mutating func learn(_ widgets: [[CGFloat]], at rects: [CGRect?], first: Int) {
            guard let start else { return }
            let orderly = widgets[first].isEmpty || rects[first]?.minX == start
            each = widgets.indices.map { number in
                if widgets[number].isEmpty { return nil }
                if number == first { return start }
                return (number < each.count ? each[number] : nil) ?? (orderly ? rects[number]?.minX : nil)
            }
        }

        /// The homes to place by, with the first widget's, which is known before it was ever shown.
        public func homes(of widgets: [[CGFloat]], first: Int) -> [CGFloat?] {
            widgets.indices.map { $0 == first ? start : $0 < each.count ? each[$0] : nil }
        }
    }

    /// What is remembered of one display's bar. All of it is in coordinates that span every display, so none
    /// of it holds once this one has moved, as the built-in one does when another is plugged in: its widgets
    /// then belonged far to the right of it (seen live 2026-12-17).
    public struct Memory: Equatable, Sendable {
        public var homes = Homes()
        /// Where the longest menus seen here ended.
        public private(set) var reach: CGFloat = -.infinity
        private var display: CGRect?

        public init() {}

        public mutating func follow(_ display: CGRect) {
            guard display != self.display else { return }
            self = Memory()
            self.display = display
        }

        public mutating func saw(menusTo end: CGFloat) { reach = max(reach, end) }
    }

    /// Where the menus end for widgets: after the "⋯" button when the menus are covered, since
    /// widgets may sit on the rest of the cover, and after the titles when they show. Nil when this bar's menus or items aren't all known, or the menus are only
    /// guessed from another display's bar: a widget there could sit on them.
    public static func menusEnd(_ snapshot: BarSnapshot, cover: MenusCover?, theme: Theme) -> CGFloat? {
        guard snapshot.itemsComplete else { return nil }
        if let button = cover?.button { return button.maxX }
        guard snapshot.menusSource == .read else { return nil }
        return snapshot.menus.map { $0.upperBound + theme.padding }
    }

    /// Where a click on something real lands: under the pointer if that is on it or almost, so that the pointer
    /// doesn't jump, else in its middle.
    public static func clickPoint(on target: CGRect, pointer: CGPoint) -> CGPoint {
        let middle = CGPoint(x: target.midX, y: target.midY), safe = target.insetBy(dx: 2, dy: 2)
        guard safe.width > 0, safe.height > 0 else { return middle }
        let near = CGPoint(x: pointer.x.clamped(to: safe.minX ... safe.maxX), y: pointer.y.clamped(to: safe.minY ... safe.maxY))
        return hypot(near.x - pointer.x, near.y - pointer.y) <= 8 ? near : middle
    }

    /// The far right, where the recording dot draws above everything (4.1).
    public static let recordingDot: CGFloat = 28

    /// Another menu bar manager can list items it shows elsewhere; those aren't this bar's.
    static func onBar(_ item: Item, _ bar: CGRect) -> Bool {
        item.frame.midY >= bar.minY && item.frame.midY <= bar.maxY
    }
}

extension Comparable {
    fileprivate func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
